"""Makes difficult packets: crowded and empty books, wrong values, damaged and lost packets."""
import random

import sbe
from book import CENT, LEVELS, LIMIT, Market

OTHER_TEMPLATES = [2, 12, 17, 21, 22, 29, 53, 55, 56, 306]


def make(symbols, count, seed):
    """Return (packets, results, market). results come from the reference model."""
    rng = random.Random(seed)
    market = Market(symbols)
    packets, results = [], []
    sequence = 0
    next_order = 1

    def price(symbol):
        kind = rng.random()
        if kind < 0.70:
            cents = 500 + rng.randrange(-12, 12)        # busy prices close together
        elif kind < 0.97:
            cents = rng.randrange(LEVELS)
        else:
            cents = rng.choice([0, LEVELS - 1, -1, LEVELS, 5000, -300])
        value = symbol.base + cents * CENT
        if rng.random() < 0.04:
            value = rng.choice([value + rng.choice([1, 2, 3, 50, CENT - 1]), sbe.NO_PRICE, value + 2**32, value + 2**63 - 2**40,
                                value + 2**19 * rng.choice([-1, 1, 2, 5, 64])])
        return value

    def message():
        nonlocal next_order
        number = rng.randrange(len(symbols))
        symbol = symbols[number]
        side = rng.choice("01")
        orders = market.books[number][side].orders
        kind = rng.random()

        if not market.trusted[number] and kind < 0.5 or kind < 0.004:
            return sbe.empty_book(symbol.security)
        if kind < 0.012:
            return sbe.mass_delete(symbol.security, side)
        if kind < 0.08:
            return sbe.message(rng.choice(OTHER_TEMPLATES), rng.randbytes(rng.randrange(0, 90)))
        if kind < 0.12:                                 # an ID that differs in one bit
            return sbe.order(symbol.security ^ 1 << rng.randrange(64), side, price(symbol), 100, 1)
        if kind < 0.135:
            return rng.choice([
                sbe.order(symbol.security, side, symbol.base, rng.choice([0, -5, LIMIT, LIMIT + 7, 2**40 + 9]), 1),
                sbe.order(symbol.security, rng.choice("2 X"), symbol.base, 100, 1),
                sbe.order(symbol.security, side, symbol.base, 100, 1, action=rng.choice([2, 5, 255])),
                sbe.order(symbol.security, side, symbol.base, 100, 1, sbe.CHANGE,
                          rng.choice([0, sbe.NO_PRICE])),
                sbe.order(symbol.security, side, symbol.base, 100, 1, sbe.CHANGE, LIMIT + 50),
                sbe.delete_order(symbol.security, side, symbol.base + 700 * CENT, LIMIT - 1, 1),
                sbe.order(symbol.security, side, rng.choice(list(market.books[number][side].levels) or [symbol.base]),
                          LIMIT - 1, next_order := next_order + 1),
                sbe.mass_delete(symbol.security, side, sbe.DELETE_FROM),
                sbe.message(sbe.ORDER, bytes(rng.randrange(72))),
                sbe.message(sbe.DELETE, bytes(rng.randrange(52))),
            ])
        if orders and kind < 0.60:
            best = (max if side == "0" else min)(market.books[number][side].levels)
            chosen = rng.choice(list(market.books[number][side].levels[best]) if rng.random() < 0.5 else list(orders))
            value, size = orders[chosen]
            if kind < 0.45:
                return sbe.delete_order(symbol.security, side, value, size, chosen)
            return sbe.order(symbol.security, side, value, rng.randrange(1, 100000), chosen, sbe.CHANGE, size)
        next_order += 1
        return sbe.order(symbol.security, side, price(symbol), rng.randrange(1, 100000), next_order)

    def send(packet):
        packets.append(packet)
        results.extend(market.packet(packet))

    for _ in range(count):
        sequence += 1
        if rng.random() < 0.03:
            send(sbe.packet_header(0) + sbe.message(2, bytes(4)))       # heartbeat
        if rng.random() < 0.01:
            sequence += rng.randrange(1, 5)                             # lost packets
        # Each message may depend on the one before it, so most packets hold one
        size = 1 if rng.random() < 0.8 else 4
        chosen = [message()]
        for _ in range(size - 1):
            next_order += 1
            chosen.append(sbe.order(rng.choice(symbols).security, rng.choice("01"),
                                    price(rng.choice(symbols)), rng.randrange(1, 5000), next_order))
        packet = sbe.packet_header(sequence) + b"".join(chosen)

        damage = rng.random()
        if damage < 0.01:
            packet = packet[:rng.randrange(1, len(packet))]
        elif damage < 0.015:
            packet = bytearray(packet)
            packet[rng.randrange(18, 20)] ^= 1 << rng.randrange(8)
            packet = bytes(packet)
        send(packet)
        if rng.random() < 0.05:
            send(packets[-1])                                           # the copy from feed B
        if rng.random() < 0.01 and len(packets) > 5:
            send(packets[-rng.randrange(2, 5)])
    return packets, results, market
