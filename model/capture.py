"""Reads B3's sample captures (a pcap file inside a zip) as they are, without unpacking them."""
import struct
import zlib

import sbe

ZIP_HEADER = 30


def unzip(path):
    """Unpack the first file in a zip, piece by piece. Works on a partly downloaded zip."""
    with open(path, "rb") as file:
        header = file.read(ZIP_HEADER)
        if header[:4] != b"PK\3\4":
            raise ValueError(f"{path} is not a zip file")
        file.read(sum(struct.unpack_from("<HH", header, 26)))
        unpacker = zlib.decompressobj(-15)
        while piece := file.read(1 << 20):
            yield unpacker.decompress(piece)


def packets(path):
    """Yield the contents of each UDP packet."""
    pieces = unzip(path)
    buffer = bytearray()
    position = 24                               # after the pcap file header
    for piece in pieces:
        buffer += piece
        while len(buffer) >= position + 16:
            size, = struct.unpack_from("<I", buffer, position + 8)
            end = position + 16 + size
            if len(buffer) < end:
                break
            ethernet = position + 16
            ip = ethernet + 14
            while buffer[ip - 2:ip] == b"\x81\x00":      # VLAN tag
                ip += 4
            udp = ip + 4 * (buffer[ip] & 15)
            length, = struct.unpack_from(">H", buffer, udp + 4)
            yield bytes(buffer[udp + 8:udp + length])
            position = end
        del buffer[:position]
        position = 0


def about(packet, securities):
    """Is there a book message about one of these securities in this packet?"""
    return any(template in (sbe.EMPTY_BOOK, sbe.ORDER, sbe.DELETE, sbe.MASS_DELETE)
               and struct.unpack_from("<Q", body)[0] in securities
               for template, body in sbe.messages(packet))


def only(source, securities):
    """Keep the packets about these securities and number them 1, 2, 3...

    Only the sequence number changes, so that the skipped packets do not look lost.
    """
    number = 0
    for packet in source:
        if about(packet, securities):
            number += 1
            yield packet[:4] + struct.pack("<I", number) + packet[8:]
