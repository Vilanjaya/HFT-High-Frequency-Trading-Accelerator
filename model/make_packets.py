"""Test packets for the packet framer, and what it should say about each byte.

One line per byte:  test last data section offset template bad   (hexadecimal)
"""
import random

import sbe

# The two examples printed in B3's Binary UMDF guidelines, section 5.5.5
ONE_MESSAGE = bytes.fromhex("""
    37 00 01 00 b1 68 de 3a 00 c8 98 65 f4 ac eb 15 44 00 50 eb 38 00 32 00 02 00 03 00
    a4 92 78 48 17 00 00 00 00 c8 98 65 f4 ac eb 15 00 00 00 00 00 00 00 00 d1 2f 01 00
    00 00 00 00 64 00 00 00 64 00 00 00 a8 5e bc 00 00 00 00 00 d1 e1 01 00 31 00 45 20""")
TWO_MESSAGES = ONE_MESSAGE + bytes.fromhex("""
    65 00 50 eb 59 00 35 00 02 00 03 00
    a4 92 78 48 17 00 00 00 00 c8 98 65 f4 ac eb 15 00 00 00 00 00 00 00 00 4e 61 bc 00
    00 00 00 00 00 00 00 00 d0 07 00 00 81 e3 01 00 00 00 00 00 00 00 01 80 04 00 74 4a""") + bytes(33)

SECURITY = 100988
HEADER = sbe.packet_header
rng = random.Random(1)


def random_message():
    kind = rng.randrange(3)
    side, price, size, order_id = rng.choice("01"), rng.randrange(1, 10**7), rng.randrange(1, 10**5), rng.getrandbits(64)
    if kind == 0:
        return sbe.order(SECURITY, side, price, size, order_id)
    if kind == 1:
        return sbe.delete_order(SECURITY, side, price, size, order_id)
    return sbe.message(rng.getrandbits(16), rng.randbytes(rng.randrange(0, 300)))


def random_packet():
    packet = HEADER(rng.getrandbits(32)) + b"".join(random_message() for _ in range(rng.randrange(1, 6)))
    damage = rng.randrange(6)
    if damage == 0:
        packet = packet[:rng.randrange(1, len(packet) + 1)]
    elif damage == 1:
        packet = bytearray(packet)
        packet[rng.randrange(16, 20)] ^= 1 << rng.randrange(8)
        packet = bytes(packet)
    return packet


bid = sbe.order(SECURITY, "0", 652600, 100, 1)
offer = sbe.order(SECURITY, "1", 652700, 200, 2)
remove = sbe.delete_order(SECURITY, "0", 652600, 100, 1)
good = HEADER(9) + bid

tests = [
    ("One message (example from the B3 guide)", [ONE_MESSAGE]),
    ("Two messages in one packet (B3 guide)", [TWO_MESSAGES]),
    ("Packets with no gap between them", [HEADER(1) + bid + offer + remove, HEADER(2) + remove, good]),
    ("Messages with an empty body", [HEADER(1) + sbe.message(2, b"") + bid + sbe.message(2, b"")]),
    ("Wrong encoding, then a good packet", [HEADER(1) + sbe.message(50, bytes(64), encoding=0x5BE0) + bid, good]),
    ("Message length too small", [HEADER(1) + sbe.message(50, bytes(64), length=11), good]),
    ("Packets cut short", [good[:n] for n in (1, 15, 16, 17, 20, 27, 28, 29, len(good) - 1)] + [good]),
    ("Long body", [HEADER(1) + sbe.message(7, rng.randbytes(1360)), good]),
    ("300 random packets, some damaged", [random_packet() for _ in range(300)]),
]

def write(folder):
    folder.mkdir(parents=True, exist_ok=True)
    lines = []
    for number, (_, packets) in enumerate(tests):
        for packet in packets:
            for i, (byte, (section, offset, template, bad)) in enumerate(zip(packet, sbe.frame(packet))):
                last = i == len(packet) - 1
                lines.append(f"{number:x} {last:x} {byte:02x} {section:x} {offset:04x} {template:04x} {bad:x}")
    (folder / "packets.txt").write_text("\n".join(lines) + "\n", newline="\n")
    (folder / "test_names.txt").write_text("\n".join(name for name, _ in tests) + "\n", newline="\n")
