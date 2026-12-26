# clut_dma.v

For the MCU designer. The DMA engine is one Verilog file,
[`clut_dma.v`](clut_dma.v). It reads a bitmap of 1, 2, 4 or 8 bits per
pixel, a tile map and a color lookup table from memory, and sends RGB565, RGB444 or
RGB666 pixels straight to an SPI display. Its header comment is the
reference; this page is the overview. The bus adapters, the FPGA builds and
the test harnesses around it exist to show that this one file works.

## Description

Three areas in memory:

- a bitmap of 1, 2, 4 or 8 bits per pixel (CTRL DEPTH), in which the CPU draws;
- at 1 and 2 bpp, a tile map, with a 4-bit index for each 8×8 tile; not needed if the image is black and white (monochrome).
- a color lookup table (CLUT): at 1 bpp 16 foreground/background color pairs, at 2 bpp 16 sets of 4 colors, at 4 bpp 16 colors, at 8 bpp up to 256 colors.

There is no color frame buffer anywhere.

The bitmap is in one of two layouts:

- row layout: a byte is 8 pixels of a pixel row, leftmost pixel in bit 7, as the 1-bit buffers of LVGL and Adafruit GFX;
  at 2, 4 and 8 bpp, 4, 2 or 1 pixels per byte, leftmost pixel in the high bits;
- vertical layout, the tile layout of u8g2, 1 bpp only: a tile is 8×8 pixel, stored as 8 consecutive bytes.
  byte *c* is pixel column *c*, bit *r* is pixel row *r*, top pixel in bit 0.

A request is a rectangle that starts on a tile. A whole screen is one request. The CPU writes:

- FB_START: the bitmap address of the first tile.
  Row layout: the byte of the top left pixel, any address at 1 bpp, even at 2 bpp, word aligned at 4 and 8 bpp.
  Vertical layout: the first byte of the top left tile, 8-byte aligned;
  for u8g2 this is the tile pointer it passes to the display driver.
- MAP_START and MAP_NIBBLE: the byte of the tile map with the entry of the first tile, and which nibble (0 low, 1 high).
- If CTRL bit NO_MAP is set, there is no tile map: every tile has CLUT entry 0, and the engine reads no map.
  At 4 and 8 bpp there is never a tile map.
  For a plain bitmap the CLUT is then one word:
  0xFFFF0000 for white on black, 0x0000FFFF for black on white, in every RGB format.
- The CLUT is an array of halfwords, little endian, each a color. The color index selects the halfword:
  at 1 bpp {tile entry, pixel}, so an entry is the halfwords {background, foreground};
  at 2 bpp {tile entry, pixel code}, an entry is {color 0, color 1, color 2, color 3};
  at 4 and 8 bpp the pixel itself.
  The address of the CLUT word is the CLUT address OR the word index: no adder.
  So the CLUT is aligned to its size rounded up to a power of two, at least 64 bytes: 64 for 16 entries at 1 bpp or 16 colors at 4 bpp, 128 for 16 entries at 2 bpp, 512 for 256 colors.
- LINE_STRIDE: the bitmap bytes from a line to the next.
  In row layout from a pixel row to the next (the tiles per row × bits per pixel); a multiple of 4 at 4 and 8 bpp.
  In vertical layout from a tile row to the next (8 × the tiles per row).
  The tile map has as many tiles per row as the bitmap; its stride follows from LINE_STRIDE.
- SIZE: width and height in pixels.
  The RTL supports displays where pixel rows or columns are not a multiple of 8 (e.g.: ILI9225: 220 rows).
  A last tile of fewer than 8 pixels is sent in part.
  RGB444 requires the width to be an even number of pixels.

With the Verilog parameter CACHE = 0 the engine reads the map, bitmap and CLUT words for every tile, at 4 and 8 bpp a CLUT word for every pixel.
With CACHE = 1 (default) the engine reads them only when the next tile, or at 4 and 8 bpp the next pixel, needs a different map, bitmap or CLUT word.
With the Verilog parameter VERT = 0 the engine has no vertical layout, for libraries that draw in row layout (LVGL, Adafruit GFX), not u8g2.
With CACHE = 0 the engine reads every word and may underrun the SPI at high wait states.
Use CACHE = 0 to tell a cache fault from a fault elsewhere.

The engine walks through the frame buffer and tile map, as a DMA channel steps its addresses.
For memory with less than 32 wait states, and with the default CACHE = 1, speed is limited by the SPI frequency.

In simulation (`make measure`: whole 240×240 screens, random tile map, SPI at the system clock, memory reads of 2 cycles):

- row layout: 10.9 word reads per tile, one read per 101 cycles, the bus busy about 2% of the cycles;
- vertical layout: 24.7 word reads per tile, one read per 45 cycles, the bus busy about 4.5% of the cycles;
- 2 bpp, row layout: 20.2 word reads per tile, one read per 55 cycles, the bus busy about 3.6% of the cycles.

On the boards, in the soldering station demo, color takes no time: a frame in color takes as long as in black and white, on both builds, within 1%.
The map and CLUT words are read beside the bitmap words, in the margin the SPI leaves; the SPI stays the limit.
The CPU draws in black and white either way; color only costs the RAM of the map and the CLUT
([ARM](../fpga/tang_nano_20k_arm/README.md#soldering-station-demo), [RISC-V](../fpga/tang_nano_20k_riscv/README.md#soldering-station-demo)).

## Registers

| offset | register | |
|---|---|---|
| 0x00 | CTRL | bit 0 START (write 1), bits 2:1 FORMAT (0 RGB565, 1 RGB444, 2 RGB666), bit 3 IRQ_EN, bit 4 VERT, bit 5 NO_MAP, bits 7:6 DEPTH (0 1 bpp, 1 2 bpp, 2 4 bpp, 3 8 bpp; 0 with VERT) |
| 0x04 | STATUS | bit 0 BUSY, bit 1 DONE, bit 2 ERR; DONE and ERR: write 1 to clear |
| 0x08 | FB_START | bitmap address of the first tile |
| 0x0C | MAP_START | map byte with the entry of the first tile |
| 0x10 | CLUT | CLUT address, aligned to the CLUT size rounded up to a power of two, at least 64 bytes |
| 0x14 | LINE_STRIDE | bits 15:0 |
| 0x18 | MAP_NIBBLE | bit 0 |
| 0x1C | SIZE | bits 11:0 W, bits 27:16 H, in pixels |

As in a DMA channel, the engine updates FB_START, MAP_START, MAP_NIBBLE and H during a transfer; write them again for the next request.
ERR, instead of DONE at the end of the request:

- a memory read failed. The word is taken as 0 and the engine makes no more reads; every later word is 0. The request still sends all W × H pixels.
- an address overflow. FB_START and MAP_START advance by 24-bit adders (the map in nibbles, 25 bits); bits 31:24 pass through.
  A sum that is used, a read address or FB_START or MAP_START at the end of a line, with a carry out of bit 23 sets ERR; the reads go on at the wrapped addresses.
  So a bitmap or tile map must not cross a 16 MiB boundary.

## Ports

clut_dma has no bus of its own. It has three simple ports, and a small adapter outside the module connects them to the bus of the MCU:

- register port: `reg_wr` and `reg_rd` are one-cycle strobes, with `reg_addr` (bits 4:2 of the offset) and `reg_wdata`.
  A write takes effect in the cycle of `reg_wr`; `reg_rdata` is valid in the cycle after `reg_rd`. No wait states, no errors. `irq` = (DONE or ERR) and IRQ_EN, level, from a flip-flop; the CPU reads the cause in STATUS, so the IRQ line can be shared.
- memory read port: one word read at a time. `rd_addr` is stable while `rd_req` is high; `rd_ack` comes with `rd_data`, and with `rd_err` if the read failed.
- byte stream: `byte_valid`, `byte_data`, `byte_ready`, to a byte-wide SPI master.

All outputs come from flip-flops.

## Size

A quick estimate: synthesized with Yosys to generic 2-input gates (`make size`):

| | flip-flops | gates | gate equivalents |
|---|---|---|---|
| CACHE = 1 (default) | 425 | 2,204 | 6,350 |
| CACHE = 0 | 390 | 2,148 | 5,984 |
| VERT = 0 | 419 | 2,095 | 6,116 |

Gate equivalents: NAND2 = 1, weights in `tb/ge.awk`.

In standard cells (`make sky130`): SKY130 HD (`sky130_fd_sc_hd`), 130 nm, typical corner, 1.8 V, 25 °C:

| | flip-flops | area, µm² | gate equivalents | with scan |
|---|---|---|---|---|
| CACHE = 1 (default) | 425 | 22,296 | 5,940 | 6,649 |
| CACHE = 0 | 390 | 20,913 | 5,571 | 6,222 |
| VERT = 0 | 419 | 21,424 | 5,708 | 6,406 |
| CACHE = 1, registers on APB (`apb_reg_slave`), reads through an AHB-Lite master (`ahb_rd_master`) | 461 | 23,616 | 6,292 | 7,060 |
| CACHE = 1, registers and reads on AHB-Lite (`ahb_reg_slave`, `ahb_rd_master`) | 470 | 23,955 | 6,382 | 7,166 |

How it was obtained:
- Yosys 0.70+255: `synth -flatten`, then `dfflibmap` and `abc` with the liberty `sky130_fd_sc_hd__tt_025C_1v80.lib` of OpenROAD-flow-scripts, commit 6db8d4d (URL and sha256 in the Makefile), then `stat -liberty`.
- The `lpflow` and `probe` cells are not used, nearly the cells the OpenROAD sky130hd platform excludes.
- Gate equivalents: the area divided by the area of `nand2_1`, 3.7536 µm² (`tb/sky130.awk`).
- With scan: each flip-flop counted at the area of its scan flip-flop (`dfrtp_1` 25.02 µm² as `sdfrtp_1` 31.28 µm², `dfstp_1` as `sdfstp_1`). A cell swap, area only: the scan chain wiring, the test control of the asynchronous reset and the test pins are not included.
- The adapters are synthesized alone and their area added.
- Synthesis only: no timing constraint, no placement, no clock tree. The bus matrix or arbiter of the MCU is not included.
- The library has no flip-flop with both an enable and an asynchronous reset, so an enable becomes logic before the flip-flop.
- `make size` counts generic gates with weights of its own; this count is of real cells, so the two differ.
`clut_dma.v` synthesizes to these standard cells unchanged.
No RAM: no frame buffer, no line buffer, no CLUT storage.
On the Gowin GW2AR-18 of the ARM build (`fpga/tang_nano_20k_arm/size.sh`): 833 LUTs, 73 ALUs, 399 flip-flops, no block RAM.

No multipliers, no memories. One clock, asynchronous active-low reset, all outputs from flip-flops.

## In an MCU

A small graphics engine for two kinds of MCU:
the lowest-cost parts, with 2 to 3 kB of RAM, where no color frame buffer fits;
and value MCUs with real-time tasks, where the CPU belongs to the control loop, not to the display.

### Connections

clut_dma has three connections; two of them decide the cost of the integration.

- Register slave. Cheap: for APB the adapter is wiring only (`apb_reg_slave.v`).
- Read master. A master port on the bus matrix: a port on the arbiter, a path to each memory it reads, and its place in the security and privilege attributes of the system (TrustZone, MPU).
  As delivered, clut_dma has a read port; in the RISC-V build an AHB-Lite master adapter (`ahb_rd_master.v`) connects it to a master port of its own.
  Built as a mode of an existing DMA channel, it uses the master port, the address registers, the interrupt and the request logic of that channel;
  about 165 of the 425 flip-flops are configuration registers, part of which the channel already has.
- Byte stream to the SPI. Not a bus port: in the prototypes it goes straight into the transmit path of the SPI (`spi_lcd.v`), without bus traffic per byte.
  In an MCU this is a stream input on the transmit path of the SPI peripheral, a small multiplexer.
  The alternative, the engine writing each byte to the SPI data register over the bus, is one bus write per byte: at an SPI of 27 MHz, 3.4 million writes per second, far more bus traffic than the reads.
  If the SPI takes 16-bit frames, half of that.

The cheapest integration is the engine inside the DMA channel, with its output into the SPI. That integration is described in the publication (section 4.6, variants 5 and 13), not built: the prototypes have a separate engine with its own master.

### Real-time properties

By construction of `clut_dma.v`:

- No CPU time during a transfer. Per request the CPU sets the display window and writes about six registers; one interrupt at the end. The CPU work depends on the number of requests, not on the number of pixels.
- One read outstanding: single word reads, no bursts. A bus master of higher priority waits at most for the one read in progress.
- The read rate is bounded by the SPI. The fetch stage hands one color at a time to the output: at most 3 reads (row layout, 1 bpp) or 4 (vertical layout, 2 bpp) per tile and pixel row sent; at 4 and 8 bpp one CLUT read per pixel and the bitmap words of the tile. On average far less: one read per 101 cycles (row layout) or 45 (vertical layout) with the SPI at the system clock (see Description).
- Read only. The engine never writes memory.
- Lowest bus priority is allowed. A read that waits can cause an SPI underrun: the transfer takes longer, the bytes are the same.
- A failed read stops the reads; the request runs to its end with the missing words as 0, and ERR is set instead of DONE.

When the application needs the whole CPU, the transfer in flight completes; only the next request waits. With page buffers, a long absence of the CPU in the middle of a frame shows: the upper tile rows are new, the lower ones still old, until the CPU starts the next request.

### Timing

The longest path runs from the depth register through the CLUT word of the pixel and its compare with the kept CLUT word into the shift register: about 11.4 ns on the GW2AR-18, Fmax about 88 MHz, at 54 MHz with 7.1 ns slack; the worst path of the Cortex-M1 in the same design has 1.3 ns.
In the same synthesis, without wires, the longest path inside clut_dma is about half the longest path inside the Hazard3 CPU; paths through the bus are not measured.

### Limits

- W and H up to 4,095 pixels; LINE_STRIDE up to 65,535 bytes.
- CLUT aligned to its size rounded up to a power of two, at least 64 bytes; map and 1 bpp row-layout bitmap at any byte, 2 bpp bitmap at an even byte, 4 and 8 bpp bitmap word aligned, vertical-layout bitmap 8-byte aligned.
- A bitmap or tile map does not cross a 16 MiB boundary.
- RGB565, RGB444 (W even) and RGB666.
- 1, 2, 4 and 8 bits per pixel; 2, 4 and 8 bpp in row layout only. At 2 bpp the code of a pixel selects one of the four colors of its CLUT entry (section 3 of the publication). Two bit planes (variant 16) are not built.

### Status

Done: formal invariants of the engine, and a data property at 4 and 8 bpp; synthesis to SKY130 HD standard cells, the engine and its bus adapters; the bus adapters proven against APB3 and AHB-Lite properties; simulation against u8g2 for 258 requests, with random memory latency and output stalls; two FPGA integrations; a u8g2 display driver (vertical layout) and an Adafruit GFX example (row layout); NO_MAP for a plain 1-bit bitmap, such as LVGL I1.

Not done: the integration as a mode of a DMA channel and as a stream input of an SPI peripheral; clock gating when idle (then only the register port needs a clock); placement and routing in a standard cell library; scan insertion.

## Two bitstreams

The same `clut_dma.v` runs in two FPGA builds on a Tang Nano 20K (Gowin GW2AR-18). Only the connection around it differs, because the two soft cores offer different ports.

| | [ARM](../fpga/tang_nano_20k_arm/README.md) | [RISC-V](../fpga/tang_nano_20k_riscv/README.md) |
|---|---|---|
| CPU | Gowin Cortex-M1, 54 MHz | Gowin GoRV32, 24 MHz |
| registers | APB, `apb_reg_slave.v` | AHB-Lite slave, `ahb_reg_slave.v` |
| memory reads | second port of a dual-port block RAM, `fbmem.v` | CPU On-Chip RAM, AHB-Lite master `ahb_rd_master.v` |
| frame buffer | 16 KiB fbmem, the CPU writes it over AHB | in the 32 KiB On-Chip RAM, with program and data |

ARM: the Cortex-M1 on this FPGA has few bus ports, one APB and one AHB slot, and no port through which a peripheral can read CPU RAM.
So the frame buffer is a dual-port block RAM on the AHB slot: the CPU writes it over AHB, clut_dma reads the second port.
`rd_err` is tied low.

RISC-V: GoRV32 has an AHB slave port, an AHB master port into its memory, and APB.
The registers are on the AHB slave; clut_dma reads the frame buffer, tile map and CLUT from CPU RAM through its own AHB-Lite master, as it would in an MCU.
The limits are those of the core on this FPGA: Fmax is about 30 MHz, and the 64 KB On-Chip RAM configuration is faulty, so the build runs at 24 MHz with 32 KiB for program and data.

The publication ([clut-dma.pdf](../clut-dma.pdf), source [clut-dma.md](../clut-dma.md)) describes this file.

## Bus adapters and test harnesses

Bus adapters, small and outside the IP:

- `fpga/tang_nano_20k_arm/rtl/apb_reg_slave.v`: APB3, wiring only.
- `fpga/tang_nano_20k_riscv/rtl/ahb_reg_slave.v`: AHB-Lite slave, one wait state on a read, ERROR on a byte or halfword transfer.
- `fpga/tang_nano_20k_riscv/rtl/ahb_rd_master.v`: AHB-Lite master, single word reads, HRESP to `rd_err`.

Tests of `clut_dma.v`:

- `tb/`: testbench. `ref.c` writes the memory and the requests, and the
  bytes u8g2 `u8x8_clut_stream_rgb565()` and `u8x8_clut_stream_rgb444()`
  send for them; `tb_clut_dma.v` compares the model with those bytes, and
  checks the number of memory reads and the registers at the end.
  `tb_ovf.v`: the address overflow at a 16 MiB boundary. `ge.awk`
  turns a yosys gate count into gate equivalents, for `make size`;
  `sky130.awk` the area in SKY130 HD cells, for `make sky130`.
- `rtl/clut_dma.v`: its `ifdef FORMAL` block holds the invariants of the engine.
- `formal/`: SymbiYosys.
  - `clut_dma.sby`: the invariants. Its covers of the vertical layout and of 2, 4 and 8 bpp take long and run in `nightly.sh` (tasks `cover_vert`, `cover_vert0`, `cover_depth`, `cover_depth0`, `cover_lvgl`).
  - `data.sby`: a data property at 4 and 8 bpp (`data.v`): the bytes of a free pixel of a free request of up to 8 pixels are those of its CLUT color, by the byte formats; with fixed timing, with and without cache.
  - `apb.sby`: clut_dma with `apb_reg_slave`, and spi_lcd, against APB3 slave properties (`fapb3_slave.v`).
  - `ahb.sby`: `ahb_reg_slave` and `ahb_rd_master` against AHB-Lite slave and master properties (`fahbl_slave.v`, `fahbl_master.v`).
  - `fbmem.sby`: the contents of fbmem.
- `fpga/tb/`: `tb_fabric.v`, testbench of the ARM fabric as the CPU uses it;
  `tb_frame.v` and `st7789.py`, the simulated display image of a firmware test.
- On the boards: the firmware of both builds, see the demo pages.

## Contents

- `rtl/clut_dma.v`: the DMA engine.
- `tb/`, `formal/`: tests, above.
- `fpga/rtl/`: shared by both builds: `spi_lcd.v` (SPI master for the
  display, with backlight PWM) and `fbmem.v` (dual-port memory, AHB-Lite for
  the CPU, a read port for clut_dma; ARM only).
- `fpga/tang_nano_20k_arm/`: the Cortex-M1 build. `rtl/clut_fabric.v`
  (clut_dma, fbmem and spi_lcd on one APB and one AHB slot),
  `rtl/apb_reg_slave.v`, top level, constraints, Gowin project, `fw/`.
  `size.sh`: the size of clut_dma in the FPGA. `fw/solder.c`: the
  soldering station demo, for both builds; `fw/font/`: its 24×24 font and
  the script that makes it; `fw/solder_demo.sh`: the demo with keys, for a
  video.
- `fpga/tang_nano_20k_riscv/`: the GoRV32 build. `rtl/clut_fabric_ahb.v`
  (clut_dma and spi_lcd, registers on AHB, reads over AHB, spi_lcd on APB),
  `rtl/ahb_reg_slave.v`, `rtl/ahb_rd_master.v`, top level, constraints,
  Gowin project, `fw/`.
- `fpga/measure_solder.sh`: the soldering station demo in every variant,
  measured on the board.
- `fpga/size/`: stubs of clut_dma and clut_fabric, for `size.sh`.
- `fpga/tb/`: tests of the fabric and of the firmware, above.
- `nightly.sh`: the overnight tests, on a snapshot of the last commit.
- `clut-dma.pdf`: the publication, as on Zenodo. `clut-dma.md`: its source.
- `fig/`: the figures of the publication and the pictures of the READMEs.
- `mui_2bpp/`: a minimal u8g2 for the 2 bpp bitmap, with mui menus and
  anti-aliased fonts ([mui_2bpp/README.md](../mui_2bpp/README.md)).

## Requirements

- OSS CAD Suite (tested 2026-10-28: Yosys 0.70, SymbiYosys with yices,
  Icarus Verilog 14, Verilator 5.053), on the PATH.
- u8g2 with the color drivers, branch
  [clut](https://github.com/koendv/u8g2/tree/clut) of koendv/u8g2, in
  `../u8g2` (or `make U8G2=...`).
- A C compiler, for `tb/ref.c` and `fw/host.c`; a C++ compiler for `make sim
  TEST=stars`.
- Adafruit GFX Library (tested 1.13.0), for `make stars`, in
  `~/Arduino/libraries/Adafruit_GFX_Library` (or `make ADAFRUIT_GFX=...`).
- `make sky130`: curl and network access the first time, for the liberty.
- PDF: pandoc, xelatex, Noto Serif CJK SC, rsvg-convert (for the figures).
- The FPGA builds need more: Gowin EDA, openFPGALoader, a cross compiler and
  OpenOCD. See the demo pages.

## Use

In the top directory:

```
make test          # simulate, compare with u8g2; also the read counts and registers
make test-nocache  # the same with CACHE = 0
make test-bpp48    # the tests of make test, then 2, 4 and 8 bpp, with CACHE = 1 and 0
make test-lvgl     # VERT = 0: the row-layout tests at 1, 2, 4 and 8 bpp
make ovf           # the address overflow at a 16 MiB boundary: ERR or DONE, CACHE = 1 and 0
make ahb           # the tests of make test behind the AHB-Lite adapters, and a bus error
make fabric        # the ARM clut_fabric as the cpu uses it, with the display window commands
make lint          # verilator lint of all rtl
make size          # yosys flip-flops, gates and gate equivalents: CACHE = 1 and 0, VERT = 0
make sky130        # area and gate equivalents in SKY130 HD cells, with and without scan, and the bus adapters
make formal        # SymbiYosys, the short tasks, about 6 minutes
make measure       # spi underrun for spi clock and memory wait states, all modes, about an hour;
                   # make measure WAIT_STATES="16 24 32" for external memory
make pdf           # clut-dma.pdf from clut-dma.md, README.pdf
make zip           # build/clut-dma.zip, the files of the last commit
make binzip        # build/clut-dma-bin-<commit>.zip: the bitstreams and firmware of both builds
./nightly.sh &     # the long tests, results in build/nightly/latest/summary.txt
```

`nightly.sh` also builds the firmware of both boards and runs the firmware
simulations (`make sim`) of the ARM build.
