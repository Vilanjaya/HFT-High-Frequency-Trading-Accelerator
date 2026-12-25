# Market data processor on an FPGA

Reads stock exchange messages in hardware, keeps order books for four shares, and shows the best
prices on an HDMI screen. It runs on a Tang Nano 9K, a small and cheap FPGA board.

![The screen](docs/screen.png)

*The screen, drawn by the simulation with made-up prices.*

- Reads **Binary UMDF**, the SBE format of B3, the Brazilian exchange
- **10 clocks (159 ns)** from the last byte of a message to the new best prices, for every message
- Accepts one byte on every clock and never asks the sender to wait
- Drops repeated packets, and marks the books when packets are lost or damaged
- Every answer from the board is checked against a separate Python model

## Results

| On the board, compared with the model | |
|---|---|
| Real B3 packets, unchanged | 384,456 packets in a row, 23,380 book updates, no differences |
| Real B3 packets about the four shares | over 250,000 book updates, no differences |
| Made-up data with damaged, lost and repeated packets | over 30,000 book updates, no differences |
| Delay | 10 clocks every time |

For the second row, packets about other shares are left out and the rest are numbered again.
That run was stopped by a lost USB connection after 257,638 matching updates.

| Size on the GW1NR-9 | |
|---|---|
| Logic | 3912 of 8640 (46%) |
| Block memory | 21 of 26 |
| Speed | 63.0 MHz needed, 63.0 MHz reached (Gowin timing report) |

The simulations run the same comparison, and `break_it.py` confirms that they notice all 24
deliberate faults.

## Try it

With a Tang Nano 9K, Python 3 and the Gowin tools on Windows:

```powershell
pwsh board/build_and_load.ps1 -Prebuilt              # load the ready-made design
python tools/replay.py --port COM29 --source demo    # watch a made-up market on the screen
```

Without a board, but with Vivado:

```powershell
python sim/run.py                                    # all simulations
```

The **[guide](docs/guide.md)** explains everything: reading the screen, real market data, the tests, the
signals in Vivado, and following other shares.

![An order in the simulator](docs/waveforms.png)

*The price is used as soon as it arrives (`price_ready`), long before the message ends.*

## Read more

- [Guide](docs/guide.md)
- [How it works](docs/how-it-works.md)
- [The packet format](docs/format.md)

| Folder | Contents |
|---|---|
| `rtl/` | The hardware |
| `model/` | The Python model, test data and capture reader |
| `sim/` | Simulations |
| `tools/` | Sends data to the board |
| `board/` | Pins, clocks and build script |
| `prebuilt/` | The ready-made design |

## Where it came from

This started as a university project: an SBE parser and an order book, whose structure followed an
[MIT 6.111 project](https://web.mit.edu/6.111/www/) by Natnael Kahssay, Endrias Kahssay and Ziheng
Wang. This version is a new design. The HDMI and serial port
modules come from my [RISC-V computer](https://github.com/Vilanjaya/riscv-hdmi-computer).

It is for learning. It does not trade, and it is not connected to an exchange.
