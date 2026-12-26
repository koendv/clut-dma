# sigrok: the ST7789's SPI on a logic analyzer

A DSLogic Plus on the wires to the ST7789, read by sigrok-cli: a capture, the
commands decoded, the framing and the timing checked. Made on the Tang Nano
20K with clut-dma's Cortex-M1 bitstream (`clut_m1.fs`) and minimal-ui's demo
(`boards/tang_nano_20k`, at minimal-ui `7a9ce28`).

| file | |
|---|---|
| `capture.sh` | a capture to a `.sr` file: `sh capture.sh OUT.sr [RATE] [SAMPLES] [TRIGGER]`, by default 100 MHz, 4 M samples (40 ms), trigger `CS=f` |
| `decode.sh` | the commands and their data, a line each: `sh decode.sh IN.sr` |
| `check.py` | the framing, the SCK period, the commands with their times, the RAMWRs on the wire: `python3 check.py IN.sr [N]`; also a CSV export of DSView |
| `pd/st7789/` | the ST7789 decoder of DSView (`libsigrokdecode4DSL`), GPLv2+, not in this repository: copied from DSView, see its README |
| `tang_st7789.dsc` | the session of DSView: the channels named, the st7789 decoder on them, 100 MHz, threshold 1.6 V; loaded in DSView |

## The wiring

| DSLogic | ST7789 |
|---|---|
| 0 | SCK |
| 1 | SDA |
| 2 | DC |
| 3 | CS |
| 4 | RES |

Threshold 1.6 V, in `capture.sh` and in the DSView session; 3.3 V logic. The channels named in `capture.sh`; the
decoders and `check.py` take them by name.

## Use

- sigrok-cli 0.7.2 knows the analyzer as `dreamsourcelab-dslogic`, a DSLogic
  Plus with 16 channels.
- DSView and sigrok-cli load different firmware into the analyzer. After
  DSView, sigrok-cli opened the analyzer but no capture came, triggered or
  not: unplug the analyzer and plug it in again. The same from sigrok-cli
  to DSView. DSView closed while sigrok-cli runs.
- Right after a scan, the analyzer comes back on the bus with sigrok's
  firmware: a capture at once found no device. Some seconds between.
- The sample rate: at least 3.7 samples per SCK period. At 27 MHz, 50 MHz
  missed rising edges (bytes of 6 or 7 bits, wrong commands); 100 MHz
  missed none in 225,078 bytes.
- The buffer of the analyzer: 100 MHz with 5 channels, 212 M samples
  (2.1 s) in DSView; 400 MHz with 4 channels; 200 MHz with 8.
- The capture waits for its trigger: start the traffic after it is armed.
- In DSView's external clock mode (SCK on the clock input C) a sample a
  rising edge of SCK: every bit, but no time.
- `decode.sh`: the decoder by `SIGROKDECODE_DIR`. The datasheet's names of
  the 4-line serial interface: CSX chip select, DCX the clock, SDO the data,
  WRX data or command; `dcx=SCK`, `wrx=DC`.
- sigrok's own `st7735` decoder read the same capture wrong (`DC DE C6`)
  and stopped on a `KeyError`: not used.

## Found

On the Tang Nano 20K, Cortex-M1 at 54 MHz, spi_lcd at half of it, the
minimal-ui demo at RGB444.

The start, a capture triggered on RES:

| time | on the wire | |
|---|---|---|
| 50.0 ms | RES low | |
| 60.0 ms | RES high | 10 ms low |
| 180.0 ms | `01` | 120 ms after RES |
| 330.0 ms | `11` | 150 ms after `01` |
| 340.0 ms | `21` | 10 ms |
| 350.0 ms | `13` | 10 ms |
| 360.1 ms | `3A 03` | COLMOD, 12 bits a pixel |
| 370.1 ms | `36 00` | MADCTL |
| 370.1 ms | `2A 0..239`, `2B 0..319`, `2C` 115,200 bytes of `00` | the whole RAM black, 36.8 ms |
| 406.8 ms | `29` | display on |
| 417.4 ms | `2A`, `2B 20..27`, `2C` 2,880 bytes, 30 times | the first screen |

- The framing: no CS fall inside a byte, no DC change inside a byte, in
  225,078 bytes.
- CS low for a command and its data; CS stays low through the delays after
  a command.
- RES at its rise: high for one sample (10 ns), low again for 2 µs, then
  high. The firmware writes RES once. Likely a slow edge at the threshold;
  a scope shows the true edge. The ST7789 ignores a reset pulse under 5 µs.
- SCK 26.98 MHz (37.06 ns), from the bytes themselves.
- A RAMWR of 2,880 bytes (a tile row of 8 pixel rows, 240 pixels, RGB444):
  on the wire as long as its bits alone, 0.06 % less, within a sample. The
  longest gap between two of its bytes 4 ns, under a sample: the stream of
  clut_dma through spi_lcd without gaps.
- The RAMWR of the whole RAM black at the start (`clear()` of minimal-ui,
  bytes from the processor, not from clut_dma): 115,200 bytes in 320
  buffers of 360 bytes, 319 gaps of 8.2 µs between them, 2.6 ms in all,
  7.6 % over its bits alone.
- A whole screen, 30 requests: the first command to the end of the last
  pixels 28.3 ms on the wire; the console of the demo 28.9 ms.
- The request after the request: 0.86 to 1.7 ms apart, RAMWR 0.854 ms of
  it; the rest the processor's drawing of the next tile row.
