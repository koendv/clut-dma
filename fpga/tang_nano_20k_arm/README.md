# clut_dma on a Cortex-M1

The ARM build of the prototype: [`rtl/clut_dma.v`](../../rtl/clut_dma.v) with a Gowin Cortex-M1 soft core on a Tang Nano 20K, driving a WeAct ST7789 240×280 display.
The speed gauge video on the [main page](../../README.md) shows this build.
For the engine itself, see [rtl/README.md](../../rtl/README.md).

## Hardware

Gowin Cortex-M1 at 54 MHz with 32 KiB ITCM and 32 KiB DTCM.

| address | |
|---|---|
| 0x60000000 | APB: clut_dma registers, through `rtl/apb_reg_slave.v` |
| 0x60000040 | APB: spi_lcd, SPI master for the display, with backlight PWM |
| 0x60000080 | APB: GPIO |
| 0x80000000 | AHB: fbmem, 16 KiB dual-port block RAM |
| 0x50004000 | UART0, to the USB serial of the board |

The Cortex-M1 on this FPGA has one APB and one AHB extension slot, and no way for a peripheral to read its RAM.
So the frame buffer, tile map and CLUT are in fbmem: the CPU writes them over AHB, clut_dma reads the second port of the block RAM.
`rtl/clut_fabric.v` puts clut_dma, fbmem and spi_lcd on these two slots.

The firmware is loaded into ITCM over SWD and started with a reset of the core (`openocd`, `m1.cfg`).

## Wiring

| signal | FPGA pin | header | display |
|---|---|---|---|
| GND | | J6 20 | GND |
| 3V3 | | J6 19 | VCC |
| lcd_sck | 18 | J6 18 | SCL |
| lcd_mosi | 19 | J6 17 | SDA |
| lcd_rst_n | 20 | J6 16 | RES |
| lcd_dc | 17 | J6 15 | DC |
| lcd_cs_n | 31 | J6 14 | CS |
| lcd_bl | 30 | J6 13 | BLK |
| swclk | 73 | J6 1 | SWD probe |
| swdio | 74 | J6 2 | SWD probe |
| mark | 16 | J6 7 | timing mark, high during a transfer |

The display module plugs onto J6 pins 13 to 20, its GND on pin 20, and is powered from 3V3 on pin 19.
Pins 17 to 20 also drive the onboard leds 2 to 5.
The SWD probe takes its GND and VTref from J5 pin 15 (GND) and pin 16 (3V3).

If the display module has a 3.3 V LDO, it can be powered from 5 V. The logic stays at 3.3 V.

## Requirements

Besides the [common requirements](../../rtl/README.md#requirements):

- Gowin EDA (tested V1.9.12.04, `/opt/Gowin_V1.9.12.04`, or
  `make GWPATH=...`) for the bitstream. The Cortex-M1 is Gowin IP and is
  not included: in the Gowin IDE, open the project `tang_nano_20k_arm.gprj`
  (only the device and the core); in the IP Core Generator, load
  `src/gowin_empu_m1/gowin_empu_m1.ipc` and generate
  `src/gowin_empu_m1/gowin_empu_m1.v`. The bitstream is built with `make`,
  not in the IDE.
- openFPGALoader, to load the bitstream.
- arm-none-eabi-gcc (tested xPack 14.2.1) and OpenOCD (tested xPack
  0.12.0) with a CMSIS-DAP probe, for the firmware. Paths in
  `fw/Makefile`: `CROSS`, `OPENOCD`.
- Python 3 with Pillow, for `make sim`.

## Use

In this directory:

```
make               # bitstream, impl/pnr/clut_m1.fs
make load          # into the sram of the fpga
make flash         # into the flash of the board
./size.sh          # LUTs, ALUs, flip-flops and block RAMs of clut_dma: the
                   # processor alone, without clut_dma, and the whole design
```

In `fw/`:

```
make load          # test: cpu fills, then clut_dma test pattern and rectangles
make border        # test: a colored line on each border
make palette       # u8g2 ClutPalette
make clutcolor     # u8g2 ClutColor, a dashboard updated every second
make clutclock     # u8g2 ClutClock, an analog clock
make graphics      # u8g2 demo_graphics, the GraphicsTest pages
make mui           # u8g2 demo_mui, a menu; keys over the uart
make stars         # Adafruit GFX falling stars, 1 bpp, row layout
make solder        # soldering station, 24×24 Chinese, see below
make async         # a speed gauge, one request per screen, interrupt driven, see below
make mui2bpp       # mui_2bpp: a menu at 2 bits per pixel, anti-aliased, English
                   # and Chinese; keys over the uart, see below
make demo          # the examples one after the other, then a walk through the
                   # menu with keys over the uart; waits for enter, for a video
make demo-solder   # the soldering station with keys over the uart, for a video
make demo-menu     # the anti-aliased menu with keys over the uart, for a video
make term          # serial terminal on UART0, /dev/ttyUSB1, 115200 baud
make sim TEST=...  # the image the display ought to show, from a simulation of
                   # the rtl: border, palette, clutcolor, clutclock, graphics,
                   # mui, stars, solder
make sim-mui2bpp   # mui_2bpp through the rtl twice, the cpu expanding the
                   # colors and clut_dma; the bytes to the display the same
make vec.elf       # requests of test vectors from fbmem, run by vec.py, see below
```

The firmware: test images, and the color examples of the u8g2 branch `clut`
(ClutPalette, ClutColor, ClutClock, demo_graphics, demo_mui) through
clut_dma (`testimg.c`). The u8g2 examples, and the soldering station, are
u8g2 applications like any other: the u8g2 ST7789 driver sends a tile row at
a time, and `u8x8_clut_dma.c` replaces the software color expansion of u8g2
with clut_dma (see [Soldering station demo](#soldering-station-demo)). The
u8g2 examples draw in the vertical layout of u8g2, the test images in row
layout. The CLUT of u8g2 is in the memory of clut_dma,
64-byte aligned (`u8g2_SetClutTable()`), with the standard VGA colors
(`u8g2_SetClutDefaultColors()`). u8g2 itself has no default table: without
one, white on black. `stars.cpp`: falling stars drawn with Adafruit GFX on a
`GFXcanvas1`, 1 bpp in row layout, with a tile map and CLUT next to the
canvas; the Arduino headers Adafruit GFX needs are stubs in `fw/arduino/`.
`host.c` builds the same test on the PC, for the simulation.

## Per-character color

clut_dma colors per 8×8 tile: the tile map gives each tile one of the 16 foreground/background pairs of the CLUT.
A character can have its own colors if it covers whole tiles and shares no tile with its neighbors.
Rules for the application:

- Glyph size a multiple of 8: 8, 16, 24 or 32 pixels. A 24×24 glyph is 3×3 tiles.
  At 12 pixels a glyph is 1.5 tiles, and neighboring characters share tiles.
- Monospaced: the advance width a multiple of 8, also for Latin letters and digits.
  A half-width Latin font of 12 pixels shifts everything after it off the grid;
  use Latin of 8 or 16 pixels wide, or pad mixed strings to a multiple of 8.
- Drawn at x and y multiples of 8. u8g2 positions text on the baseline:
  with `u8g2_SetFontPosTop()`, the font's ascent plus descent must equal the glyph height, so that the top of the cell lands on the grid.
- The ink inside the cell. A font drawn for its size (e.g. the 24×24 bitmap font gb24st) has this by design;
  an outline font rasterized to 24 pixels may spill into the neighboring tiles.

Limits:

- At most 16 color pairs on screen at a time.
- The pair applies to the whole tile, background included: a character with another background shows as a colored box.
  That suits a highlight; otherwise give all pairs the same background.
- Content off the grid (large digits, lines, bars) works as well; its color is per tile region, not per glyph
  (`u8g2_SetClutRegion()`).

The color costs no RAM per character: the tile map covers the whole screen anyway, 450 bytes for 240×240.

## Build options

- `LCD_DIV`: SPI clock, 54 MHz / (2 * LCD_DIV), default 1.
- `LCD_BRIGHT`: backlight, n/256, default 128.
- `LCD_MADCTL`: 0x00: connector at the top, 0xC0: at the bottom.
- `PAGE_ROWS`: u8g2 page buffer of 1 or 2 tile rows for clutclock,
  graphics and mui, default the full screen.

Change an option with `make -B` or after `make clean`.

## ClutClock demo

Screen update of ClutClock, measured on the board: the whole clock drawn by u8g2 and the whole screen sent, 240×280 in RGB444, SPI at 27 MHz.

| u8g2 buffer | RAM | draw and send |
|---|---|---|
| 1 tile row (`PAGE_ROWS=1`) | 1,521 bytes | 136 ms |
| 2 tile rows (`PAGE_ROWS=2`) | 1,761 bytes | 90 ms |
| full screen | 9,681 bytes | 43 ms |

RAM: the bitmap (240, 480 or 8,400 bytes), the tile map (525 bytes) and the CLUT (64 bytes), plus 692 bytes of variables and stack (the highest stack
use measured).

The code is in ITCM and not counted.

In all three cases, sending the whole display takes 32.2 ms: 29.9 ms of pixels over SPI, and the window commands of the 35 tile rows.
The rest of the time is drawing; in page mode u8g2 draws the clock once per page.
ClutClock waits for each transfer to end, so drawing and sending do not overlap.

Conclusion: using less memory means lower speed.

## Falling stars demo

Falling stars, measured on the board: 24 stars of 16×16 pixels drawn by Adafruit GFX, 240×280 in RGB444, SPI at 27 MHz.
The demo changes mode every 10 seconds, between updating individual stars or updating the whole screen.

| sent per frame | frames per second | clut_dma | draw and send |
|---|---|---|---|
| per star: the tiles each star left and entered, 24 requests | 50 (the set rate) | 4.9 ms | 18.7 ms |
| the whole screen, 1 request | 23 | 29.9 ms | 43.4 ms |

Where two stars share the same 8×8 tile, the tile has the color of one of them.

Conclusion: it is faster to update only the changed parts of the display.

## Soldering station demo

A soldering station in 24×24 Chinese (`fw/solder.c`): a home screen with the tip temperature, the status, the set temperature and the heater power, and a settings menu (u8g2 mui).
The layout follows [OpenT12](https://github.com/createskyblue/OpenT12); no code or images of it are used.
The soldering iron is simulated: the heater warms the tip, the tip loses heat to the room, a controller holds the set temperature.

| black and white | color |
|---|---|
| ![black and white](../../fig/solder-bw.png) | ![color](../../fig/solder-color.png) |

The same frame in black and white and in color, from `make sim TEST=solder`: the bitmap is the same, only the CLUT and the tile map differ.

Text is in gb24st, a 24×24 bitmap font (ISAS Song ti, GB2312), with the full-width Latin letters and digits at their ASCII codes: every character is 3×3 tiles on the grid of clut_dma.
`fw/font/gb24st.sh` makes `fw/font/u8g2_font_gb24st_t_solder.c` from the characters in `fw/font/solder.txt` (fontforge, bdfconv); a 24×24 Chinese character takes about 68 bytes.
The temperature is in u8g2 logisoso78.

`solder.c` is a u8g2 and mui application like any other: the u8g2 ST7789 driver, the u8g2 picture loop, and a byte function from the platform (the SPI).
clut_dma comes in through one file, `fw/u8x8_clut_dma.c`: its `u8x8_clut_stream_rgb444()` writes the clut_dma registers and starts it, in place of the software version in u8g2, a weak function.
The driver sets the window for each tile row and calls it; clut_dma reads the tiles, the tile map and the CLUT, and sends the pixels.
Without `USE_CLUT_DMA` the file is empty and the CPU expands the colors.
The file is linked as an object, not from a library; in an Arduino sketch, the function needs C linkage (`extern "C"`).

In `fw/`:

```
make solder        # the demo; keys over the uart (make term)
make demo-solder   # with keys sent over the uart, for a video (solder_demo.sh);
                   # OPTS: build options, default COLOR=1, OPTS= black and white
make sim TEST=solder COLOR=1   # the frames the display ought to show, from a simulation of the rtl
../../measure_solder.sh arm    # every variant below on the board, key b; no terminal open
```

Keys: `w` `s` set temperature, space or enter: menu, `e` sensor fault, `b` benchmark: 50 frames back to back.
In the menu: `w` `s` field, `a` `d` value, enter on 返回: back.

Build options of `make solder`; change an option with `make -B` or after `make clean`:

| option | |
|---|---|
| `PAGE_ROWS=n` | the u8g2 buffer: n tile rows, default 2; 35 the full screen |
| `COLOR=1` | a tile map and a CLUT of 16 pairs; else black and white (`NO_MAP`, the CLUT one word) |
| `USE_CLUT_DMA=0` | no clut_dma: the CPU expands the colors with `u8x8_clut_stream_rgb444()` of the u8g2 branch `clut` and writes the bytes to the SPI; default 1, clut_dma (`fw/u8x8_clut_dma.c`) |

Measured with `../../measure_solder.sh arm`: Cortex-M1 at 54 MHz, SPI at 27 MHz, 240×280, key `b`.
RAM for the display: the bytes in fbmem.
CPU time for sending: the time per frame the CPU spends sending the picture, everything but the drawing: the window commands, and in software the color expansion and every byte to the SPI (busy), with clut_dma the wait until it is done (waiting: with an interrupt the CPU could do other work).

| variant | RAM for the display, b/w / color | per frame, b/w / color | CPU time for sending, color |
|---|---|---|---|
| software, 2 rows | 488 / 1,072 bytes | 151.4 / 153.5 ms | 91.1 ms, busy |
| 1 row | 248 / 832 bytes | 133.0 / 133.2 ms | 32.2 ms |
| 2 rows | 488 / 1,072 bytes | 93.9 / 94.0 ms | 32.2 ms |
| full screen | 8,408 / 8,992 bytes | 57.8 / 57.8 ms | 32.2 ms |

- Color costs RAM, not time: with clut_dma, black and white and color take the same time. The CPU draws in black and white either way, and clut_dma reads the map and CLUT words beside the bitmap; the SPI stays the limit.
- Sending a whole screen takes 32.2 ms: 29.9 ms of pixels (240×280 in RGB444 at 27 MHz), and the window commands the u8g2 driver sends before each of the 35 tile rows. The CPU waits for it.
- Fewer tile rows take less RAM and more time: u8g2 draws the whole screen once per page.
- The drawing time varies by a few ms with what is on the screen; the figures are from one run.
- Variables: 348 bytes (u8g2 and mui 296). The highest stack: 656 bytes with clut_dma, 752 in software, with the menu. Code and fonts: about 15 kB in ITCM.

## Speed gauge demo

![The speed gauge at 194 km/h, landscape](../../fig/async.png)

A speed gauge (`fw/async.c`, `make async`): the whole screen in one clut_dma request, interrupt driven; the CPU sleeps while the screen is sent.

Adapted from 06-Auto-Guage of [nishad2m8/T-Display-S3-YT](https://github.com/nishad2m8/T-Display-S3-YT), an LVGL gauge on a LilyGO T-Display S3; here in 1 bpp with colors per tile, drawn with u8g2, in landscape, 280×240 (MADCTL with MV, `ASYNC_MADCTL`; only this demo).

The image: the frame buffer read from the board (here the RISC-V build), at twice the size, as clut_dma sends it.

The CLUT does the animation.
The band is drawn once: 11 segments, each in its own three tile columns and its own CLUT entry; a segment is lit or dim by its CLUT entry alone, without drawing.
The scale numbers are in tiles of their own and do not change.
Per frame, between two sends, only what changed: the CLUT entries of the segments, the digit cells of the speed, the FPS and CPU % lines.
Then one request for the whole screen, and `wfi` until the clut_dma interrupt (IRQ 10, `EXTINT[0]`).

Measured over a whole drive cycle; FPS and CPU % as on the display, smoothed over about 64 frames:

| | Cortex-M1, 54 MHz, SPI 27 MHz | GoRV32, 24 MHz, SPI 12 MHz |
|---|---|---|
| sending a whole screen | 29.9 ms | 67.2 ms |
| frames per second | 30 to 32 | 14 |
| CPU | 3.4 to 8.6 % | 3.5 to 6.2 % |

- RAM for the display: 8,989 bytes, the buffer (8,400), tile map (525) and CLUT (64).
- The SPI is the limit. A frame is sending the screen, waiting until sending ends, then updating what changed (the segment CLUT entries, the speed, FPS and CPU %). The updates wait because clut_dma reads the buffer and the CLUT while it sends. The CPU sleeps the rest.
- The CPU % is low because only a few digits are drawn per frame; a screen drawn anew every frame costs more.
  Nearly all of the CPU time is drawing the speed digits; switching segments in the CLUT takes 5 µs per frame, starting to send 9 µs (Cortex-M1).

## Anti-aliased menu demo

| main menu | values, a radio button with the focus |
|---|---|
| ![main menu](../../fig/mui2bpp-main.png) | ![values](../../fig/mui2bpp-values.png) |

A menu with mui in English and Chinese, at 2 bits per pixel, anti-aliased (`fw/mui2bpp.c`, `make mui2bpp`).
The library, the menu and the fonts are in [`mui_2bpp`](../../mui_2bpp/README.md): a minimal u8g2 for the 2 bpp bitmap of clut_dma, enough for mui.
The field with the focus and the value being edited are colors of their tiles, not drawn; checkboxes, radio buttons and the status icons are glyphs (Material Symbols).

The frames: from `make sim-mui2bpp`, at twice the size.

The u8x8 ST7789 driver of u8g2 sends a tile row at a time.
clut_dma comes in through `fw/u8x8_clut_dma_2bpp.c`: a request with CTRL DEPTH 1, 2 bpp, for each tile row.
Without `USE_CLUT_DMA` the CPU expands the colors (`mui_2bpp/src/u8x8_clut_2bpp.c`).
The buffer, the tile map and the CLUT are in fbmem (`fw/mui2bpp.h`): CLUT 128 bytes, tile map 450, bitmap 14,400: 14,978 bytes; 14,984 of 16,384 with the alignment of the bitmap.

In `fw/`:

```
make mui2bpp       # the demo; keys over the uart (make term)
make sim-mui2bpp   # the menu through the rtl twice, the cpu expanding the colors
                   # and clut_dma: sim-mui2bpp/{cpu,dma}/frame_NN.png
make demo-menu     # with keys sent over the uart, for a video (mui2bpp_demo.sh);
                   # MENU_OPTS: build options, default STATS=1
```

Keys: `w` `s` or up down: field, space or enter: select, `i` other status icons, `b` benchmark: 20 screens.

Build options of `make mui2bpp`; change an option with `make -B`:

| option | |
|---|---|
| `PAGE_ROWS=n` | the buffer: n tile rows; default 30, the whole screen |
| `USE_CLUT_DMA=0` | no clut_dma: the CPU expands the colors and writes the bytes to the SPI; default 1, clut_dma (`fw/u8x8_clut_dma_2bpp.c`) |
| `STATS=1` | after each key the tile rows sent and the time on the uart; key `f`: 20 focus changes; the about form shows the last partial update (a focus change, a select in a field) and the last whole screen |

`make sim-mui2bpp` sends 10 screens through the RTL both ways, in about 2.5 minutes: 390,298 bytes to the display, the same with clut_dma (135 requests) as with the CPU. A focus change sends only the tile rows of the two fields: 8 or 4 tile rows instead of 30.

Measured with key `b`: Cortex-M1 at 54 MHz, SPI at 27 MHz, 240×240 in RGB444, a whole screen drawn and sent.

| variant | RAM for the display | per screen | code and fonts (ITCM) |
|---|---|---|---|
| software | 14,978 bytes | 102.8 ms | 24,592 bytes |
| clut_dma | 14,978 bytes | 40.0 ms | 24,540 bytes |

- Sending a whole screen: 86,400 bytes of pixels, 25.6 ms at 27 MHz, and the window commands of the 30 tile rows. The rest is drawing: mui draws the form anew. A focus change draws and sends only the tile rows of the field that had the focus and of the field that has it.
- A focus change to the next field: 8 tile rows, 13.3 ms (`make -B mui2bpp STATS=1`, key `f`: 20 focus changes from the first field of a form; with STATS=1 each key prints its tile rows and time).
- A select in a field, as a checkbox, or entering and leaving edit mode: only the tile rows of the field, 4 tile rows, 8.7 ms for a checkbox, 10.8 ms for the baud rate (`STATS=1`).
- In software the CPU expands every pixel: 2.6 times as long.
- The fonts: the text 130 glyphs, 35 of them Chinese, 10,410 bytes; the status icons 928 bytes; the controls 536 bytes.
- RAM and stack of the menu, measured on both boards: [mui_2bpp](../../mui_2bpp/README.md#ram).
- After a load the first line on the uart is at times garbled: openocd still uses the USB bridge of the board, which also carries the uart. `make mui` shows the same.

## Test vectors on the board

`fw/vec.py` runs the requests of a test vector directory on the board: the format of `tb/tb_clut_dma.v`, written by `tb/ref.c` or by minimal-ui's `examples/rtl_requests.rs`. Each request is captured on the display's SPI with `../../sigrok/` and compared with `expected.txt`, byte for byte.

```
python3 vec.py pack OUT SRC...      # the requests in groups that fit in fbmem
python3 vec.py pack --rv OUT SRC... # the same for the GoRV32 of ../tang_nano_20k_riscv_fbmem
python3 vec.py screen OUT SRC FMT   # a whole screen: the first 240 x 8 request of
                                    # format FMT (0x29, 0x39) 30 times; also --rv
python3 vec.py sim OUT              # each group through ../../../build/sim (make build/sim)
python3 vec.py run OUT              # each group on the board
python3 vec.py run --rv OUT         # on the GoRV32 of ../tang_nano_20k_riscv_fbmem
```

- `pack`: a vector directory has a memory image of 64 KiB, fbmem 16 KiB (32 KiB with `--rv`). Each request gets its own copy of the bitmap, map and CLUT words it reads, with the same low address bits; the rest of the data 0xA5. A group: what fits below the table of `vec.c`, at most as many requests as the table holds, about 30 ms on the wire. A request too large for fbmem alone is skipped and listed. `OUT/target`: the processor packed for; `run` checks it.
- The table of `vec.c`, per build (`VEC_OFS`, `VEC_MAX` in `vec.c`, `table`, `vec_max` in `vec.py`): on the Cortex-M1 at fbmem 0x3C10, 20 requests, to the top of the 16 KiB (the stack is in DTCM), 15,376 bytes of data below it; on the GoRV32 at fbmem 0x7000, 32 requests, the stack above it, 28 KiB of data. `vec.c` writes its `VEC_MAX` into the table at the start, and `vec.py` checks it.
- `run`: the bitstream in the sram (`make load`), the probe on SWD, the DSLogic on the display (`../../sigrok/README.md`). openocd loads `fw/vec.elf` and each group, both verified. `vec.c` sends the requests of its table, each in a window at the top left, and writes the cycles from START to DONE and the STATUS of each. A capture for each group, armed before the requests start, about 6 seconds a group. In each group directory: `cap.sr`, `check.txt` (`check.py`), `board.txt`; a summary in `OUT/run.txt`.

Measured at 54 MHz, SPI at 27 MHz:

| vectors | requests | the same bytes | DONE |
|---|---|---|---|
| `ref`: 1 bpp | 258 | 258 | 258 |
| `ref bpp48`: 1, 2, 4, 8 bpp, RGB565, RGB444, RGB666 | 711 | 711 | 711 |
| minimal-ui, 4 and 8 bpp | 1,840 | 1,840 | 1,840 |
| minimal-ui, 2 bpp, batches 0 to 3 | 260 | 260 | 260 |

- `ref bpp48` in 159 groups, the table at 0x3C10; with the table at 0x3800 the three 2 bpp requests of 240 × 240, 14,400 bytes of bitmap each, were skipped. They: the same bytes, DONE, 16.0 cycles a byte.
- No gap on the SPI: the longest gap between two bytes 4 ns, under a sample; START to DONE 11 to 33 cycles more than 16 a byte.
- A whole screen of 240 × 240 in RGB444, 30 requests of 8 pixel rows, the same request of minimal-ui's vectors 30 times: 25.95 ms on the wire at 4 bpp and at 8 bpp, from the first CASET to the end of the last pixel; the pixels alone 25.6 ms.
