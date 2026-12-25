"""B3 Binary UMDF packets: building them, and splitting them into sections.

The layout is described in docs/format.md.
"""
import struct

PACKET_HEADER, MESSAGE_HEADER, BODY, SKIP = range(4)

ENCODING = 0xEB50           # SBE 1.0, little-endian
EMPTY_BOOK, ORDER, DELETE, MASS_DELETE = 9, 50, 51, 52
NEW, CHANGE = 0, 1
DELETE_THRU, DELETE_FROM = 3, 4
NO_PRICE = -2**63


def packet_header(sequence, time=0, channel=50, version=1):
    return struct.pack("<BBHIQ", channel, 0, version, sequence, time)


def message(template, body, encoding=ENCODING, length=None):
    if length is None:
        length = 12 + len(body)
    return struct.pack("<HHHHHH", length, encoding, len(body), template, 2, 17) + body


def order(security, side, price, size, order_id, action=NEW, old_size=NO_PRICE):
    body = struct.pack("<QBBcxqqIIQQIQq", security, 0x80, action, side.encode(), price, size,
                       0, 0, 0, order_id, 0, 0, old_size)
    return message(ORDER, body)


def delete_order(security, side, price, size, order_id):
    body = struct.pack("<QBBc5xqQQIq", security, 0x80, 0, side.encode(), size, order_id, 0, 0, price)
    return message(DELETE, body)


def mass_delete(security, side, action=DELETE_THRU):
    return message(MASS_DELETE, struct.pack("<QBBc5xQI", security, 0x80, action, side.encode(), 0, 0))


def empty_book(security):
    return message(EMPTY_BOOK, struct.pack("<QB3xQ", security, 0x80, 0))


def messages(packet):
    """Yield (template, body) for each complete message. Raise ValueError at any damage."""
    position = 16
    if len(packet) <= position:
        raise ValueError("no messages")
    while position < len(packet):
        if position + 4 > len(packet):
            raise ValueError("cut short")
        length, encoding = struct.unpack_from("<HH", packet, position)
        if encoding != ENCODING or length < 12:
            raise ValueError("bad message header")
        if position + length > len(packet):
            raise ValueError("cut short")
        template, = struct.unpack_from("<H", packet, position + 6)
        yield template, packet[position + 12:position + length]
        position += length


def frame(packet):
    """Return (section, offset, template, bad) for every byte of one packet.

    template only matters in BODY. bad marks the byte that shows the packet is
    damaged; everything after it is SKIP.
    """
    result = []
    section, offset, length, template = PACKET_HEADER, 0, 0, 0
    header = b""
    for i, byte in enumerate(packet):
        last = i == len(packet) - 1
        here = (section, 0 if section == SKIP else offset, template)
        bad = False
        message_done = False

        if section == PACKET_HEADER:
            offset += 1
            if offset == 16:
                section, offset, header = MESSAGE_HEADER, 0, b""
        elif section == MESSAGE_HEADER:
            header += bytes([byte])
            offset += 1
            if offset == 4:
                length, encoding = struct.unpack("<HH", header)
                bad = encoding != ENCODING or length < 12
            if offset == 12:
                template = struct.unpack_from("<H", header, 6)[0]
                message_done = length == 12
                section, offset = BODY, 0
        elif section == BODY:
            offset += 1
            message_done = offset == length - 12

        if message_done:
            section, offset, header = MESSAGE_HEADER, 0, b""
        if last and here[0] != SKIP and not message_done:
            bad = True
        if bad:
            section = SKIP
        result.append((*here, bad))
    return result
