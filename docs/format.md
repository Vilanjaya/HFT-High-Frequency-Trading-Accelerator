# The packet format

B3 (the Brazilian exchange) calls this format Binary UMDF. It uses Simple Binary Encoding
(SBE). Numbers are **little-endian**: the lowest byte comes first, so `44 00` is 0x0044 = 68.

A packet is one packet header followed by one or more messages.

| Packet header (16 bytes) | Offset | Bytes |
|---|---|---|
| Channel ID | 0 | 1 |
| Reserved | 1 | 1 |
| Sequence version | 2 | 2 |
| Sequence number | 4 | 4 |
| Sending time, ns since 1970 | 8 | 8 |

| Message header (12 bytes) | Offset | Bytes | |
|---|---|---|---|
| Message length | 0 | 2 | Includes this header, so the body is length - 12 bytes |
| Encoding type | 2 | 2 | Always 0xEB50, sent as `50 eb` |
| Block length | 4 | 2 | |
| Template ID | 6 | 2 | The message type |
| Schema ID | 8 | 2 | |
| Schema version | 10 | 2 | |

The body depends on the template ID. These are the ones the order book uses, as sent in the 2026
sample captures (schema version 17). Newer versions may add fields at the end, which are ignored.

| Order_MBO_50 (new or changed order) | Offset | Bytes |
|---|---|---|
| Security ID | 0 | 8 |
| Match event indicator | 8 | 1 |
| Update action: 0 new, 1 change | 9 | 1 |
| Side: `'0'` bid, `'1'` offer | 10 | 1 |
| Price | 12 | 8 |
| Size | 20 | 8 |
| Not used | 28 | 4 |
| Firm | 32 | 4 |
| Insert time | 36 | 8 |
| Order ID | 44 | 8 |
| Sequence number for this security | 52 | 4 |
| Entry time | 56 | 8 |
| Old size, only for a change | 64 | 8 |

| DeleteOrder_MBO_51 | Offset | Bytes |
|---|---|---|
| Security ID | 0 | 8 |
| Match event indicator | 8 | 1 |
| Side | 10 | 1 |
| Size | 16 | 8 |
| Order ID | 24 | 8 |
| Entry time | 32 | 8 |
| Sequence number for this security | 40 | 4 |
| Price | 44 | 8 |

| MassDeleteOrders_MBO_52 | Offset | Bytes |
|---|---|---|
| Security ID | 0 | 8 |
| Update action: 3 delete the whole side | 9 | 1 |
| Side | 10 | 1 |

EmptyBook_9 starts with the security ID (8 bytes) and empties both sides of that book.

Prices are whole numbers of 1/10000, so 40.71 is sent as 407100. An order without a price (a market
order) has the price -2^63.

Sources: B3's Binary UMDF Message Specification Guidelines 1.3.2 (headers) and the message schema
`b3-market-data-messages-2.2.0.xml` (bodies), checked against B3's sample captures. Older versions of
the format are different: they give each order a position in the book instead of the old size.
