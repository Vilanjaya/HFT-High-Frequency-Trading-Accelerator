# Guide

1. [What you need](#1-what-you-need)
2. [Load the design](#2-load-the-design)
3. [Watch the demo market](#3-watch-the-demo-market)
4. [Read the screen](#4-read-the-screen)
5. [Check the board against the model](#5-check-the-board-against-the-model)
6. [Use real market data](#6-use-real-market-data)
7. [Run the simulations](#7-run-the-simulations)
8. [Look at the signals](#8-look-at-the-signals)
9. [Follow other shares](#9-follow-other-shares)
10. [Build it yourself](#10-build-it-yourself)
11. [If something goes wrong](#11-if-something-goes-wrong)

Type all commands in PowerShell, in the project folder.

## 1. What you need

| For | You need |
|---|---|
| Using the board | Tang Nano 9K, USB-C cable, HDMI screen and cable, Windows, Python 3, PowerShell 7, and the Gowin tools (the free Education version) |
| The simulations | Vivado (the free Standard edition) and Python 3. No board. |

Python needs no extra packages.

If your tools are in other folders, say where:

```powershell
pwsh board/build_and_load.ps1 -Gowin 'D:\Gowin\Gowin_V1.9.11.03_Education_x64' -Prebuilt
$env:VIVADO = 'D:\AMDDesignTools\2025.2\Vivado'
```

## 2. Load the design

Connect the board to the PC and the screen, then:

```powershell
pwsh board/build_and_load.ps1 -Prebuilt
```

It prints `Loaded`, and the screen shows the title and empty tables. The design stays until the board
loses power. Add `-Flash` to store it on the board for good. That replaces what is stored there now.

**Find the port.** Open Device Manager, then *Ports (COM & LPT)*. The board is a *USB Serial Port*, for
example COM29. The commands below use COM29. If yours is different, add `--port COM5` to each one.

## 3. Watch the demo market

```powershell
python tools/replay.py --source demo
```

This makes up a market for four shares and sends about 60 updates each second for one minute.
Use `--seconds 0` to run until you press Ctrl+C.

![The screen during the demo](screen.png)

*All pictures of the screen come from the simulation, with made-up prices.*

At the end, the PC says whether every answer from the board was right:

```
1764 packets, 1972 messages, 0.2 MB in 25 s
1972 book updates checked, 1972 on complete books
0 damaged, 0 gaps, 0 repeats
Delay: 10 to 10 clocks (159 ns at 63 MHz)
PASS: the board and the model agree
```

## 4. Read the screen

**Top table.** One line for each share.

| Column | Meaning |
|---|---|
| BID QTY, BID | The highest price a buyer offers, and how many shares are wanted at that price |
| OFFER, OFFER QTY | The lowest price a seller accepts, and how many shares are for sale at that price |
| SPREAD | The difference between the two prices. Empty if the bid is higher, which happens before the market opens. |
| BOOK | `LIVE`: the book is complete. `WAITING`: data is missing, so the prices may be wrong. |

**Prices closest to the market.** The offers are red and the bids are green, with the best prices in the
middle. A bar gets one step longer each time the quantity doubles. **Button S1** changes the share. The
arrow in the top table shows which one it is.

![Another share](screen-next-share.png)

**Counters.** Repeated packets are normal, because an exchange sends everything twice. Lost or damaged
packets turn yellow, and all books change to `WAITING` until the exchange starts them again:

![One lost and one damaged packet](screen-lost-data.png)

**Delay.** The time from the last byte of a message to the new best prices, measured on the board.

**Lights.** From the first LED:

| LED | Meaning |
|---|---|
| 1 | Blinks while the design is running |
| 2 | Packets are arriving |
| 3 | All four books are complete |
| 4 | Something was damaged since the start |

## 5. Check the board against the model

```powershell
python tools/replay.py --source random
```

This sends made-up data that is meant to cause trouble: damaged, lost and repeated packets, impossible
prices and wrong sizes. A Python model does the same work, and every answer is compared. Any difference
is printed, and the last line says `PASS` or `FAIL`. Seeing damaged packets and gaps in the result is
normal here.

| Option | Meaning |
|---|---|
| `--seconds 20` | How long to run. The normal time is 60, and 0 means to the end. |
| `--seed 5` | Different made-up data |
| `--port COM5` | The port of your board |

## 6. Use real market data

B3, the Brazilian exchange, has sample captures on its [developer page][b3], under *Exemplos PCAP*.

1. Download `MBO_EQT_Incremental_FeedA.zip` (1.4 GB).
2. Put it in `data/incremental/`. Do not unpack it.

| Command | What it does |
|---|---|
| `python tools/replay.py` | Sends the packets about the four shares as fast as USB allows |
| `python tools/replay.py --real-time --skip 30000` | Sends 30000 packets quickly, then the rest at the speed it happened |
| `python tools/replay.py --source all --start 47000 --seconds 480` | Sends every packet unchanged. The four shares become busy after about 5 minutes. |

The first two leave out packets about other shares and number the rest again, so that the skipped
packets do not count as lost.

The data belongs to B3. Check its terms before you share it.

[b3]: https://www.b3.com.br/pt_br/solucoes/plataformas/puma-trading-system/para-desenvolvedores-e-vendors/umdf-binario/

## 7. Run the simulations

```powershell
python sim/run.py
```

```
PASS  Packet framer, 9 cases: 188690 bytes checked
PASS  Whole system, serial port to screen: 225 packets in 9 batches, picture in tb_market_system/screen.ppm
PASS  Random market, full speed: 10926 packets, 14913 updates (12784 on complete books), delay 10 to 10 clocks
PASS  Random market, with pauses: 10895 packets, 14747 updates (12527 on complete books), delay 10 to 10 clocks
PASS  Real B3 packets, full speed: 10000 packets, 10294 updates (10294 on complete books), delay 10 to 10 clocks
5 of 5 tests passed in 81 s
```

Without the B3 file, the last test is skipped. For a quick check, use smaller tests:

```powershell
python sim/run.py --random 1000 --system 40 --real 500
```

**Do the tests notice mistakes?** This breaks the hardware in 24 ways, one at a time, and checks that the
tests catch each one. It takes a few minutes.

```powershell
python sim/break_it.py
```

`python sim/picture.py` draws the screen pictures in this guide again.

## 8. Look at the signals

```powershell
python sim/run.py --waves
```

Vivado opens and shows orders moving through the design. Double-click the `waves.wcfg` tab to make it
bigger. Zoom with Ctrl and the mouse wheel.

![An order in Vivado](waveforms.png)

One order, from left to right:

1. `in_data` carries the bytes, one on each clock.
2. `price_ready`: the price has arrived, so the book looks up the old total at that price (`level`).
3. `message_end`: the last byte. The delay is counted from here.
4. `order_valid`: the message was good, so the book may change.
5. `state` leaves `IDLE` while the book is updated.
6. `result_valid`: the new best prices are ready. The pulse on the left belongs to the order before.

[How it works](how-it-works.md) explains each step.

## 9. Follow other shares

Change the list in `model/symbols.py`. The design does not have to be built again.

```python
Symbol("ELET3", 200001800499, 359000),
```

These are the name (up to 8 letters), the security ID, and the lowest price in the book. The ID is in
B3's *InstrumentDefinition* capture.

The lowest price is in 1/10000, so 359000 is 35.90, and it must be a whole number of cents. The book
covers 10.24 from there, here 35.90 to 46.13. Choose it so that the market price is near the middle.

## 10. Build it yourself

```powershell
pwsh board/build_and_load.ps1
```

This takes about a minute, and prints the size and speed before it loads the design:

```
Logic                       | 3912/8640                           |  46%
BSRAM                       | 21/26                               | 81%
clk_core   needs 63.0 MHz, reaches 63.0 MHz
Fast enough
Loaded
```

If it says `TOO SLOW`, the design is not loaded. There is almost no speed to spare, so a change can
cause this. `impl/pnr/market_data.tr` lists the slowest paths.

## 11. If something goes wrong

| Problem | Try this |
|---|---|
| `cannot open COM29` | Check the port number, and close other programs that use it |
| `the board did not answer` | Load the design again. It is lost when the board loses power. |
| `unexpected byte ... from the board` | Another design is loaded, or an earlier run was stopped halfway. Run it again, or load the design again. |
| The I/O operation has been aborted | The USB connection was lost. Plug the cable in again, and avoid USB hubs. |
| No picture | Check the HDMI cable, and that LED 1 blinks. The picture is 640x480 at 60 Hz, which some screens do not accept. |
| The books say `WAITING` | Data was lost, or nothing has been sent yet. Start the replay again. |
| `The B3 sample file is missing` | See part 6, or use `--source demo` |
| Vivado was not found | Set `VIVADO`, as in part 1 |
| Vivado closes while showing the signals | This happened once here, inside Vivado itself. Start it again. |
