"""Makes the fixed text of the screen: rtl/video/screen_low.hex and screen_high.hex."""
from pathlib import Path

GREY, WHITE, CYAN = 7, 15, 11
cells = [GREY << 8 | ord(" ")] * 4096


def write(row, column, text, colour=GREY, background=0):
    for i, letter in enumerate(text):
        cells[row * 80 + column + i] = background << 12 | colour << 8 | ord(letter)


write(1, 0, " " * 80, WHITE, 1)
write(1, 2, "MARKET DATA PROCESSOR", WHITE, 1)
write(1, 54, "B3 Binary UMDF (SBE)", CYAN, 1)
for i, name in enumerate(["SHARE", "BID QTY", "BID", "OFFER", "OFFER QTY", "SPREAD"]):
    write(3, 2 if i == 0 else 1 + 10 * i + 9 - len(name), name, CYAN)
write(3, 61, "BOOK", CYAN)
write(11, 2, "PRICES CLOSEST TO THE MARKET", CYAN)
write(11, 53, "COUNTERS", CYAN)
for row, name in enumerate(["Packets", "Messages", "Book updates", "Repeats dropped", "Lost packets", "Damaged packets"]):
    write(13 + row, 53, name)
write(20, 53, "DELAY", CYAN)
write(21, 53, "Best (clocks)")
write(22, 53, "Worst (clocks)")
write(23, 53, "Worst (ns)")
write(28, 53, "Button S1: next share")

folder = Path(__file__).resolve().parent.parent / "rtl/video"
for name, part in (("screen_low", cells[:2048]), ("screen_high", cells[2048:])):
    (folder / f"{name}.hex").write_text("\n".join(f"{c:04x}" for c in part) + "\n", newline="\n")
