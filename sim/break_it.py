"""Tests the tests: breaks the hardware in many ways and checks that run.py notices each one."""
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORK = ROOT / "build/broken"

# name, file, original text, broken text
CHANGES = [
    ("body one byte short", "packet_framer", "message_length - 16'd12;", "message_length - 16'd13;"),
    ("encoding not checked", "packet_framer", "{in_data, encoding_low} != ENCODING || ", ""),
    ("cut packets not noticed", "packet_framer", "if (in_last && section != SKIP && !message_end)", "if (1'b0)"),
    ("repeats not dropped", "sequence_check", "drop     <= 1'b1;", "drop     <= 1'b0;"),
    ("lost packets not noticed", "sequence_check", "last_sequence + 1;", "sequence_number;"),
    ("heartbeats counted", "sequence_check", "if (sequence_number != 0)", "if (1'b1)"),
    ("only the last ID byte compared", "message_decoder", "(offset == 0 || match[i]) &&", ""),
    ("upper price bytes ignored", "message_decoder", "order_priced <= !price_high;", "order_priced <= 1'b1;"),
    ("old size ignored on change", "message_decoder", "(action == CHANGE ? $signed({1'b0, old_size}) : 25'sd0)", "25'sd0"),
    ("short messages accepted", "message_decoder", "ended && wanted && !long_enough && !rst;", "1'b0;"),
    ("upper size bytes ignored", "message_decoder", "size_high <= 1'b1;\n            end\n            if (in_old", "size_high <= 1'b0;\n            end\n            if (in_old"),
    ("upper old size bytes ignored", "message_decoder", "old_size == 0 || old_size_high", "old_size == 0"),
    ("bids sorted the wrong way", "order_book", "order_side ? cents[9:0] : ~cents[9:0]", "cents[9:0]"),
    ("part cents accepted", "order_book", " || distance[1:0] != 0", ""),
    ("prices below the base accepted", "order_book", "distance[32:19] != 0", "distance[31:19] == 1"),
    ("empty levels stay in use", "order_book", "= !total_zero;", "= 1'b1;"),
    ("empty groups stay in use", "order_book", "((others_used || !total_zero) ? level_group : 32'd0)", "level_group"),
    ("old bits kept after a clear", "order_book", "read_group ? read_used : 32'd0;", "read_used;"),
    ("totals that are too big stored", "order_book", "assign too_big = total[25:24] != 0;", "assign too_big = total[25];"),
    ("one side not cleared", "order_book", "groups[{order_symbol, 1'b1}]     <= 32'd0;", ""),
    ("price looked up too early", "order_book", "if (step[4]) begin", "if (step[3]) begin"),
    ("long batches not refused", "usb/usb_link", "refused      <= too_long;", "refused      <= 1'b0;"),
    ("result bytes in the wrong order", "usb/usb_link", "record_rest >> 32", "record_rest >> 24"),
    ("data loss ignored", "order_book", "if (distrust_all) trusted <= 4'b0000;", ""),
]


ONLY = sys.argv[1:]          # words to pick some of the changes
if ONLY:
    CHANGES = [change for change in CHANGES if any(word in change[0] for word in ONLY)]


def noticed(change):
    name, file, old, new = change
    folder = WORK / name.replace(" ", "_")
    shutil.rmtree(folder, ignore_errors=True)
    shutil.copytree(ROOT / "rtl", folder / "rtl")
    source = folder / "rtl" / f"{file}.sv"
    text = source.read_text()
    if text.count(old) != 1:
        return f"cannot make this change: the text appears {text.count(old)} times"
    source.write_text(text.replace(old, new))
    # The USB link is only in the whole-system test
    sizes = ["--random", "0", "--system", "60"] if file.startswith("usb") else ["--random", "3000", "--system", "0"]
    run = subprocess.run([sys.executable, ROOT / "sim/run.py", "--rtl", folder / "rtl", "--work", folder / "sim",
                          "--real", "0", *sizes], capture_output=True, text=True)
    if "tests passed" not in run.stdout:
        return "the simulation did not run: " + (run.stdout + run.stderr)[-300:]
    return True if "FAIL" in run.stdout else "NOT NOTICED"


if __name__ == "__main__":
    good = 0
    with ThreadPoolExecutor(3) as pool:
        for change, answer in zip(CHANGES, pool.map(noticed, CHANGES)):
            good += answer is True
            print(f"{'caught' if answer is True else 'MISSED'}  {change[0]}{'' if answer is True else ': ' + answer}", flush=True)
    print(f"{good} of {len(CHANGES)} broken versions caught")
    sys.exit(good != len(CHANGES))
