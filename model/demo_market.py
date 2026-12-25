"""A made-up market that looks lively on the screen. No real prices are used."""
import random
import struct

import sbe
from book import CENT, LEVELS

UPDATES_PER_SECOND = 60
DEPTH = 9                   # price levels kept filled on each side


class Share:
    def __init__(self, symbol, rng):
        self.symbol, self.rng = symbol, rng
        self.middle = LEVELS // 2 + rng.randrange(-60, 60)
        self.orders = {"0": {}, "1": {}}        # order ID: (cents, size)

    def add(self, side, number):
        away = min(int(self.rng.expovariate(0.35)), DEPTH - 1)
        cents = self.middle - 1 - away if side == "0" else self.middle + 1 + away
        size = 100 * int(1 + self.rng.expovariate(0.06))
        self.orders[side][number] = cents, size
        return sbe.order(self.symbol.security, side, self.symbol.base + cents * CENT, size, number)

    def remove(self, side, number):
        cents, size = self.orders[side].pop(number)
        return sbe.delete_order(self.symbol.security, side, self.symbol.base + cents * CENT, size, number)

    def change(self, side, number):
        cents, old = self.orders[side][number]
        size = 100 * int(1 + self.rng.expovariate(0.06))
        self.orders[side][number] = cents, size
        return sbe.order(self.symbol.security, side, self.symbol.base + cents * CENT, size, number, sbe.CHANGE, old)

    def move(self):
        """The price moves one cent. Orders in the way are removed, as if they had traded."""
        up = self.rng.random() < 0.5
        self.middle += 1 if up else -1
        self.middle = max(DEPTH + 2, min(LEVELS - DEPTH - 3, self.middle))
        side = "1" if up else "0"
        hit = [n for n, (cents, _) in self.orders[side].items()
               if (cents <= self.middle if up else cents >= self.middle)]
        return [self.remove(side, n) for n in hit]


def packets(symbols, seed=1):
    """Yield packets for ever, with times that --real-time can follow."""
    rng = random.Random(seed)
    shares = [Share(symbol, rng) for symbol in symbols]
    sequence, number, now = 0, 0, 0.0

    def packet(messages):
        nonlocal sequence
        sequence += 1
        return sbe.packet_header(sequence, int(now * 1e9)) + b"".join(messages)

    for share in shares:
        yield packet([sbe.empty_book(share.symbol.security)])
        for side in "01" * 25:
            number += 1
            yield packet([share.add(side, number)])

    while True:
        now += rng.expovariate(UPDATES_PER_SECOND)
        share, side = rng.choice(shares), rng.choice("01")
        orders = share.orders[side]
        kind = rng.random()
        if kind < 0.06:
            messages = share.move()
        elif kind < 0.30 and orders:
            messages = [share.change(side, rng.choice(list(orders)))]
        elif len(orders) > 25:
            messages = [share.remove(side, rng.choice(list(orders)))]
        else:
            number += 1
            messages = [share.add(side, number)]
        if messages:
            yield packet(messages)
