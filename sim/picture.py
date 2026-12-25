"""Draws the pictures in docs/: the board's screen, simulated with the demo market."""
import itertools
import shutil
import struct
import zlib
from concurrent.futures import ThreadPoolExecutor

import run                  # also makes the model folder importable
import demo_market
import link
from book import Market
from symbols import SYMBOLS

WORK = run.ROOT / "build/picture"


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def draw(built, name, packets, selected):
    folder = WORK / name
    shutil.copytree(built, folder, dirs_exist_ok=True)
    batches = [link.settings(SYMBOLS), *(batch[0] for batch in link.batches(packets, Market(SYMBOLS)))]
    (folder / "batches.bin").write_bytes(b"".join(len(d).to_bytes(4, "big") + d for d in batches))
    (folder / "selected.txt").write_text(str(selected))
    run.vivado("xsim", folder, "sim", "-R")

    pixels = (folder / "screen.ppm").read_bytes().split(b"\n", 1)[1]
    rows = b"".join(b"\0" + pixels[i:i + 640 * 3] for i in range(0, len(pixels), 640 * 3))
    (run.ROOT / f"docs/{name}.png").write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 640, 480, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))
    print(f"docs/{name}.png")


market = list(itertools.islice(demo_market.packets(SYMBOLS), 420))
lost = market[:300] + market[301:400] + [market[400][:50]]      # one packet missing, one cut short

built = run.build_system(run.ROOT / "rtl", WORK)
with ThreadPoolExecutor(3) as pool:
    list(pool.map(lambda job: draw(built, *job), [
        ("screen", market, 0),
        ("screen-next-share", market, 1),
        ("screen-lost-data", lost, 0),
    ]))
