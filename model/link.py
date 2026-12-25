"""The bytes that travel between the PC and the board (see rtl/usb/usb_link.sv)."""
import struct
from collections import namedtuple

from book import CENT, LEVELS, Result

BUFFER = 4096
MOST_RESULTS = 128
COUNTERS = ("packets", "messages", "updates", "damaged", "missed", "repeats")
RESULT_BYTES, SUMMARY_BYTES = 16, 24

Summary = namedtuple("Summary", "results lost_results too_long packets messages updates damaged missed repeats "
                                "shortest_delay longest_delay")


def settings(symbols):
    """Clear everything and set the symbols to follow."""
    data = b"\xff\xff\xff"
    for number, symbol in enumerate(symbols):
        data += b"\xff\xff" + struct.pack("<BQI", number, symbol.security, symbol.base)
        data += (symbol.base // CENT).to_bytes(3, "little") + symbol.name.encode().ljust(8)
    return data


def batches(packets, market):
    """Group packets into batches that fit in the board's memory.

    Yields the bytes to send, the model's results, and the model's counters after the batch.
    """
    data, results, counters = b"", [], None
    for packet in packets:
        found = market.packet(packet)
        if data and (len(data) + len(packet) + 4 > BUFFER or len(results) + len(found) > MOST_RESULTS):
            yield data + b"\0\0", results, counters
            data, results = b"", []
        data += len(packet).to_bytes(2, "little") + packet
        results = results + found
        counters = [getattr(market, name) for name in COUNTERS]
    if data:
        yield data + b"\0\0", results, counters


def read_reply(read, symbols):
    """Read one reply. read(n) must return n bytes. Returns (results with delays, summary)."""
    results = []
    while True:
        start = read(1)[0]
        if start == 0xA5:
            _, number, flags, delay, bid, offer, bid_level, offer_level = struct.unpack(
                "<BBBBIIHH", b"\xa5" + read(RESULT_BYTES - 1))
            base = symbols[number].base
            best_bid = (base + (LEVELS - 1 - bid_level) * CENT, bid & 0xFFFFFF) if bid >> 24 else None
            best_offer = (base + offer_level * CENT, offer & 0xFFFFFF) if offer >> 24 else None
            results.append((Result(number, bool(flags & 1), bool(flags & 2), bool(flags & 4),
                                   best_bid, best_offer), delay))
        elif start == 0x5A:
            data = read(SUMMARY_BYTES - 1)
            counts = [int.from_bytes(data[3 + 3 * i:6 + 3 * i], "little") for i in range(6)]
            return results, Summary(data[0], bool(data[1]), bool(data[2]), *counts, data[21], data[22])
        else:
            raise ConnectionError(f"unexpected byte {start:02x} from the board")


def compare(wanted, got):
    """Describe the differences between model results and board results."""
    mistakes = []
    if len(wanted) != len(got):
        mistakes.append(f"{len(got)} results, should be {len(wanted)}")
    for want, (result, _) in zip(wanted, got):
        same = result == want if want.trusted else (result.symbol, result.trusted) == (want.symbol, want.trusted)
        if not same:
            mistakes.append(f"{result} should be {want}")
    return mistakes


def compare_counters(wanted, summary):
    flags = [name for name in ("too_long", "lost_results") if getattr(summary, name)]
    return flags + [f"{name} is {getattr(summary, name)}, should be {want}"
                    for name, want in zip(COUNTERS, wanted) if getattr(summary, name) != want]
