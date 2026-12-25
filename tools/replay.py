"""Sends market data to the board and checks every answer against the Python model.

    python tools/replay.py --source demo        a made-up market, to watch the screen
    python tools/replay.py                      real B3 data about the four shares
    python tools/replay.py --source all         real B3 data, every packet unchanged
    python tools/replay.py --source random      made-up data with damaged and lost packets
    python tools/replay.py --real-time          at the speed it happened, to watch the screen
"""
import argparse
import itertools
import struct
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "model"))
import capture
import demo_market
import link
import random_market
from book import Market
from serial_port import SerialPort
from symbols import SYMBOLS

CAPTURE = ROOT / "data/incremental/MBO_EQT_Incremental_FeedA.zip"
BAUD = 1_000_000


def in_real_time(packets):
    """Wait before each packet until the same time has passed as in the capture."""
    first = start = None
    for packet in packets:
        sent, = struct.unpack_from("<Q", packet, 8)
        if first is None:
            first, start = sent, time.time()
        wait = (sent - first) / 1e9 - (time.time() - start)
        if wait > 0:
            time.sleep(wait)
        yield packet


def main():
    options = argparse.ArgumentParser()
    options.add_argument("--port", default="COM29")
    options.add_argument("--source", choices=["demo", "shares", "all", "random"], default="shares")
    options.add_argument("--start", type=int, default=0, help="first packet to use")
    options.add_argument("--skip", type=int, default=0, help="packets to send quickly before --real-time starts")
    options.add_argument("--seconds", type=float, default=60, help="how long to run (0 = to the end)")
    options.add_argument("--seed", type=int, default=1)
    options.add_argument("--real-time", action="store_true")
    options = options.parse_args()

    market = Market(SYMBOLS)
    if options.source == "random":
        packets = iter(random_market.make(SYMBOLS, 50000, options.seed)[0])
    elif options.source == "demo":
        packets = demo_market.packets(SYMBOLS, options.seed)
        options.real_time = True
    else:
        if not CAPTURE.exists():
            sys.exit(f"The B3 sample file is missing: {CAPTURE}\nTry --source demo or --source random, "
                     "which need no file.")
        packets = capture.packets(CAPTURE)
        if options.source == "shares":
            packets = capture.only(packets, set(market.numbers))

    packets = itertools.islice(packets, options.start, None)
    board = SerialPort(options.port, BAUD)
    time.sleep(0.2)
    board.discard()
    board.write(link.settings(SYMBOLS))

    start = shown = time.time()
    sent = mistakes = trusted = 0
    summary = None

    def exchange(data, wanted, counters):
        nonlocal sent, mistakes, trusted, summary
        board.write(data)
        results, summary = link.read_reply(board.read, SYMBOLS)
        sent += len(data)
        trusted += sum(r.trusted for r in wanted)
        wrong = link.compare(wanted, results) + link.compare_counters(counters, summary)
        for mistake in wrong[:max(0, 10 - mistakes)]:
            print("WRONG:", mistake)
        mistakes += len(wrong)

    def limited(packets):
        for packet in packets:
            if options.seconds and time.time() - start > options.seconds:
                return
            yield packet

    if options.real_time:
        early = itertools.islice(packets, options.skip)
        for batch in link.batches(early, market):
            exchange(*batch)
        start = time.time()
        print("Watch the screen. Press Ctrl+C to stop.", flush=True)
        try:
            for packet in in_real_time(limited(packets)):
                for batch in link.batches([packet], market):
                    exchange(*batch)
        except KeyboardInterrupt:
            pass
    else:
        for batch in link.batches(limited(packets), market):
            exchange(*batch)
            if time.time() - shown > 10:
                shown = time.time()
                print(f"  {summary.packets} packets, {summary.updates} updates, {mistakes} mistakes", flush=True)
    board.close()

    took = time.time() - start
    print(f"{summary.packets} packets, {summary.messages} messages, {sent / 1e6:.1f} MB in {took:.0f} s")
    print(f"{summary.updates} book updates checked, {trusted} on complete books")
    print(f"{summary.damaged} damaged, {summary.missed} gaps, {summary.repeats} repeats")
    print(f"Delay: {summary.shortest_delay} to {summary.longest_delay} clocks "
          f"({summary.longest_delay / 63 * 1000:.0f} ns at 63 MHz)")
    print("PASS: the board and the model agree" if not mistakes else f"FAIL: {mistakes} mistakes")
    sys.exit(mistakes > 0)


if __name__ == "__main__":
    main()
