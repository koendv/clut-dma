# clut-dma

A simple graphics engine for microcontrollers.
clut_dma stands for color lookup table, direct memory access: DMA of bitmaps of 1, 2, 4 and 8 bits per pixel (bpp) to SPI displays, with hardware color lookup.

Images are stored as a bitmap with a color lookup table. A 240×240 display needs from 1.0 to 4.4 KB of RAM, depending on the bits per pixel chosen, instead of 112.5 KB for a 240×240 RGB565 frame buffer.

The colors can be expanded in software or in hardware. The hardware, clut_dma, costs about 7,000 gates, less silicon area than 3 KB of SRAM. clut_dma saves CPU time, reduces latency, and avoids SPI buffers with RGB data.

[Getting started](GETTING_STARTED.md), [in an MCU](rtl/README.md#in-an-mcu), [publication](https://doi.org/10.5281/zenodo.23835660).

[![Soldering station demo](fig/video-solder.png)](https://github.com/user-attachments/assets/d9fa294f-a89f-43bc-a5d2-24bb9b5f8a9a)

Demo of a soldering station. RISC-V, 24 MHz. SPI 12 MHz. 15.2 KB code, 2 KB RAM.

[![Speed gauge demo](fig/video-gauge.png)](https://github.com/user-attachments/assets/165b180b-a101-4308-9619-e7595eb9faf1)

Demo of a speed gauge. Arm Cortex-M1, 54 MHz. SPI 27 MHz. 11.7 KB code, 9.5 KB RAM.

[![u8g2 and Adafruit GFX demos](fig/video-libs.png)](https://github.com/user-attachments/assets/f89a8a39-6c49-4301-85ad-97cf050af0f2)

Demo of the u8g2 and Adafruit GFX graphics libraries. RAM from 1.5 to 9.5 KB, with a page buffer of one tile row to the full screen.

[![Anti-aliased menu demo](fig/video-menu.png)](https://github.com/user-attachments/assets/3793fe2d-31be-40c8-ab41-4692cc9a6396)

Demo of an anti-aliased menu, English and Chinese. RISC-V, 24 MHz. SPI 12 MHz. 24.9 KB code, of which 11.6 KB fonts; 3.2 KB RAM, of which 2.4 KB for the display, with a page buffer of 4 tile rows. Focus change in 27 ms. Full screen update in 90 ms.

## Description

This is a proof of concept of a color display peripheral for small microcontrollers. To my knowledge, no commercial MCU has this peripheral.

The videos show a RISC-V and an Arm core, running inside a Tang Nano 20K FPGA.
The display in the demos is an ST7789, 240×280.
Synthesis estimates the graphics engine at about 7,000 gate equivalents, with no dedicated RAM blocks or multipliers. The connection to the bus and the SPI of the MCU comes on top.

The CPU draws a bitmap in black and white, or using indexed color: 1, 2, 4, or 8 bpp.

Features:

- On-the-fly color expansion during DMA.
- Palettes (CLUT) per 8×8-pixel tile at 1 and 2 bpp.
- Palette entries fetched directly from system memory.
- Direct streaming to SPI, in RGB565, RGB444 or RGB666.
- No dedicated palette or frame buffer RAM within the peripheral.

![clut_dma engine architecture](fig/engine-architecture.svg)

The engine reads bitmap, tile map and palette from system memory, and streams pixels to the SPI.

The tile-based modes suit displays on industrial tools. At 4 and 8 bpp, graphics can have color per pixel. At 8 bpp, color gradients and photos converted to indexed color are possible.

This makes it possible to use commodity SPI displays on microcontrollers too small for a full RGB frame buffer.

## Comparison

A conventional frame buffer stores the image as 16-bit RGB color per pixel.
Updating the display is reading the frame buffer from memory with DMA, and sending it to the display with SPI.

Here the image is stored as:

- a bitmap of 1, 2, 4 or 8 bits per pixel;
- for 1 and 2 bpp, the image is divided into tiles of 8×8 pixels, and each tile has a 4-bit index in a CLUT;
- for 4 and 8 bpp, the pixel is used as index in a CLUT directly.

Tile map and CLUT are stored in flash or RAM.

This gives the following resolutions:

| bits per pixel | text | color resolution | number of colors | display RAM |
| --- | --- | --- | --- | --- |
| 1 bpp | aliased | 8×8 pixels | 16 foreground/background pairs | 1.0 KB |
| 2 bpp | anti-aliased | 8×8 pixels | 16 foreground/background pairs, each with two blends | 1.6 KB |
| 4 bpp | anti-aliased | 1 pixel | 16 colors | 2.4 KB |
| 8 bpp | anti-aliased | 1 pixel | up to 256 colors | 4.4 KB |

Display RAM for 240×240 pixels:

- 1 bpp: a buffer of 16 pixel rows, the tile map of the whole screen, and CLUT.
- 2, 4 and 8 bpp: RAM used by the demo menu of [minimal-ui](https://github.com/koendv/minimal-ui); at 2 bpp, with a buffer of 2 tile rows.

For comparison: a conventional RGB565 frame buffer for 240×240 pixels requires 112.5 KB. A partial buffer of 1/10 of the screen, the minimum [LVGL](https://github.com/lvgl/lvgl) recommends, requires 11.3 KB.

At 1 and 2 bpp, all pixels in an 8×8 tile share one foreground and one background color. Align colored items to the 8-pixel grid, or use 4 or 8 bpp.

For anti-aliased text, the CLUT contains the blends between text and background color.

The color expansion is simple enough to be done in hardware, between the DMA read and the SPI write.
The color resolution is sufficient for user interfaces: text, numbers, menus, simple graphics.

## Modes

clut_dma has five modes:

- 1, 2, 4 and 8 bpp, row layout (four modes): the image is arranged in pixel rows.
- 1 bpp, vertical layout (one mode): this is the memory layout of the [u8g2](https://github.com/olikraus/u8g2) graphics library. The image is arranged in 8×8 pixel tiles. 8 consecutive bytes are the 64 pixels of an 8×8 tile.

## Anti-aliasing

![anti-aliasing comparison](fig/menu-1bpp-2bpp.gif)
Comparison between 1 bit per pixel text and 2 bits per pixel anti-aliased text.

1 bpp uses the least memory, but characters may look jagged.
2 bpp uses a little more memory, and allows anti-aliasing: the edges of characters look smooth.

| English | Chinese |
|---|---|
| ![The values form of the anti-aliased menu, English](fig/mui2bpp-values.png) | ![The values form of the anti-aliased menu, Chinese](fig/mui2bpp-values-zh.png) |

The anti-aliased menu demo, 2 bits per pixel.

## Demos

The demos show patterns of using clut_dma.

The u8g2 and Adafruit GFX demos use clut_dma as a drop-in. The drawing code does not change; one file replaces the software color expansion with a clut_dma request.

The [speed gauge demo](fpga/tang_nano_20k_arm/README.md#speed-gauge-demo) sends the whole screen in one request, at the full speed of the SPI. An interrupt signals DMA completion, and the CPU waits for the last SPI bytes to be sent. The CPU is free while clut_dma sends: on the Cortex-M1, the gauge runs at 30 to 32 frames per second, with the CPU 3.4 to 8.6% busy. This is the way to save time.

For fast updates, an icon is not redrawn:

- the icon is drawn once, at startup, all its tiles in one CLUT entry;
- to switch the icon off, set the foreground and background of the entry to the same color;
- to switch the icon on, set foreground and background to different colors.

The speed gauge is animated this way: the band is drawn once, and switching a segment on or off is a CLUT write.

The [soldering station demo](fpga/tang_nano_20k_arm/README.md#soldering-station-demo) uses 24×24-pixel Chinese characters: a character is 3×3 tiles. When characters are a multiple of 8 pixels, each character can have its own colors ([rules](fpga/tang_nano_20k_arm/README.md#per-character-color)).

The [anti-aliased menu demo](fpga/tang_nano_20k_riscv/README.md#anti-aliased-menu-demo) is in English and Chinese, and uses the [menu system](mui_2bpp/README.md). A whole 240×240 screen, drawn and sent:

| | software | clut_dma | SPI minimum |
|---|---|---|---|
| Cortex-M1, 54 MHz, SPI 27 MHz | 102.8 ms | 40.0 ms | 25.6 ms |
| GoRV32, 24 MHz, SPI 12 MHz | 172.3 ms | 89.7 ms | 57.6 ms |

## Hardware and software

Hardware (clut_dma) compared with software ([minimal-ui](https://github.com/koendv/minimal-ui) without clut_dma):

The memory saving comes from the data format: bitmap plus tile map plus color lookup table. Software gets the memory saving, too.
The hardware gets a bit of additional memory saving: no SPI buffers with RGB data needed.

The hardware also saves CPU time and reduces latency.
The hardware sends the screen at close to the speed of the SPI, while the CPU is free for other tasks if the software is interrupt-driven.

## Rust crate

[minimal-ui](https://github.com/koendv/minimal-ui) is a Rust crate for a user interface on a small SPI display. _minimal-ui_ draws anti-aliased color menus at 2 bpp, in little RAM. Menus are written as typed Rust forms.

_minimal-ui_ runs in two ways:

- in software, using DMA and SPI;
- in hardware, using clut_dma.

[![PY32 demo](fig/py32f030_screenshot.png)](https://github.com/user-attachments/assets/1ee01054-e872-4254-b458-5caf5f7ac49b)

PY32F030, 48 MHz, ST7789, 240×280. 2.2 KB RAM used. In software, without clut_dma.

## Development environment

[![desk](fig/desk_small.jpg)](fig/desk_big.jpg)

Desk setup: logic analyzer, FPGA board, LCD and CMSIS-DAP adapter.

![Development environment](fig/devenv.svg)

Workflow: every step has a feedback path.

AI agents were used during development.

For questions, use an agent:

```
Look at https://github.com/koendv/clut-dma . Explain the algorithm used for 2 bpp.
```

## Prototype

The graphics engine is one Verilog file, [`rtl/clut_dma.v`](rtl/clut_dma.v).
Description in [`rtl/README.md`](rtl/README.md).

Engine verification:

- invariants proven with SymbiYosys;
- verified in simulation;
- output compared byte for byte with a software reference;
- running on two processors:
    - [Arm](fpga/tang_nano_20k_arm/README.md), Gowin Cortex-M1, 54 MHz;
    - [RISC-V](fpga/tang_nano_20k_riscv/README.md), Gowin GoRV32, 24 MHz.

Both cores run the same demos. Build instructions: [GETTING_STARTED.md](GETTING_STARTED.md).

## License

Code: BSD-2-Clause. Text of the publication: CC BY 4.0.

The methods are free to use: they are published as prior art, and the author will not enforce patents on them ([defensive publication](https://doi.org/10.5281/zenodo.23835660)).

## See also

The same color expansion in software, without the DMA engine:

- [u8g2, branch clut](https://github.com/koendv/u8g2/tree/clut): u8g2 with color drivers for ST7789, ILI9341 and GC9A01 displays, for Arduino.
- [micropython-u8g2](https://github.com/koendv/micropython-u8g2): u8g2 graphics and mui menus for MicroPython, with the same color drivers.
