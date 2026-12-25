"""Reference model: the same job as the hardware, done a different way.

The hardware keeps one total per price level. This model keeps every single
order and adds them up, so the two do not share the same mistakes.
"""
import struct
from collections import namedtuple

import sbe

LEVELS = 1024
CENT = 100                  # prices are in 1/10000
LIMIT = 2**24               # largest quantity the hardware can store

Symbol = namedtuple("Symbol", "name security base")
# best prices are (price, quantity), or None when that side is empty
Result = namedtuple("Result", "symbol trusted outside fault bid offer")


class Side:
    def __init__(self):
        self.orders = {}    # order ID: (price, size)
        self.levels = {}    # price: set of order IDs

    def remove(self, order_id):
        price, size = self.orders.pop(order_id)
        self.levels[price].remove(order_id)
        if not self.levels[price]:
            del self.levels[price]

    def put(self, order_id, price, size):
        if order_id in self.orders:
            self.remove(order_id)
        self.orders[order_id] = price, size
        self.levels.setdefault(price, set()).add(order_id)

    def total(self, price):
        return sum(self.orders[i][1] for i in self.levels.get(price, ()))

    def best(self, pick):
        if not self.levels:
            return None
        price = pick(self.levels)
        return price, self.total(price)


class Market:
    def __init__(self, symbols):
        self.symbols = symbols
        self.numbers = {s.security: i for i, s in enumerate(symbols)}
        self.books = [{"0": Side(), "1": Side()} for _ in symbols]
        self.trusted = [False] * len(symbols)
        self.last = None    # (version, sequence number) of the last packet used
        self.packets = self.messages = self.updates = 0
        self.damaged = self.missed = self.repeats = 0

    def distrust_all(self):
        self.trusted = [False] * len(self.symbols)

    def packet(self, data):
        """Process one packet and return a list of Results."""
        self.packets += 1
        if len(data) < 16:
            self.damaged += 1
            self.distrust_all()
            return []

        version, sequence = struct.unpack_from("<HI", data, 2)
        repeat = False
        if sequence != 0:
            if self.last and version == self.last[0] and sequence <= self.last[1]:
                self.repeats += 1
                repeat = True
            else:
                if self.last and (version, sequence) != (self.last[0], self.last[1] + 1):
                    self.missed += 1
                    self.distrust_all()
                self.last = version, sequence

        results = []
        try:
            for template, body in sbe.messages(data):
                if repeat:
                    continue
                self.messages += 1
                result = self.message(template, body)
                if result:
                    self.updates += 1
                    results.append(result)
        except ValueError:
            self.damaged += 1
            if not repeat:
                self.distrust_all()
        return results

    def message(self, template, body):
        needed = {sbe.EMPTY_BOOK: 8, sbe.ORDER: 72, sbe.DELETE: 52, sbe.MASS_DELETE: 11}
        if template not in needed:
            return None
        if len(body) < needed[template]:
            self.damaged += 1
            self.distrust_all()
            return None

        security, = struct.unpack_from("<Q", body)
        if security not in self.numbers:
            return None
        number = self.numbers[security]
        outside = fault = False

        if template == sbe.EMPTY_BOOK:
            self.books[number] = {"0": Side(), "1": Side()}
            self.trusted[number] = True
        else:
            action, side = body[9], chr(body[10])
            if side not in "01":
                fault = True
            elif template == sbe.MASS_DELETE:
                if action == sbe.DELETE_THRU:
                    self.books[number][side] = Side()
                else:
                    fault = True
            else:
                outside, fault = self.order(number, side, action, template, body)
        if fault:
            self.trusted[number] = False

        book = self.books[number]
        return Result(number, self.trusted[number], outside, fault,
                      book["0"].best(max), book["1"].best(min))

    def order(self, number, side, action, template, body):
        """Add, change or delete one order. Returns (outside, fault)."""
        book = self.books[number][side]
        order_id, = struct.unpack_from("<Q", body, 44 if template == sbe.ORDER else 24)
        old_size = 0
        if template == sbe.ORDER:
            price, size = struct.unpack_from("<qq", body, 12)
            if action not in (sbe.NEW, sbe.CHANGE):
                return False, True
            if action == sbe.CHANGE:
                old_size, = struct.unpack_from("<q", body, 64)
                if not 0 < old_size < LIMIT:
                    return False, True
            change = size - old_size
        else:
            size, = struct.unpack_from("<q", body, 16)
            price, = struct.unpack_from("<q", body, 44)
            change = -size
        if not 0 < size < LIMIT:
            return False, True

        cents, rest = divmod(price - self.symbols[number].base, CENT)
        if rest or not 0 <= cents < LEVELS:
            return True, False
        if not 0 <= book.total(price) + change < LIMIT:
            return False, True

        if template == sbe.ORDER:
            book.put(order_id, price, size)
        elif order_id in book.orders:
            book.remove(order_id)
        return False, False
