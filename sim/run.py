"""Runs the simulations in Vivado and checks every result against the Python model.

    python sim/run.py               all tests
    python sim/run.py --real 5000   real packets to use (needs the B3 sample file)
    python sim/run.py --waves       open a short simulation in Vivado, to look at the signals
"""
import argparse
import io
import itertools
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "model"))
import capture
import demo_market
import link
import make_packets
import random_market
import sbe
from book import CENT, LEVELS, Market
from symbols import SYMBOLS

CAPTURE = ROOT / "data/incremental/MBO_EQT_Incremental_FeedA.zip"
CORE = ["packet_framer", "sequence_check", "message_decoder", "order_book", "market_core"]


def vivado(tool, folder, *arguments):
    program = Path(os.environ.get("VIVADO", r"C:\AMDDesignTools\2025.2\Vivado")) / "bin" / f"{tool}.bat"
    if not program.exists():
        sys.exit(f"{program} was not found. Set VIVADO to your Vivado folder.")
    run = subprocess.run([str(program), *arguments], cwd=folder, capture_output=True, text=True)
    if run.returncode or "ERROR" in run.stdout:
        sys.exit("\n".join(line for line in run.stdout.splitlines() if "ERROR" in line or "Fatal" in line)
                 or run.stdout + run.stderr)
    return run.stdout


def build(name, sources, work, *options):
    folder = work / name
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    vivado("xvlog", folder, "-sv", *map(str, sources), str(ROOT / f"sim/{name}.sv"))
    vivado("xelab", folder, name, "-s", "sim", "-timescale", "1ns/1ps", *options)
    return folder


def expected(result):
    """A model result, written the way the testbench writes a hardware result."""
    base = SYMBOLS[result.symbol].base
    text = f"{result.symbol} {result.trusted:d} {result.outside:d} {result.fault:d}"
    for side, best in ((0, result.bid), (1, result.offer)):
        if best is None:
            text += " - -"
        else:
            level = (best[0] - base) // CENT
            text += f" {level if side else LEVELS - 1 - level} {best[1]}"
    return text


def depth(market, number):
    """Every level in use in one of the model's books, as {address: quantity}."""
    found = {}
    for side in "01":
        book = market.books[number][side]
        for price in book.levels:
            level = (price - SYMBOLS[number].base) // CENT
            found[number << 11 | int(side) << 10 | (level if side == "1" else LEVELS - 1 - level)] = book.total(price)
    return found


def write_inputs(folder, packets):
    (folder / "packets.bin").write_bytes(b"".join(len(p).to_bytes(2, "little") + p for p in packets))
    (folder / "symbols.txt").write_text("".join(f"{s.security} {s.base}\n" for s in SYMBOLS))


def show_waves(rtl, work):
    folder = build("tb_market_core", [rtl / f"{name}.sv" for name in CORE], work / "waves", "-debug", "typical")
    write_inputs(folder, list(itertools.islice(demo_market.packets(SYMBOLS), 50)))
    signals = ["clk", "in_valid", "in_data", "message_end", "price_ready", "order_valid", "book/state",
               "book/level", "book/total", "result_valid", "result_symbol", "result_delay"]
    (folder / "waves.tcl").write_text("".join(f"add_wave /tb_market_core/dut/{name}\n" for name in signals)
                                      + "add_wave_divider {everything in the order book}\n"
                                        "add_wave /tb_market_core/dut/book/*\nrun 6 us\n"
                                        # Show the end of the first order. Tcl can only set the view through a file.
                                        "save_wave_config waves.wcfg\n"
                                        "set file [open waves.wcfg]; set text [read $file]; close $file\n"
                                        "regsub {<ZoomStartTime[^>]*>} $text {<ZoomStartTime time=\"1900.000 ns\">} text\n"
                                        "regsub {<ZoomEndTime[^>]*>} $text {<ZoomEndTime time=\"2050.000 ns\">} text\n"
                                        "regsub {column_width=\"[0-9]+\"} $text {column_width=\"150\"} text\n"
                                        "set file [open waves.wcfg w]; puts $file $text; close $file\n"
                                        "close_wave_config -force\nopen_wave_config waves.wcfg\n")
    vivado("xsim", folder, "sim", "-gui", "-tclbatch", "waves.tcl")


def check_core(built, name, packets, results, market, pauses=False):
    folder = built.parent / name
    shutil.copytree(built, folder, dirs_exist_ok=True)
    write_inputs(folder, packets)
    vivado("xsim", folder, "sim", "-R", *(["--testplusarg", "pauses"] if pauses else []))

    lines = (folder / "results.txt").read_text().splitlines()
    end = next(i for i, line in enumerate(lines) if line.startswith("end"))
    counters = [int(n) for n in lines[end].split()[1:]]
    levels = {int(a): int(q) for _, a, q in map(str.split, lines[end + 1:])}
    del lines[end:]
    mistakes = []
    if len(lines) != len(results):
        mistakes.append(f"{len(lines)} results, should be {len(results)}")
    for number, (line, result) in enumerate(zip(lines, results), 1):
        got, want = line.rsplit(" ", 1)[0], expected(result)
        if not result.trusted:          # after lost data only the warning has to be right
            got, want = got.split()[:2], want.split()[:2]
        if got != want:
            mistakes.append(f"result {number} is {got}, should be {want}")
    want = [market.packets, market.messages, market.updates, market.damaged, market.missed, market.repeats]
    if counters[:6] != want:
        mistakes.append(f"counters are {counters[:6]}, should be {want}")
    for number in range(len(SYMBOLS)):
        got = {a: q for a, q in levels.items() if a >> 11 == number}
        if market.trusted[number] and got != depth(market, number):
            mistakes.append(f"the final {SYMBOLS[number].name} book is different")
    trusted = sum(r.trusted for r in results)
    return mistakes, (f"{len(packets)} packets, {len(results)} updates ({trusted} on complete books), "
                      f"delay {counters[6]} to {counters[7]} clocks")


def check_framer(rtl, work):
    make_packets.write(work / "packets")
    folder = build("tb_packet_framer", [rtl / "packet_framer.sv"], work)
    for file in (work / "packets").iterdir():
        shutil.copy(file, folder)
    output = vivado("xsim", folder, "sim", "-R").splitlines()
    wrong = [line for line in output if line.startswith(("FAIL", "  test"))]
    summary = next((line for line in output if line.startswith("RESULT")), "RESULT: no result")
    return ([] if "PASS" in summary else wrong + [summary]), summary.split(", ")[-1]


def build_system(rtl, work):
    sources = [rtl / f"{name}.sv" for name in CORE + ["market_system", "usb/usb_link", "video/screen_writer"]]
    sources += [rtl / f"{name}.v" for name in ("usb/uart_rx", "usb/uart_tx", "video/video_timing", "video/text_screen")]
    folder = build("tb_market_system", sources, work)
    shutil.copytree(rtl / "video", folder / "rtl/video")
    return folder


def check_system(rtl, work, count):
    """The whole design, from the serial port to the picture."""
    folder = build_system(rtl, work)
    packets, _, _ = random_market.make(SYMBOLS, count, seed=3)
    market = Market(SYMBOLS)
    groups = list(link.batches(packets, market))
    # A batch that fills the memory exactly
    filler = sbe.message(2, bytes(link.BUFFER // 2 - 16 - 12 - 3))
    full = [sbe.packet_header(0) + filler] * 2
    groups += link.batches(full, market)
    assert len(groups[-1][0]) == link.BUFFER

    # A batch that is too long must be refused without harming the ones after it
    too_long = b"\x00\x10" + bytes(4096) + b"\0\0"
    sent = [link.settings(SYMBOLS), *(group[0] for group in groups[:-1]), too_long, groups[-1][0]]
    (folder / "batches.bin").write_bytes(b"".join(len(d).to_bytes(4, "big") + d for d in sent))
    vivado("xsim", folder, "sim", "-R")

    replies = io.BytesIO((folder / "replies.bin").read_bytes())
    mistakes = []
    for number, (_, wanted, counters) in enumerate(groups):
        if number == len(groups) - 1:
            results, summary = link.read_reply(replies.read, SYMBOLS)
            if results or not summary.too_long:
                mistakes.append("the batch that is too long was not refused")
        results, summary = link.read_reply(replies.read, SYMBOLS)
        mistakes += link.compare(wanted, results) + link.compare_counters(counters, summary)
    if replies.read():
        mistakes.append("there are extra bytes after the last reply")
    return mistakes, f"{market.packets} packets in {len(groups)} batches, picture in {folder.name}/screen.ppm"


def random_test(built, count, seed, pauses):
    return check_core(built, f"random_{seed}", *random_market.make(SYMBOLS, count, seed), pauses)


def real_test(built, count):
    market = Market(SYMBOLS)
    packets = list(itertools.islice(capture.only(capture.packets(CAPTURE), set(market.numbers)), count))
    results = [r for p in packets for r in market.packet(p)]
    return check_core(built, "real", packets, results, market)


def main():
    options = argparse.ArgumentParser()
    options.add_argument("--rtl", type=Path, default=ROOT / "rtl")
    options.add_argument("--work", type=Path, default=ROOT / "build/sim")
    options.add_argument("--random", type=int, default=10000, help="packets in each random test (0 = skip)")
    options.add_argument("--real", type=int, default=10000, help="real packets to use (0 = skip)")
    options.add_argument("--system", type=int, default=400, help="packets for the whole-system test (0 = skip)")
    options.add_argument("--waves", action="store_true", help="open a short simulation in Vivado")
    options = options.parse_args()
    work = options.work.resolve()
    rtl = options.rtl.resolve()

    if options.waves:
        show_waves(rtl, work)
        return

    start = time.time()
    with ThreadPoolExecutor(3) as pool:
        tests = [("Packet framer, 9 cases", pool.submit(check_framer, rtl, work))]
        if options.system:
            tests.append(("Whole system, serial port to screen", pool.submit(check_system, rtl, work, options.system)))
        if options.random or options.real:
            built = build("tb_market_core", [rtl / f"{name}.sv" for name in CORE], work)
        if options.random:
            tests += [
                ("Random market, full speed", pool.submit(random_test, built, options.random, 1, False)),
                ("Random market, with pauses", pool.submit(random_test, built, options.random, 2, True)),
            ]
        if CAPTURE.exists() and options.real:
            tests.append(("Real B3 packets, full speed", pool.submit(real_test, built, options.real)))

        failed = 0
        for name, test in tests:
            mistakes, summary = test.result()
            failed += bool(mistakes)
            print(f"{'FAIL' if mistakes else 'PASS'}  {name}: {summary}")
            for mistake in mistakes[:5]:
                print("   ", mistake)
        if not CAPTURE.exists():
            print("SKIP  Real B3 packets: the sample file is not in data/incremental")
    print(f"{len(tests) - failed} of {len(tests)} tests passed in {time.time() - start:.0f} s")
    sys.exit(failed > 0)


if __name__ == "__main__":
    main()
