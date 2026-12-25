# How it works

```
PC --USB--> batch memory --> packet framer --> sequence check --> message decoder --> order book --> results --USB--> PC
                                                                                         |
                                                                                    HDMI screen
```

The serial port is much slower than a network, so packets are first stored on the board and then
played into the design at one byte per clock (63 million bytes per second).

| File in `rtl/` | Job |
|---|---|
| `packet_framer.sv` | Finds the headers and messages, and spots damaged packets |
| `sequence_check.sv` | Drops repeated packets and notices missing ones |
| `message_decoder.sv` | Picks out the security ID, side, price and size |
| `order_book.sv` | Keeps the books and finds the best prices |
| `market_core.sv` | Joins those four, and measures the delay |
| `usb/usb_link.sv` | Batches from the PC and answers to the PC |
| `video/screen_writer.sv` | Draws the numbers |

## The order book

An exchange sends every order that is added, changed or removed. The book is the list of all orders
that are still waiting. The useful question is: what are the best prices now?

**Totals instead of orders.** Storing every order needs a lot of memory and a search for each change.
But each message has the price and size of the order, and a change also has the old size. So it is
enough to store one total per price: add the new size, subtract the old one. The real data confirms
that a change never moves an order to another price.

**Finding the best price.** When the best price sells out, the next one may be far away. Checking
each price in turn would sometimes be very slow. Instead there is one bit for each of the 1024
prices, and one bit for each group of 32 prices. Finding the first 1 in the groups, and then the
first 1 in that group, always takes the same time.

**Emptying a book in one clock.** A total only counts if its bit is 1. Clearing the group bits makes
the whole side empty at once, and the old totals can stay in memory.

**Dividing by 100 without a divider.** The level is (price - base) / 100. The division is always
exact, so it can be done with one multiplication: multiplying by 89129 is the same as dividing by 25,
because 25 x 89129 leaves remainder 1 when divided by 2^17. A price that is not a whole number of
cents always gives an answer of 1024 or more, so the range check catches it too.

**Starting early.** The price arrives at least four bytes before the end of the message. The book uses
those bytes to work out the level and read the old total. Nothing is changed until the last byte has
arrived, so a damaged message cannot change a book.

## Delay

The delay is counted on the board, from the last byte of a message to the new best prices. It is
always 10 clocks, or 159 ns at 63 MHz:

| Clock | Work |
|---|---|
| 1 | Check the message |
| 2 | Add to the old total |
| 3 | Store it, and update the price bits |
| 4 to 8 | Find the best group, then the best price in it |
| 9 | Read its total |
| 10 | Result ready |

This is the delay inside the design. It does not include a network connection, which this board
does not have, or the time for the message itself to arrive.

## When data is lost

The first message for each share empties its book, so the book is complete from then on. If a packet
is missing or damaged, the books could be wrong, so they are marked `WAITING` until the exchange
empties them again.

## Limits

- Four shares, 1024 prices each (10.24 reais). Orders outside that range are left out of the book.
- After lost data the book waits for the next empty-book message. A trading system would load the
  exchange's snapshot feed instead.
- Packets come from a PC, not from a network, and nothing is traded.
