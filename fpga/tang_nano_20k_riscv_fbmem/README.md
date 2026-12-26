# clut_dma on a RISC-V, with fbmem

The [RISC-V build](../tang_nano_20k_riscv/README.md) with the fabric of the
[ARM build](../tang_nano_20k_arm/README.md): a Gowin GoRV32 on a Tang Nano
20K, clut_dma reading its own dual-port block RAM, fbmem, as on the
Cortex-M1. The firmware stores nothing in the GoRV32's On-Chip RAM.

## Why

A store by the GoRV32 to its On-Chip RAM can change a bit of a word stored
a moment before. The test, run by the core: byte, halfword and word stores
over the RAM, ascending and descending, each read back at once and again
after the pass. Gowin EDA 1.9.12.04, Gowin_GoRV32 1.0, 24 MHz:

| RAM | wrong bytes in a run of six passes |
|---|---|
| On-Chip RAM, 64 KiB configuration, all ports (the RISC-V build) | 2,513 to 3,784 per 32 KiB |
| On-Chip RAM, 32 KiB configuration | 1,147 to 1,474 per 16 KiB |
| On-Chip RAM, 32 KiB, only UART1 in the IP | 892 to 1,224 per 16 KiB |
| a block RAM on the AHB slave port, the same program | 0 |
| fbmem of this build | 0 |
| the block RAM alone, the same passes by a state machine, no CPU | 0 in 409 rounds |

The read right after a store is always right; the wrong values appear
after later stores to the word or the one below it, in the descending
passes only. So the 32 KiB configuration is not correct either: it fails
less often. The fault is in the IP's path to its On-Chip RAM, not in the
block RAM. The tests and designs: minimal-ui's `gorv32-ram-fault/`.

## Hardware

| address | |
|---|---|
| 0x40000000 | On-Chip RAM, 32 KiB: the code and the constants, loaded over JTAG, then only read |
| 0xE8000000 | AHB slave port: fbmem, 32 KiB dual-port block RAM (`../rtl/fbmem.v`): the data, the stack, the frame buffer, tile map and CLUT |
| 0xF8000000 | APB: clut_dma registers, through `../tang_nano_20k_arm/rtl/apb_reg_slave.v` |
| 0xF8000040 | APB: spi_lcd |
| 0xF8000080 | APB: GPIO |
| 0xF0200000 | UART1, to the USB serial of the board |

`../tang_nano_20k_arm/rtl/clut_fabric.v`, with fbmem at 32 KiB (`FB_AW`), connects clut_dma,
fbmem and spi_lcd to the APB and the AHB slave port, as on the Cortex-M1.
The AHB master port of the GoRV32 is not used. The clut_dma interrupt is
on EXT_INT[0]. Block RAM 37 of 46 (the IP 21, fbmem 16), logic 8,940 of
20,736, hclk 24 MHz, Fmax 30.1 MHz with placement option 3 (`build.tcl`; 24.1 MHz
with the default): the longest path inside the IP, from its APB bridge to its
SPI flash controller.

fbmem and the On-Chip RAM, cycles of a loop iteration (one load or store,
three loop instructions):

| | fbmem | On-Chip RAM |
|---|---|---|
| word store | 4.0 | 5.0 |
| byte store | 3.0 | 4.0 |
| word load | 7.0 | 6.0 |
| byte load | 10.0 | 9.0 |

The wiring, the probe and the clock are those of the RISC-V build.

## Use

Generate the GoRV32 from `src/gowin_gorv32/gowin_gorv32.ipc` (32 KiB, AHB
master and slave, APB, UART1, user interrupts), as in the RISC-V build.
Then, in this directory:

```
make               # bitstream, impl/pnr/clut_rvf.fs
make load          # into the sram of the fpga
make flash         # into the flash of the board
```

minimal-ui's `boards/tang_nano_20k` runs on this build (`memory-rv.x`).

## Firmware

`fw/` builds the firmware of the [RISC-V build](../tang_nano_20k_riscv/README.md),
its tests and demos, unchanged: `fw/Makefile` includes
`../tang_nano_20k_riscv/fw/Makefile`, with the targets and build options
of that build (`make bit`, `make solder`, `make mui2bpp`, ...). Here
`fw/hw.h` has clut_dma on the APB, and `fw/rv.ld` puts the code and the
constants in the On-Chip RAM, the data, the bss, the buffers and the stack
in fbmem; at least 1 KiB of fbmem left for the stack.

Measured as in the RISC-V build, GoRV32 at 24 MHz, SPI at 12 MHz:

| | this build | RISC-V build |
|---|---|---|
| soldering station, color, full screen, key `b` | 115.2 ms | 109.9 ms |
| menu, a whole screen, key `b` | 89.5 ms | 89.7 ms |
| menu, a focus change, key `f` | 26.5 ms | 26.7 ms |
| speed gauge | 14 frames per second | 14 frames per second |

The CPU loads from fbmem take a cycle more than from the On-Chip RAM (the
table above): the soldering station, with its whole screen in fbmem, draws
a little slower.

The menu with a full buffer, as on the ARM build: `make mui2bpp
MUI2_PAGE_ROWS=30`, the bitmap of the whole screen, 14,400 bytes, in fbmem;
the bss 15,244 bytes, the rest of the 32 KiB for the stack. A whole screen
76.9 ms, a focus change 24.0 ms (`STATS=1`, keys `b` and `f`). The first
screen, 187,928 bytes on the SPI, is the same with `USE_CLUT_DMA=0`.

## Test vectors

`fw/` builds the test vector firmware of the ARM build,
`../tang_nano_20k_arm/fw/vec.c`, for the GoRV32: `fw/hw.h` has the
registers on the APB and fbmem at 0xE8000000, `fw/rv.ld` puts the code in
the On-Chip RAM and the data and the stack in fbmem. The table of `vec.c`
at fbmem 0x7000, 32 requests (`fw/Makefile`); the data of a group below it,
28 KiB, the stack above it.

```
make -C fw vec.elf
cd ../tang_nano_20k_arm/fw
python3 vec.py pack --rv OUT SRC...
python3 vec.py run --rv OUT
```

`vec.py` as in the [ARM build](../tang_nano_20k_arm/README.md#test-vectors-on-the-board),
the probe on JTAG (`rv.cfg`). openocd reaches the memory only while the
core is halted, so `vec.py` halts it for each access.

Measured at 24 MHz, SPI at 12 MHz; `ref bpp48` packed for this build (`pack --rv`, 109 groups),
the others in the groups of the Cortex-M1 run:

| vectors | requests | the same bytes | DONE |
|---|---|---|---|
| `ref`: 1 bpp | 258 | 258 | 258 |
| `ref bpp48`: 1, 2, 4, 8 bpp, RGB565, RGB444, RGB666 | 711 | 711 | 711 |
| minimal-ui, 4 and 8 bpp | 1,840 | 1,840 | 1,840 |
| minimal-ui, 2 bpp, batches 0 to 3 | 260 | 260 | 260 |

- No gap on the SPI: the longest gap between two bytes 4 ns, under a
  sample; START to DONE 0 to 21 cycles more than 16 a byte.
- The three 2 bpp requests of `ref bpp48` of 240 × 240, skipped in the
  16 KiB of the Cortex-M1's groups before, each 14,400 bytes of bitmap:
  the same bytes, DONE, 16.0 cycles a byte.
- A whole screen of 240 × 240 in RGB444, 30 requests of 8 pixel rows:
  58.3 ms on the wire at 4 bpp and at 8 bpp, from the first CASET to the
  end of the last pixel; the pixels alone 57.6 ms.
