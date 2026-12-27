---
title: "Color expansion of a frame buffer of 1, 2, 4 or 8 bits per pixel with a color lookup table in an MCU DMA engine"
author: Koen De Vleeschauwer
date: 2026-12-27, version 1.3
lang: en
CJKmainfont: NotoSerifCJK-Regular.ttc
CJKoptions:
  - FontIndex=2
  - BoldFont=NotoSerifCJK-Bold.ttc
  - '`BoldFeatures={FontIndex=2}`{=latex}'
geometry: margin=2.2cm
fontsize: 10pt
colorlinks: true
header-includes:
  - '`\usepackage{needspace}`{=latex}'
  - '`\renewcommand{\floatpagefraction}{0.8}`{=latex}'
  - '`\xeCJKDeclareCharClass{Default}{"00B7, "2018, "2019, "201C, "201D}`{=latex}'
---

## Abstract

A frame buffer holds 1, 2, 4 or 8 bits per pixel. A DMA engine in a
microcontroller (MCU) reads the frame buffer, looks up the color of each pixel in a color
lookup table (CLUT) in the same memory, and produces RGB565, RGB444 or
RGB666 pixels on the fly, straight into a serial display interface,
SPI. At 1 and 2 bits per pixel the image is divided in tiles of 8×8 pixels,
and a tile map gives each tile a 4-bit index into the CLUT: an entry is a
foreground/background color pair at 1 bit per pixel, and four colors at 2
bits per pixel, of which the code of the pixel selects one. At 4 and 8 bits
per pixel the pixel is the index, in a CLUT of 16 or up to 256 colors,
without a tile map. No frame in the pixel format of the display is stored
in the MCU. At 1 bit per pixel a 240×240 display needs 7.7 kB (7,714 bytes)
of RAM instead of 115 kB (115,200 bytes) for a 16-bit frame buffer.
The aim is to make color displays usable on microcontrollers that cannot afford a color frame buffer.
Changing a CLUT entry recolors every tile or pixel that uses the entry,
without redrawing in software. The engine has two stages that work in
parallel: a fetch stage that reads memory and hands over the color of one
pixel at a time, and a serializer that sends its bytes. The byte address of a
CLUT word is the CLUT address ORed with four times the word number, without an
adder.
The same expansion in the scan-out path of a display controller is also
described, and anti-aliasing at 2 bits per pixel and in two bit planes
(section 6).
This document is a defensive publication: it discloses the methods
described, and the variants listed in section 6, so that they are prior
art.
The author does not seek patent rights on these methods, and invites
their use to bring color displays to low-cost microcontrollers.

Keywords: DMA, color lookup table, palette, indexed color, bitmap, tile,
tile map, frame buffer, SPI display, microcontroller, 1, 2, 4 and 8 bits per
pixel, 1 bpp, 2 bpp, 4 bpp, 8 bpp, anti-aliasing, coverage,
menu, focus, partial update, per-character color, palette animation

CPC: G09G 5/06, G09G 5/024, G09G 5/28, G09G 5/30, G09G 5/395, G09G 5/399,
G09G 2340/08, G09G 2360/122, G09G 2350/00, G09G 2310/04, G06F 13/28,
G06T 2200/12, G06F 3/0482, G09G 2354/00

## 摘要

**在 MCU DMA 引擎中利用颜色查找表对每像素 1、2、4 或 8 位的帧缓冲区进行颜色扩展**

帧缓冲区中每个像素占 1、2、4 或 8 位（1 bpp、2 bpp、4 bpp、8 bpp）。
微控制器（MCU）中的 DMA 引擎读取帧缓冲区，并从同一内存中的颜色查找表
（调色板，CLUT）获取各像素的颜色。引擎实时生成 RGB565、RGB444 或 RGB666
格式的像素数据，直接送入串行外设接口（SPI）。在 1 bpp 和 2 bpp 模式下，图像划分为
8×8 像素的图块。图块索引表为每个图块提供一个 4 位的颜色查找表索引。
在 1 bpp 模式下，一个表项包含一对前景色和背景色；在 2 bpp 模式下，一个表项包含
四种颜色，由像素的 2 位编码选择其中一种。在 4 bpp 和 8 bpp 模式下，像素值直接作为
颜色查找表的索引，查找表分别包含 16 种颜色和最多 256 种颜色，无需图块索引表。

微控制器中不存储采用显示屏像素格式的整帧图像。对于 240×240 像素的显示屏，
1 bpp 模式仅需 7.7 kB（7,714 字节）的 RAM，而 16 位帧缓冲区需要
115 kB（115,200 字节）。本方法旨在使 RAM 容量不足以存放彩色帧缓冲区的微控制器
也能使用彩色显示屏。修改调色板中的一个表项，即可改变所有引用该表项的图块或像素的颜色，
无需软件重绘。引擎采用并行工作的两级流水线：取数级读取内存，每次传递一个像素的颜色；
串行输出级发送该颜色对应的各个字节。颜色查找表中一个字的字节地址由表的基地址
与字序号的四倍按位或得到，无需加法器。

本文还描述了显示控制器扫描输出路径中的相同颜色扩展方法，以及每像素 2 位和
两个位平面的抗锯齿方法（第 6 节）。本文为防御性公开，使所述方法及第 6 节所列
变体成为现有技术。作者不寻求就这些方法取得专利权，欢迎将其用于低成本微控制器的彩色显示。

关键词：DMA，直接存储器访问，颜色查找表，色彩查找表，调色板，索引色，位图，单色位图，图块，图块索引表，帧缓冲区，帧缓存，显存，前景色，背景色，颜色扩展，单色转彩色，SPI 显示屏，串行外设接口，彩色液晶屏，微控制器，单片机，抗锯齿，每像素 1 位，每像素 2 位，每像素 4 位，每像素 8 位，16 色，256 色，覆盖率，灰度抗锯齿，菜单，焦点，局部刷新，圆角，滑块，逐字符颜色，调色板动画

分类号（CPC）：G09G 5/06, G09G 5/024, G09G 5/28, G09G 5/30, G09G 5/395, G09G 5/399,
G09G 2340/08, G09G 2360/122, G09G 2350/00, G09G 2310/04, G06F 13/28,
G06T 2200/12, G06F 3/0482, G09G 2354/00

## 1. Problem

Small color displays with an SPI interface (ST7789, ILI9341, GC9A01,
ILI9488) are cheap and common. The microcontrollers that drive them often
have 4 to 64 KiB of RAM. A frame buffer of 16 bits per pixel for a
240×240 display is 115,200 bytes, more than the RAM of such an MCU.
Today the options are: redraw in small parts, stream pre-rendered images
from external flash, or expand colors in software while sending, which
keeps the CPU busy. The goal of this work is to bring such displays within reach of low-cost MCUs.

For user interfaces (text, numbers, menus, simple graphics) color per pixel
is usually not needed. Color per 8×8 tile is enough. Graphics libraries such as
u8g2 and Adafruit GFX already draw in a 1-bit frame buffer. Adding a
color per tile turns them into color libraries, without changing the
drawing code.

Some images need more colors than a tile can have: pictures, graphs, rounded
boxes. For these, each pixel can have its own color from a table of 16 or
256 colors. The frame buffer is then 4 or 8 bits per pixel, a quarter or half
of the RAM of 16 bits per pixel, and the drawing does not have to follow the
tiles. The engine described here expands 1, 2, 4 and 8 bits
per pixel while the image is sent, without the CPU.

## 2. Prior art

- ZX Spectrum (1982): 1-bit bitmap, one attribute byte per 8×8 cell, with
  3-bit ink and paper colors, bright and flash. The colors are in the
  attribute itself, not in a table.
- Commodore 64, high-resolution bitmap mode: 1-bit bitmap, 4-bit
  foreground and 4-bit background color per 8×8 cell, from a fixed
  palette.
- IBM VGA text mode: per character a 4-bit foreground and a 4-bit
  background index into 16 palette registers. Menus in text mode show the
  selected item by rewriting the attribute bytes of its characters, not
  the characters.
- Game consoles (NES, Sega Master System, SNES, Game Boy Color): per tile
  an index selects one of a few small palettes. On the Game Boy Color, 3
  bits select one of 8 palettes of 4 colors, for 2-bit tiles.
- TMS9918 video display processor (1979), Graphics I mode: a screen of
  blocks of 8×8 pixels, each with an 8-bit pattern number. The upper five bits of
  the number select one of 32 pairs of colors, in a color table in its video memory, so that eight
  patterns share a pair. US 5,552,804
  (Texas Instruments, priority 1984) describes a display processor with this
  mode and a register for the address of the color information.
- US 4,878,181 (Signetics, priority 1986): a video display controller that
  expands a 1-bit image to 2, 4 or 8 bits per pixel, with one foreground and one background
  color in registers, into its display memory.
- The LCD controller of the Texas Instruments TMS320C674x and OMAP-L1x
  (user's guide SPRUFM0B, August 2010): 1, 2, 4 and 8 bits per pixel, the
  pixel an index into a palette of 16 or 256 entries of 2 bytes. The palette
  is in memory in front of the pixels; a DMA engine loads it into a
  palette RAM in the controller, then the pixels. The output is a refreshed
  parallel LCD panel.
- STM32 DMA2D (Chrom-ART) and LTDC: pixel formats with a color index, L8, AL44
  and AL88 in both, L4 in DMA2D only, with a CLUT
  lookup per pixel. DMA2D also has A4 and A8 formats: a coverage value per
  pixel and one constant color, blended with a background image. DMA2D has
  two CLUT memories of its own, of 256 colors each, loaded from memory by DMA2D or written by the
  CPU before the transfer. Its output goes to memory, or
  through the memory controller (FMC) to a display with a parallel 8080
  interface (application note AN4943, 2017).
- Raspberry Pi Pico: the programmable I/O forms the address of a color from
  the bits of a pixel; one DMA channel writes this address to a second one,
  which reads the color from a table in memory and passes it back to the
  programmable I/O, for video output. L. Åkesson, "Kaleidoscopico", 25
  April 2025, mentions this technique as already in use by others. The demo
  described there, with VGA output, does not use it: a state machine jumps to
  the instruction that emits the color of the pixel. Neither has a serial
  display interface or a tile map.
- Raspberry Pi forum, "LCD Timing Question", 10 October 2025: for an ST7789
  display on SPI, a frame buffer of 8-bit palette indices, each expanded
  while the frame buffer is sent, at the cost of a longer update.

A VGA monitor or a parallel RGB panel has no frame memory: the image is read,
and its colors looked up, again for every refresh, at a fixed pixel rate. A
display with a serial interface and its own frame memory needs only the
rectangles that changed, once, and the transfer can wait when the bus is busy.

This publication differs in the combination: a bitmap of 1, 2, 4 or 8 bits
per pixel, expanded during a DMA transfer from MCU memory into a serial display
interface, with the color lookup table in MCU memory, read a word at a time
when a pixel needs it, and with no color frame memory and no palette memory in the
engine. At 1 and 2 bits per pixel a per-tile index selects an entry of a
foreground/background pair, or of four colors. DMA2D and LTDC look up a
CLUT entry per pixel, with 4 or 8 bits of index for every pixel, or blend
one constant color with a background image, and write the result to
memory or to a parallel display, or refresh a parallel RGB panel from a frame buffer; DMA2D
takes the colors from a CLUT memory of its own. The LCD controller of
the TMS320C674x also shows a frame buffer on a parallel panel, from a palette
RAM of its own. The TMS9918 and the game consoles
have colors or palettes per tile, but in a video controller with its own memory, not
during a DMA transfer from MCU memory.

## 3. Data model

Three areas in MCU memory, little-endian:

\needspace{12\baselineskip}

| area | contents | alignment |
|----|-------------------------|-------------------------|
| FB | bitmap of 1, 2, 4 or 8 bits per pixel; row layout, at 1 bit per pixel also the tile layout | 1 bit: none (row), 8 bytes (tile); 2 bits: 2 bytes; 4 and 8 bits: 4 bytes |
| MAP | at 1 and 2 bits per pixel: 4-bit CLUT index per tile, tile *t* is nibble *t*; at 4 and 8 bits per pixel there is no map | none |
| CLUT | halfwords of 16 bits, each a color | its size rounded up to a power of two, at least 64 bytes |

TILE_COLS is the number of tiles of 8×8 pixels per tile row, the display
width divided by 8 and rounded up. In the row layout a pixel row is 1, 2, 4
or 8 times TILE_COLS bytes, at 1, 2, 4 or 8 bits per pixel, and the
leftmost pixel of a byte is in its highest bits:

- 1 bit per pixel: a byte is 8 pixels, the leftmost in bit 7. This is
  the layout of u8g2's horizontal buffers
  (`u8g2_ll_hvline_horizontal_right_lsb`), LVGL (format I1) and Adafruit GFX
  (GFXcanvas1).
- 2 bits per pixel: a byte is 4 pixels, the leftmost in bits 7:6; the 2
  bits are the code of the pixel, 0 to 3.
- 4 bits per pixel: a byte is 2 pixels, the leftmost in bits 7:4.
- 8 bits per pixel: a byte is a pixel.

The tile layout, at 1 bit per pixel only, is the vertical layout of u8g2:
tile *t* is 8 bytes at FB + 8·*t*; byte *c* is pixel column *c* of the
tile, bit *r* is pixel row *r*, the top pixel in bit 0.

In MAP, an even tile is the low nibble of its byte. CLUT colors are
RGB565, or RGB444 in bits 11:0 with bits 15:12 ignored. The CLUT is an array of colors; the color
of the 8-bit color index *ci* is halfword *ci*, at byte address CLUT +
2·*ci*. A 32-bit word of the CLUT holds an even *ci* in bits 15:0 and the
next, odd, *ci* in bits 31:16. The color index is made from the pixel, and
at 1 and 2 bits per pixel from the map entry *idx* of its tile:

\needspace{8\baselineskip}

| bits per pixel | *ci* | an entry | CLUT size | CLUT alignment |
|-----|--------|--------------------|---------------|----------------|
| 1 | {*idx*, pixel} | a word: background in bits 15:0, foreground in bits 31:16 | 16 entries, 64 bytes | 64 bytes |
| 2 | {*idx*, code} | 2 words: the colors of codes 0, 1, 2 and 3 | 16 entries, 128 bytes | 128 bytes |
| 4 | the pixel | a halfword | 16 colors, 32 bytes | 64 bytes |
| 8 | the pixel | a halfword | up to 256 colors, 512 bytes | 512 bytes for 256 colors |

At 8 bits per pixel a CLUT of fewer colors is smaller: 64 colors are 128
bytes, 128-byte aligned. Every pixel must then be below the number of colors:
the engine does not check it. An odd number of colors must be padded to a whole
32-bit word.

The color of pixel (*x*, *y*), as in figure 1 for 1 bit per pixel in the
row layout, with FB, MAP and CLUT as arrays of bytes, nibbles and
halfwords:

```
t     = (y / 8) * TILE_COLS + x / 8
idx   = MAP[t]                                             1 and 2 bpp

1 bpp:  bit  = (FB[y * TILE_COLS + x / 8] >> (7 - x % 8)) & 1     row layout
        bit  = (FB[8 * t + x % 8] >> (y % 8)) & 1                 tile layout
        ci   = 2 * idx + bit
2 bpp:  code = (FB[y * 2 * TILE_COLS + x / 4] >> (6 - 2 * (x % 4))) & 3
        ci   = 4 * idx + code
4 bpp:  ci   = (FB[y * 4 * TILE_COLS + x / 2] >> (4 - 4 * (x % 2))) & 15
8 bpp:  ci   = FB[y * 8 * TILE_COLS + x]

color = CLUT[ci]
```

![Data model at 1 bit per pixel: the color of pixel (*x*, *y*), with TILE_COLS = 4 and pixel (11, 10). Rewriting CLUT entry 3 recolors the tile without changing the bitmap.](fig/data-model.svg){width=100%}

Memory for the bitmap of a whole screen, the map and the CLUT, in bytes:

\needspace{7\baselineskip}

| display | 16-bit frame buffer | 1 bpp | 2 bpp | 4 bpp | 8 bpp, 256 colors |
|---|---|---|---|---|---|
| 128×160 | 40,960 | 2,784 | 5,408 | 10,272 | 20,992 |
| 240×240 | 115,200 | 7,714 | 14,978 | 28,832 | 58,112 |
| 240×280 | 134,400 | 8,989 | 17,453 | 33,632 | 67,712 |

At 1 bit per pixel, 240×240 is 7,200 bytes of bitmap, 450 of map and 64 of
CLUT; at 2 bits per pixel 14,400, 450 and 128; at 4 bits per pixel 28,800
of bitmap and 32 of CLUT; at 8 bits per pixel 57,600 and 512.

With 8 KiB of RAM, the 1-bit bitmap of a 240×240 display leaves too little
for the application; with a page buffer of a few tile rows it fits
(section 4.6).

What each depth solves:

- 1 bit per pixel: color without a color frame buffer, for text and simple
  graphics. The color of a tile is a map entry; the bitmap is that of a
  monochrome library. The least RAM.
- 2 bits per pixel: text with smooth edges, which cannot be produced with
  1 bit. An entry has four colors, the two colors of the text and two blends
  between them. The bitmap is twice the size of that at 1 bit per pixel.
- 4 and 8 bits per pixel: colors that do not follow tile edges. A color for
  every pixel, from 16 or 256; a quarter or half of the RAM of 16 bits per
  pixel, and no map to maintain.

Changing a CLUT entry recolors all tiles, or at 4 and 8 bits per pixel all
pixels, with that index at the next transfer, without drawing. Changing a
map nibble recolors one tile.

\needspace{26\baselineskip}

## 4. DMA engine

### 4.1 Registers and request

\needspace{12\baselineskip}

| offset | register | contents |
|-----|----------|------------------------------------------------|
| 0x00 | CTRL | bit 0 START (write 1); bits 2:1 FORMAT: 0 RGB565, 1 RGB444, 2 RGB666, 3 reserved; bit 3 IRQ_EN; bit 4 VERT, the tile layout; bit 5 NO_MAP; bits 7:6 DEPTH: 0, 1, 2, 3 for 1, 2, 4, 8 bits per pixel |
| 0x04 | STATUS | bit 0 BUSY; bit 1 DONE and bit 2 ERR, cleared by writing 1 |
| 0x08 | FB_START | bitmap address of the first tile |
| 0x0C | MAP_START | map byte with the entry of the first tile |
| 0x10 | CLUT | CLUT address; bits 5:0 ignored, read as 0 |
| 0x14 | LINE_STRIDE | bits 15:0, bitmap bytes from a line to the next |
| 0x18 | MAP_NIBBLE | bit 0, the nibble of MAP_START: 0 low, 1 high |
| 0x1C | SIZE | W (bits 11:0) and H (bits 27:16), in pixels |

A request is a rectangle of W×H pixels, with its top left corner on the
corner of tile (*tx*, *ty*), *t* = *ty*·TILE_COLS + *tx*. The CPU sets
the display window to the rectangle (on an ST7789: CASET, RASET, RAMWR)
and writes:

- FB_START, the bitmap address of tile *t*: in the row layout the byte of
  the top left pixel, FB + *D*·(8·*ty*·TILE_COLS + *tx*) at *D* bits per
  pixel, *D* = 1, 2, 4 or 8; in the tile layout the
  first byte of the tile, FB + 8·*t*, which is the tile pointer a
  graphics library in that layout already has. The engine ignores bits 2:0
  in the tile layout, bit 0 at 2 bits per pixel and bits 1:0 at 4 and 8
  bits per pixel.
- LINE_STRIDE, the bitmap bytes from a line to the next: *D*·TILE_COLS in the
  row layout, where a line is a pixel row, a multiple of 4 at 4 and 8 bits
  per pixel; 8·TILE_COLS in the tile layout, where a line is a tile row.
- MAP_START = MAP + $\lfloor t/2 \rfloor$ and MAP_NIBBLE = *t* & 1: the map entry of
  tile *t*, at nibble resolution. The map has as many tiles per tile
  row as the bitmap, so its stride follows from LINE_STRIDE: a tile row is
  LINE_STRIDE map entries at 1 bit per pixel in the row layout, LINE_STRIDE / 2
  at 2 bits per pixel, and LINE_STRIDE / 8 in the tile layout. At 4 and 8 bits per
  pixel MAP_START and MAP_NIBBLE are not used.
- CLUT, the address of the CLUT.
- SIZE, and CTRL with START, FORMAT, IRQ_EN, DEPTH, VERT for the tile
  layout, and NO_MAP.

The engine sends the rectangle, pixel row by pixel row, and sets DONE
when the last byte has left the engine. W and H need not be a multiple
of 8; for RGB444, W must be even. The whole screen is FB_START = FB,
MAP_START = MAP, MAP_NIBBLE = 0, and W and H the size of the display. A
request with W or H 0 sends no bytes and sets DONE. START clears DONE and
ERR of the request before. While BUSY is set, a
write to a register other than STATUS has no effect. All registers can be
read; START reads as 0; reset clears them.

The tile layout is for 1 bit per pixel: a write of CTRL with VERT set
writes 0 to DEPTH.

With NO_MAP set, the engine reads no map: at 1 and 2 bits per pixel every
tile uses CLUT entry 0. MAP_START and MAP_NIBBLE do not affect the output, but
still change during the transfer. A plain 1-bit bitmap is then
sent with one color pair, and the CLUT is a single word: with white as all
ones and black as all zeros, 0xFFFF0000 is white on black and 0x0000FFFF
black on white, in RGB565, RGB444 and RGB666 alike. At 2 bits per pixel the
CLUT is then the two words of entry 0. At 4 and 8 bits per pixel no map is
read, whether NO_MAP is set or not.

The engine reads the CLUT one 32-bit word at a time. The word of color
index *ci* is at the address

```
{ CLUT[31:9], CLUT[8:6] | ci[7:5], ci[4:1], 00 }
```

and *ci* bit 0 selects its halfword, bits 31:16 when 1. The word number
*ci*[7:1] is ORed with the CLUT address: three OR gates and wiring, no
adder, the same at every depth. The OR gives the sum because the CLUT is
aligned to its size rounded up to a power of two. This is why a CLUT of 16
colors needs only 64-byte alignment, and one of 256 colors 512-byte
alignment. Examples:

\needspace{8\baselineskip}

| bits per pixel | CLUT | pixel | *ci* | word address | halfword |
|---|---|---|---|---|---|
| 1 | 0x20000040 | 1, *idx* 3 | 7 | 0x2000004C | 31:16 |
| 2 | 0x20000080 | code 2, *idx* 11 | 46 | 0x200000DC | 15:0 |
| 4 | 0x20000040 | 13 | 13 | 0x20000058 | 31:16 |
| 8 | 0x20000200 | 0xA5 | 165 | 0x20000348 | 31:16 |

As the address and count registers of a DMA channel, FB_START,
MAP_START, MAP_NIBBLE and H change during the transfer (MAP_START and
MAP_NIBBLE not at 4 and 8 bits per pixel); at the end H is 0, except
after a request with W 0, which leaves H as it was. The CPU writes
them again for the next request.

FB_START and MAP_START advance by adders of 24 bits (25 bits for the map,
which counts nibbles); address bits 31:24 pass through unchanged. So a bitmap
or a map does not cross a 16 MiB boundary. A sum that is used, a read
address or the next FB_START or MAP_START, with a carry out of bit 23 sets
ERR instead of DONE at the end of the request; the reads go on at the wrapped address, and
all W×H pixels are sent. The
carry of MAP_START counts only when the map is read. The 24-bit adders are an optimization: they give up address range for more timing
slack. With 32-bit adders in their place the engine works the same, without the 16 MiB
rule.

### 4.2 Sequence

```
repeat H times:                           pixel rows; r = pixel row in the tile
  for c = 0 to W / 8 rounded up − 1:      tiles of the pixel row
    idx  = NO_MAP ? 0 : map nibble 2·MAP_START + MAP_NIBBLE + c    1 and 2 bpp
    bits = D bytes at FB_START + D·c                 row layout, D bpp
         = bit r of the 8 bytes at FB_START + 8c     tile layout
    for each pixel, leftmost first:       8 pixels, fewer in the last tile
      ci = { idx, pixel }  1 bpp; { idx, code }  2 bpp; the pixel  4, 8 bpp
      send(halfword ci of the CLUT)       2 or 3 bytes; RGB444: 3 per 2 pixels
  row layout: FB_START = FB_START + LINE_STRIDE
  after every 8th pixel row:
    tile layout: FB_START = FB_START + LINE_STRIDE
    1 and 2 bpp only, at 4 and 8 bpp not stepped:
    MAP_START, MAP_NIBBLE = + LINE_STRIDE nibbles      row layout, 1 bpp
                            + LINE_STRIDE / 2 nibbles  2 bpp
                            + LINE_STRIDE / 8 nibbles  tile layout
```

After the last tile of the last pixel row the engine stops; FB_START and
MAP_START are not stepped then.

The address of tile *c* of a pixel row is FB_START + *D*·*c*, or FB_START + 8*c*
in the tile layout, and its map entry is *c* nibbles after MAP_START and
MAP_NIBBLE: one adder for FB_START and one for MAP_START. Each tile ends with a cycle in which *c*
counts; in that cycle each adder
adds the stride instead, and at the end of a line FB_START, and at the end of a tile row MAP_START, takes the sum: the
end of a line costs no extra cycle. W is split into W bits 11:3 full tiles
and a last tile of W bits 2:0 pixels; the last tile of a pixel row is found
by comparing *c* with W bits 11:3 when there is a partial tile, and *c* + 1
otherwise; *c* + 1 is the increment of the tile counter, so no adder is
needed.

Every read is an aligned 32-bit word. Per tile and pixel row the engine
uses:

- at 1 and 2 bits per pixel, the map word holding the entry: with *m* =
  2·MAP_START + MAP_NIBBLE + *c*, the nibble address of the entry, the word at
  byte address 4·(`m >> 3`), and nibble *m* & 7 of it. A 3-bit counter,
  loaded at the first tile of a pixel row, gives the nibble, and the
  decision to read the next word;
- the CLUT word or words: at 1 bit per pixel the word of the entry; at 2 bits
  per pixel the 2 words of the entry; at 4 and 8 bits per pixel, for each
  pixel, the word of its color;
- the bitmap word: at 1 bit per pixel it holds 4 tiles of the pixel row,
  at 2 bits per pixel 2 tiles, at 4 bits per pixel 1 tile, and at 8 bits per
  pixel half a tile, so that a tile of more than 4 pixels takes 2 words. A 2-bit
  counter gives the byte of the tile in the word.

In the tile layout, the pixels of a tile and pixel row are bit *r* of each
of the 8 bytes of the tile: the engine reads the 2 bitmap words of the
tile and keeps bit *r* of each byte. The map word and CLUT word are as in
the row layout.

The fetch stage keeps the last map word, the rest of the bitmap word, and the last CLUT word
or words, with a tag: at 1 and 2 bits per pixel the CLUT index of the entry,
at 4 and 8 bits per pixel *ci*[7:1], the word number of the last pixel. A valid
bit goes with the tag; START clears it, so that a request always reads the CLUT
anew, also when the CPU has rewritten an entry whose index has not changed. The fetch stage
reads a map word at the first
tile of each pixel row and when *m* & 7 is 0, a bitmap word at the first
tile of each pixel row and at a word boundary (in the tile layout its 2 words for every tile), and a CLUT word at the start of a request and when the
tag changes. So a
map word serves 8 tiles, and a
CLUT word all following tiles with the same index, or at 4 and 8 bits per
pixel all following pixels of the same two colors. In the tile layout the
2 bitmap words of a tile are read again in each of its 8 pixel rows. A
change in memory during a transfer takes effect at the next read
of that word.

\needspace{8\baselineskip}

| layout | reads per tile and pixel row |
|---|---|
| 1 bit per pixel, row layout | 0 to 3: map, CLUT, bitmap |
| 1 bit per pixel, tile layout | 2 to 4: map, CLUT, 2 bitmap |
| 2 bits per pixel | 0 to 4: map, 2 CLUT, bitmap |
| 4 bits per pixel | 1 to 9: bitmap, 0 to 8 CLUT |
| 8 bits per pixel | 2 to 10: 2 bitmap, 0 to 8 CLUT |

The table is for a full tile. A last tile of fewer pixels has at most one CLUT
word per pixel at 4 and 8 bits per pixel, and at 8 bits per pixel one bitmap word when it has 4 pixels or
fewer.

The engine has two stages that work in parallel (figure 2), with a register for one
color between them:

- The fetch stage computes the addresses and does the reads. It loads the
  bitmap word in a 32-bit shift register, byte 0 at the top, so that the
  leftmost pixel is in the highest bits at every depth. At the start of a pixel
  row the bytes before the first tile are shifted out, a byte a cycle. The pixel at
  the top gives *ci* bit 0 and, at 2, 4 and 8 bits per pixel, the
  CLUT word; the fetch stage puts the halfword in the color register and
  shifts by 1, 2, 4 or 8 bits, one pixel a cycle as long as the color
  register is free. A 3-bit pixel counter, compared with W bits 2:0 in a partial
  last tile, ends the tile. In the tile layout the 8 bits of the tile are
  loaded in the top byte of the same shift register, the leftmost pixel
  first.
- The serializer sends the bytes of the color in the color register, and
  frees the register with the last byte it needs from it. It knows the
  FORMAT, not the bits per pixel.

So one shift register, one color register and one serializer serve the
four depths and both layouts, and the reads for the next tile overlap the output of
the last pixels of the previous one: the color in the color register, the
2 bytes in the skid buffer and the bytes in the peripheral.

![The engine: the fetch stage hands the color of one pixel at a time to the serializer; it reads for the next tile while the last bytes are sent.](fig/engine.svg){width=100%}

The states of the fetch stage: idle; the start of a tile; the read of the
map word; the choice of the CLUT entry; the read of the CLUT word; at 2 bits per
pixel the read of the second CLUT word; the read of the bitmap word, or in
the tile layout its 2 words; shifting out the bytes before the first tile;
handing over the pixels; the end of the tile; and waiting until the
last byte has left. At 4 and 8 bits per pixel the engine goes from the
handing over to the read of a CLUT word and back when the word of the next
pixel is not the one kept, and at 8 bits per pixel to the read of the
second bitmap word after pixel 3.

The registers of the fetch stage, beside its state, the read request with its address, and the
flags for a read error and an address overflow: the tile *c* in the pixel row, 9 bits;
the pixel row in the tile, 3 bits; the pixel in the tile, 3 bits; the map
nibble, 3 bits; the bitmap byte, 2 bits; the bytes to shift out, 2 bits;
the map word, the shift register and 2 CLUT words, 32 bits each; the
tag, 7 bits, and its valid bit; in the tile layout the 4 bits of the first
word and 1 bit for which word is read. FB_START, MAP_START, MAP_NIBBLE and H count in
place. Between the stages: the color, 16 bits, and a valid bit. In the
serializer: the byte of the color, 2 bits, and for RGB444 a nibble.

### 4.3 Output

The output is a byte stream with a valid/ready handshake, for a byte-wide
peripheral: SPI, QSPI or a parallel 8080 interface (section 4.6). A byte is valid, and does not change, until the peripheral takes it.

\needspace{7\baselineskip}

| format | bytes | contents |
|------|----------|------------------------------|
| RGB565 | 2 per pixel | most significant byte first |
| RGB444 | 3 per 2 pixels | R0G0, B0R1, G1B1 |
| RGB666 | 3 per pixel | R, G, B, 8 bits each; the 6-bit value in bits 7:2 |

For RGB444 the serializer sends the first byte of the first color of a
pair, keeps its low nibble, B0, in a 4-bit register and frees the color
register; the second byte is this nibble and the high nibble of the second
color, the third byte the rest of the second color. So a pair needs no second color
register.

For RGB666, the 5-bit red and blue and the 6-bit green of the RGB565 CLUT
are widened to 8 bits by replicating the most significant bits, {R[4:0], R[4:2]},
{G[5:0], G[5:4]} and {B[4:0], B[4:2]} (black and
white stay exact). A display
with 18-bit color uses bits 7:2, a display with 24-bit color (RGB888) all 8
bits. The CLUT format does not change.

A 2-byte skid buffer sits between the serializer and the peripheral: an
output register and a second register that takes the byte in progress when the
peripheral is not ready, so that ready does not go through logic to the
serializer.
All outputs of the engine come from flip-flops. DONE or ERR is
set only when the color register and the skid buffer are
empty: the last byte has left the engine. The interrupt is (DONE or ERR)
and IRQ_EN, from a flip-flop of its own, one clock cycle later. The peripheral still holds
bytes in its data and shift registers; the CPU ends the transfer (chip
select, next window) when DONE or ERR is set and the peripheral is idle. With the
engine in the transmit path of the peripheral (section 4.6), DONE can
include the peripheral, so that DONE alone ends the transfer.

When a memory read fails, with a bus error response, the
engine takes the word as 0 and makes no more reads in this request; every
word it would have read later is 0, and words already kept stay in use. The request runs to its end: all W×H pixels are sent, and
then ERR is set instead of DONE. The display has received the number of bytes
its window expects, a bad address causes one failed read and not one for
every word, and the engine needs no path to stop halfway.

### 4.4 Size

A Verilog model (section 7), synthesized with Yosys to generic
2-input gates (`make size`). In gate equivalents: NAND2 = 1; NOT 0.67; AND, OR 1.33; XOR, multiplexer
2.33; flip-flop 4.5, plus 1 with asynchronous reset, plus 1.5 with
enable. Every engine has the four depths. The model has two parameters (variant 26): with CACHE = 0
the engine has no kept words, with VERT = 0 no tile layout:

\needspace{7\baselineskip}

| engine | flip-flops | gates | gate equivalents |
|----------------------------------|------|------|------|
| CACHE = 1, VERT = 1 | 425 | 2,204 | 6,350 |
| CACHE = 1, VERT = 0: row layout only | 419 | 2,095 | 6,116 |
| CACHE = 0, VERT = 1: no kept words, for debugging | 390 | 2,148 | 5,984 |

Of the 425 flip-flops, 170 are the configuration registers and the register
read data (FB_START, MAP_START, MAP_NIBBLE, CLUT, LINE_STRIDE, SIZE, CTRL); built into an
existing DMA channel, part of these are already there. 136 are the map word,
the bitmap shift register, the 2 CLUT words and their tag, and 17 the color register. The engine has no
RAM: no frame buffer, no line buffer, no CLUT storage.

In standard cells (`make sky130`): the open 130 nm library SKY130 HD
(`sky130_fd_sc_hd`), typical corner, 1.8 V, 25 °C, with Yosys. Synthesis only, without timing
constraint, placement or clock tree; gate equivalents are the area divided by the area
of the smallest NAND2, 3.7536 µm²:

\needspace{8\baselineskip}

| engine | flip-flops | area, µm² | gate equivalents | with scan |
|----------------------------------|------|------|------|------|
| CACHE = 1, VERT = 1 | 425 | 22,296 | 5,940 | 6,649 |
| CACHE = 1, VERT = 0 | 419 | 21,424 | 5,708 | 6,406 |
| CACHE = 0, VERT = 1 | 390 | 20,913 | 5,571 | 6,222 |
| CACHE = 1, VERT = 1, with an APB3 register adapter and an AHB-Lite read master | 461 | 23,616 | 6,292 | 7,060 |
| CACHE = 1, VERT = 1, with an AHB-Lite register slave and an AHB-Lite read master | 470 | 23,955 | 6,382 | 7,166 |

With scan, each flip-flop is counted at the area of its scan flip-flop; the
wiring of the scan chain and the test control are not included. The bus matrix or arbiter of the MCU is
not included.

The model has no bus of its own. Its register port has one-cycle read and
write strobes, without wait states; its memory port reads one word at a
time: the request and the address stay until the acknowledge, which comes with the word and the error. A small adapter outside
the model connects each to the bus of the MCU: for APB3 the register
adapter is wiring only; for AHB-Lite there is a slave adapter for the
registers and a master adapter for the reads (section 7).

### 4.5 Throughput

Measured on the Verilog model, with a memory read of 2 cycles plus *ws*
wait states, and an SPI with one data register and a shift register of
*P* cycles per byte; *P* = 8 is the SPI clock at the system clock, the
fastest case, and *P* = 16 the SPI clock at half the system clock. Each case in RGB565, RGB444 and RGB666: whole 240×240
screens at 1 bit per pixel in the row layout and in the tile layout, at 2 bits per pixel, and at 4
bits per pixel; 240×120 pixels at 8 bits per pixel; and a rectangle one tile wide and 240 pixels high on a 320×240
display (TILE_COLS = 40), 1 bit per pixel, row layout. The bitmaps and the tile maps are random. At 4 and
8 bits per pixel this is close to the worst case: 7 of 8 pixels at 4 bits per pixel, and 127 of 128 at 8, need another CLUT word than the pixel before them. The reads
with one CLUT index for all tiles are measured at *P* = 8 and *ws* = 0. The figures of the two tables below are over the three
formats together: the cycles of the three added.

The engine uses little of the memory bus. Memory reads per tile (64
pixels), the same for all *P* and *ws*, and at *P* = 8 and *ws* = 0 the system clock
cycles per memory read and the share of the cycles in which the engine occupies the bus:

\needspace{10\baselineskip}

| case | reads per tile | cycles per read | bus |
|--------------------------------------------|------|------|------|
| 1 bit per pixel, row layout, random tile map | 10.9 | 101 | 2.0\ % |
| 1 bit per pixel, row layout, one CLUT index for all tiles | 3.5 | 320 | 0.6\ % |
| 1 bit per pixel, row layout, one tile wide | 16.9 | 66 | 3.1\ % |
| 1 bit per pixel, tile layout, random tile map | 24.7 | 45 | 4.4\ % |
| 2 bits per pixel, random tile map | 20.2 | 55 | 3.6\ % |
| 4 bits per pixel, random pixels | 64.1 | 17 | 11.5\ % |
| 8 bits per pixel, random pixels | 79.5 | 14 | 14.3\ % |

The CPU and other bus masters have the
rest. With a slower SPI (*P* = 16, 32)
these shares halve and halve again. The screens of a menu have runs of one color: over 2,101,760 pixels of
menu screens (section 7.4), counted with a model of the reads, 10.7 reads per 64 pixels at 4 bits per pixel, of
which 2.7 of the CLUT, and 18.8 at 8 bits per pixel, of which 2.8 of the CLUT.

An underrun is a cycle in which the SPI shift register is idle during a
request. For *ws* = 0, 1, 2 and 4 there are none, in any case, at *P* = 8, 16 and 32. For *ws* = 8 there are
none at *P* = 16 and 32: with the SPI at half the system clock or slower, the SPI never waits for the engine
up to 8 wait states, at every depth and in every format. With more wait states the transfer takes longer, by:

\needspace{10\baselineskip}

| case | *P* = 8, *ws* = 8 | 16 | 24 | 32 | *P* = 16, *ws* = 8 | 16 | 24 | 32 |
|--------------------------------|-------|------|------|------|-------|------|------|------|
| 1 bit per pixel, row layout | 0 | 0.3\ % | 3.2\ % | 7.7\ % | 0 | 0 | 0 | 0.1\ % |
| 1 bit per pixel, one tile wide | 0 | 1.2\ % | 11.6\ % | 23.8\ % | 0 | 0 | 0 | 0.5\ % |
| 1 bit per pixel, tile layout | 0.07\ % | 9.6\ % | 27.2\ % | 45.0\ % | 0 | 0 | 0.6\ % | 4.9\ % |
| 2 bits per pixel | 0.07\ % | 5.7\ % | 17.9\ % | 32.3\ % | 0 | 0 | 0.6\ % | 3.3\ % |
| 4 bits per pixel, random pixels | 0.7\ % | 24.1\ % | 63.9\ % | 109.8\ % | 0 | <0.01\ % | 4.1\ % | 16.1\ % |
| 8 bits per pixel, random pixels | 5.1\ % | 42.0\ % | 99.3\ % | 156.6\ % | 0 | 0.6\ % | 12.6\ % | 31.7\ % |

At *P* = 32 there are none up to 24 wait states. Internal SRAM of an MCU has 0 to a few
wait states; 16 to 32 wait states are external memory, such as PSRAM over
QSPI. The engine reads only the tiles inside the rectangle, and the step to
the next pixel row costs no extra cycle (section 4.2); a pixel row starts with a new read of the map word and of the
bitmap word, and at 1 and 2 bits per pixel up to 3 cycles to shift out the bytes before the first tile.

The engine degrades gracefully. An underrun does not corrupt the image:
the SPI waits for the next byte, the transfer takes longer, and the
bytes are the same. With more wait states, or a busier bus, the engine
keeps working, only slower.

### 4.6 Integration

The engine can be built as a mode of an existing DMA channel, which
already has the bus master, the address registers, the peripheral request
and the interrupt; the mode adds the MAP_START, MAP_NIBBLE, CLUT and LINE_STRIDE registers and
the expansion. It can also be a separate engine between memory and the
peripheral, or part of the transmit path of the SPI peripheral itself.
The destination can be SPI (MIPI DBI type C), QSPI or a parallel 8080
display interface (MIPI DBI type B).

In an MCU, the engine reads the bitmap, the map and the CLUT from the
same RAM as the CPU, through a bus master of its own or the master port
of a DMA channel. Its reads are single words, few and far apart (section
4.5), so the CPU keeps running from that RAM. When the bus is busy, the
reads wait and the transfer takes longer; the image stays correct. A
failed read sets ERR (section 4.3).

With page buffers, where the bitmap holds only a few tile rows, FB_START
points into the page buffer, and at 1 and 2 bits per pixel MAP_START still addresses the tile map
of the whole screen. In the tile layout, FB_START is the tile pointer the
graphics library passes to its display driver. With a page buffer of one tile row, the display data of
a 240×280 display is 829 bytes: 240 bytes of bitmap, 525 bytes of tile map
and 64 bytes of CLUT. The drawing code then runs once per tile row; the
transfers stay the same.

With two page buffers used in turn, the CPU draws the next tile row in
one buffer while the engine sends the other, so drawing and sending
overlap. With page buffers of one tile row, the display data of a 240×280
display is then 1,069 bytes: 2 × 240 bytes of bitmap, 525 bytes of tile
map and 64 bytes of CLUT. The CPU writes the next window and request
after the previous transfer has ended (section 4.3). A CLUT change for
the next tile row goes into a second CLUT, and the next request points
CLUT at it, so the request in flight keeps its colors. A change in the
tile map reaches a request in flight only for the tiles inside that
request.

At 4 and 8 bits per pixel, without a map, the page buffer is a strip of 8
pixel rows: at a width of 240 pixels 960 bytes at 4 bits per pixel and
1,920 bytes at 8 bits per pixel. With two strips used in turn, the display data of a
240-pixel wide display is 1,920 bytes of strips and 32 bytes of CLUT at 4 bits
per pixel, 3,840 bytes and up to 512 bytes at 8 bits per pixel, whatever its
height.

## 5. Display controller

The same expansion can sit in the scan-out path of a display controller.
The controller memory holds the 1-bit bitmap, the tile map and the CLUT;
the colors are produced while the panel is refreshed, and a CLUT write
takes effect at the next frame. In a full-color controller this is an
extra mode: the bitmap and map use a fraction of the color memory, the
rest can hold more bitmap pages or be powered down, and the MCU sends 1
bit per pixel instead of 16. A controller with only this mode needs about 1/17 of the display memory (240×320: 10.3 kB instead of 172.8 kB
at 18 bits per pixel).

## 6. Parameters and variants

The engine of versions 1.0 to 1.2 of this document (DOIs
10.5281/zenodo.23835661, 10.5281/zenodo.24144768 and
10.5281/zenodo.24289077) had a handoff register for a whole tile between
its two stages, and a sentinel bit that marked the end of the tile; it is
described there.

In its general form, a bitmap of 1 or 2 bits per pixel is divided in
tiles, and a map gives each tile an index into a table whose entries hold
two or four colors; each pixel gets a color of its tile's entry, selected by
the pixel's bits. A bitmap of 4 or 8 bits per pixel has no map: the
pixel is the index into a table of 16 or up to 256 colors. This is done while
the image is moved from memory to a display, by
a DMA engine, a peripheral or a display controller, in the pixel format of
the display. No image in that format is stored. Changing a color lookup table
entry recolors every tile or pixel that uses it, without redrawing in software. Sections 3 to 5 describe one form
of the method; the variants below can be combined with each other and
with it. The following are conventions of this
description, not features of the method. Each has the alternative given,
which works with the same logic, only connected differently: the
leftmost pixel in bit 7 or in bit 0 of a byte; an even tile in the low or
in the high nibble of a map byte; the background in the low or in the
high half of a CLUT word; words little-endian or big-endian; and the
register offsets and the bit positions within CTRL and SIZE, which can be
assigned otherwise.

1. Tile size 8×8 pixels; also 16×16 and 32×32.
2. CLUT index of 4 bits (16 entries); also 2 bits (4 entries).
3. CLUT entries of 32 bits holding an RGB565 or RGB444 pair; also entries
   of 64 bits holding an RGB666 or RGB888 pair, 128-byte aligned, at
   address `CLUT | idx << 3`.
4. Output in the interface pixel formats of MIPI DCS: 12 bits (RGB444, 2
   pixels in 3 bytes), 16 bits (RGB565) and 18 bits (RGB666, 3 bytes per
   pixel), with RGB666 derived from RGB565 by bit replication or by
   shifting; with replication the bytes carry 8 bits per color and also
   serve the 24-bit format (RGB888). Also the other formats of MIPI DCS, 3
   bits (RGB111) and 8 bits (RGB332), from the most significant bits of
   the RGB565 color.
5. Output as bytes, or as 16-bit or 24-bit peripheral frames; either byte
   order.
6. Bitmap in row layout, leftmost pixel in bit 7 or in bit 0; also the
   tile layout of u8g2, where tile *t* is 8 bytes at FB + 8*t*, byte *c*
   is pixel column *c* and bit *r* is pixel row *r*. In the tile layout a
   tile and pixel row needs bit *r* of each of the 8 bytes, 2 word reads,
   and the same 2 words again in each of the 8 pixel rows of the tile.
7. A request is a rectangle of the bitmap (section 4.1). The rectangle
   starts on a tile boundary. Alternatively it starts on any pixel column,
   and a register gives the column of the first pixel within the first
   tile.
8. Addresses of the next pixel row: by adding a line stride, the bitmap
   bytes from a line to the next, to the address of the first tile of the
   line (section 4.2, and variant 19); by adding a line offset, the bitmap
   bytes outside the rectangle, written by the CPU, with a tile number for
   the map that steps by the same offset (version 1.0); by
   adding TILE_COLS − $\lceil W/8 \rceil$, computed by the engine from TILE_COLS and W;
   by adding TILE_COLS to the address of the first tile of the row, kept
   in a register of its own; or by stepping through all TILE_COLS tiles of
   the row and reading only those inside W, so that the addresses only
   increment. The line offset in bytes; also in pixels, of which the
   engine uses bits 14:3, for a bitmap whose width is a multiple of 8. The
   registers counted in place, or copies of them, leaving the registers
   the CPU wrote unchanged.
9. W in pixels, with the sentinel (variant 11) put above the last pixel inside W; also
   W in tiles, with the display window rounded up to a multiple of 8 when
   the display memory is larger than the glass. The same for H.
10. Output buffer of 2 bytes; also of 1 word.
11. The pixels of a tile with a sentinel bit, in a shift register of the
    output stage: the output stage of the engine of versions 1.0 to 1.2,
    described there (DOI 10.5281/zenodo.24289077, variant 11). In the
    engine of section 4 a pixel counter takes its place.
12. Keeping the last map word, bitmap word and CLUT word in the fetch
    stage; also keeping a line of map nibbles and CLUT words for
    the tiles of a tile row, to be used again in its 8 pixel rows.
13. The engine as a mode of a DMA channel, as a separate engine, or in the
    transmit path of a serial peripheral.
14. The expansion in the scan-out path of a display controller, as an extra
    mode or as its only mode, with CLUT writes taking effect at a frame
    boundary.
15. Anti-aliased text and graphics through 2-bit coverage. With 2 bits
    per pixel, each pixel is the foreground, the background, or one of two
    blends between foreground and background. The CLUT is extended to four
    colors per index. One CLUT entry then is 64 bits holding four RGB565 or
    RGB444 colors, 128-byte aligned, at address `CLUT | idx << 3`: word 0
    is the 1-bit CLUT word, background in bits 15:0 and foreground in bits
    31:16, and word 1 holds the blend near the background in bits 15:0 and
    the blend near the foreground in bits 31:16. For RGB666 or RGB888, 128
    bits at `CLUT | idx << 4`, 256-byte aligned. The low bit of a pixel is
    the 1-bit image and the high bit marks a blend: 00 the background, 01
    the foreground, 10 the blend near the background, 11 the blend near
    the foreground. As in the 1-bit engine, the address selects the word,
    {CLUT[31:7], idx, high bit, 00}, a concatenation, no adder; the low bit
    selects the halfword in the output stage. The CPU computes the blends, with any
    weights or a gamma correction, and stores them in the CLUT. The fetch
    stage reads two 32-bit words from the CLUT when the index changes, and
    the output stage selects one of the four colors per pixel. In the engine
    of section 4 the fetch stage makes this selection, and hands one color to
    the serializer; both work. At two bits
    per pixel, a byte holds 4 pixels, the leftmost in bits 7:6 or in bits
    1:0. A tile is 2 bytes of a pixel row, and a pixel row is 2·TILE_COLS
    bytes: FB_START = FB + 16·*ty*·TILE_COLS + 2·*tx*, LINE_STRIDE =
    2·TILE_COLS, and a bitmap word holds 2 tiles of a pixel row. The bitmap doubles (14.4 kB for 240×240), still far below a
    frame buffer, and fonts and lines get smooth edges. Also CLUT entries
    of two colors, with the blends computed by the engine, in the fetch
    stage when it reads a CLUT word or per pixel in the output stage, with
    weights that need only shifts and adds; and 4 bits per pixel with 14
    blends.
16. Anti-aliasing in two bit planes, with the CLUT entries of variant 15.
    The first plane is the 1-bit bitmap as before, the pixels with a
    coverage of a half or more; it gives the low bit of a pixel. The second
    plane, of the same size and layout, marks the pixels with a partial
    coverage; it gives the high bit. Without the second plane the engine
    reads only word 0 of a CLUT entry, the 1-bit CLUT word. The second
    plane is at a fixed offset from the first, its address computed with
    an adder or counted by a second pointer in step with FB_START; or at an
    aligned offset, so that its address differs from the first in one
    address bit. A graphics library draws in the first plane as with one
    bit per pixel; drawing in the first plane clears the second in the
    same pixels, and clearing the buffer clears both. Fonts have two
    planes per glyph; the first plane alone is the 1-bit glyph.
17. Double buffering (section 4.6): two bitmaps, or two page buffers of
    one or more tile rows, used in turn; the CPU draws in one while the
    engine sends the other. Also more than two page buffers, in a ring.
    Also two CLUTs used in turn, each request pointing CLUT at the one the
    CPU does not change; and two tile maps in the same way. The CPU starts
    the next request when the previous transfer has ended (section 4.3),
    by polling or from the interrupt;
    the interrupt handler starts the request for the next buffer once the
    CPU has finished drawing it.
18. Column order, for the tile layout of u8g2 (variant 6). The display
    controller fills its memory column by column: in the MIPI DCS
    controllers (ST7789, ILI9341, GC9A01) the row/column exchange bit MV of
    MADCTL is set, and the column and row addresses of the window are
    exchanged. With a window one tile row high, the display expects, for
    each pixel column of the tile row, its 8 pixels from top to bottom:
    one byte of the tile layout, bit 0 first. The engine reads the tile
    row in address order: a word is 4 pixel columns of a tile, 2 words a
    tile, each byte 8 pixels; the map entry and the CLUT entry are read
    once per tile, not once per pixel row. For a 240×280 screen that is
    2,100 bitmap word reads instead of 16,800 in pixel-row order. A
    rectangle of several tile rows is sent as one request per tile row,
    each with its window; or in one request, the engine stepping to the
    next tile row and the window set per tile row by the CPU or by the
    engine. Also with a page buffer of one
    tile row. Also for 2 bits per pixel (variant 15): 2 bytes per pixel
    column of a tile.
19. Registers as a two-dimensional DMA, for the row layout and the tile
    layout alike (variant 6). FB_START is the bitmap address of the first
    tile of the rectangle: the byte of the top left pixel, or in the tile
    layout the first byte of the top left tile, which is the tile pointer
    the graphics library already has, also in a page buffer. MAP_START is
    the address of the map entry of that tile, at nibble resolution: a byte
    address and the nibble in a register of its own. LINE_STRIDE is the
    distance from a line to the next: a pixel row in the row layout, a tile
    row in the tile layout. The distance from a tile to the next follows
    from the layout: 1 byte, or 8 bytes. The map has as many tiles per row
    as the bitmap, so its stride follows from LINE_STRIDE: LINE_STRIDE, or
    LINE_STRIDE / 8, entries. The engine adds the tile's offset in the line
    to FB_START and to MAP_START, and steps both to the next line, an adder
    each that does the one or the other depending on the state; FIRST,
    LINE_OFFSET and the tile number of version 1.0 are not needed. SIZE in pixels, split
    into full tiles (W bits 11:3) and the pixels of a last, partial tile (W
    bits 2:0); the last tile of a pixel row is found by comparing the tile
    number *c*, counted from 0, with W bits 11:3 when there is a partial
    tile, and *c* + 1 otherwise, without an adder. Also SIZE in tiles only, when the
    display memory is larger than the glass (variant 9). Also a separate
    stride for the map.
20. No tile map. A bit in the control register (NO_MAP) makes every tile
    use CLUT entry 0; the engine reads no map, and MAP_START is not used.
    A plain 1-bit bitmap, from a library without color per tile, is sent
    with one color pair, without the map in memory. This saves the 525 bytes of the map for a 240×280
    display; with a page buffer of one tile row, that is most of the display data. The CLUT
    is then a single word; with white as all ones and black as all zeros,
    0xFFFF0000 is white on black and 0x0000FFFF black on white in RGB565,
    RGB444 and RGB666 alike. As a graphics library without a tile map
    uses entry 0 for every tile (u8g2), the driver sets NO_MAP when the
    library has no map. Also a bit that makes the engine use fixed colors
    without reading the CLUT, white on black or black on white.
21. A smaller tile map: a table T of bytes, one per tile row. The map
    entries of tile row r start at address `{MAP_START[31:10], T[r], 00}`:
    the map base with its lower 10 bits replaced by the table byte and two
    zero bits. The map rows are word aligned, in a 1 KiB-aligned window;
    identical tile rows are stored once and share a table byte. The engine
    reads T[r] once, at the start of tile row r, and keeps it for the 8
    pixel rows: one read more per tile row. The row address needs no
    adder; a rectangle still starts at any tile, with the column added to
    the row address as before. The rectangle can also start at any pixel
    column (variant 7): the tile column is added to the row address, and the
    pixels before the first column are skipped. Rotating the table entries scrolls the
    colors by whole tile rows without changing the map.

22. Coverage order of the codes, with the engine of variant 15 unchanged:
    only the contents of the CLUT and the codes the CPU draws differ. The
    code of a pixel is its coverage: 0 the background, 1 and 2 a third and
    two thirds of the way from the background to the foreground, 3 the
    foreground. Word 0 of a CLUT entry holds the background in bits 15:0
    and the blend at a third in bits 31:16; word 1 the blend at two thirds
    in bits 15:0 and the foreground in bits 31:16. The CPU computes the two
    blends and stores them in the CLUT. In the reference implementation
    the blends are mixed in linear light, per color channel: with the
    channels of the foreground *f* and of the background *b* as 8-bit
    values, the blend at *k* thirds is 255·((*k*·(*f*/255)^*g*^ +
    (3 − *k*)·(*b*/255)^*g*^) / 3)^1/*g*^, rounded to the 4, 5 or 6 bits of
    the channel in the CLUT. The exponent *g* is 2.2 when the foreground is
    the lighter of the two colors (luminance 0.2126 R + 0.7152 G + 0.0722
    B on the 8-bit values), and 1, a mix of the 8-bit values, when it is
    the darker. With *g* = 1 light text on a dark background is too thin:
    white on black gives 85 and 170, with *g* = 2.2 155 and 212. The
    colors are constants: the compiler computes the two words of an
    entry, and setting the colors of an entry is two stores of constant
    words. Glyphs are drawn with their codes;
    where a glyph pixel falls on a drawn pixel, it takes the larger of the
    two codes. A box is drawn with code 3. In this order the 1-bit image is
    not the low bit of the code: variant 16 uses the order of variant 15.
    This is the order of the reference implementation (section 7).
23. Menu state shown by the tile map, at 1 or 2 bits per pixel. A menu
    screen of 240×240 pixels, 30 tile rows, is divided in bands of whole
    tile rows, each with a CLUT entry of its own, written in the map: a
    status row, tile rows 0 and 1; a title, tile rows 2 to 5; the content,
    tile rows 6 to 25, five fields of 4 tile rows (32 pixels); and a back
    field, tile rows 26 to 29. The bands separate the parts of the menu
    without rules drawn between them. The state of a field is the CLUT
    entry of the tiles under it, not a drawing: the field with the focus,
    the value being edited and a button each have an entry of their own
    (in the reference implementation white on blue, white on red, and a
    button color). On a focus change the CPU writes the map entries of the
    tiles under the field that had the focus back to the entry of its
    band, and those under the field that has it to the focus entry. The
    bitmap of a field is the same with and without the focus; its text is
    not drawn inverted. The tiles under a field run from its left to its
    right edge, rounded outward to tile edges, and one tile further at each
    end, inside the screen; a field that can have the focus has tiles of
    its own, which no label shares. The four corner tiles of a field with
    the focus, being edited or a button have a corner entry of their own:
    the field color as foreground on the band color as background, with the
    blends between them. In each corner tile a quarter disc of radius 7
    pixels is drawn, with its center on the inner corner pixel of the
    tile, at 2 bits per pixel with its edge anti-aliased by coverage
    (variant 22), so that the field
    has rounded corners and nothing is drawn outside the corner tiles. A
    corner tile holds no text: text drawn in it would have the foreground
    of the corner entry, the field color, and not show against the disc;
    this is why the tiles under a field reach one tile beyond its text at
    each end. The
    corners are the only drawing; the rest of the field is a color of its
    tiles. The CLUT of the reference implementation has 11 entries: the
    content, title, back and status bands, focus, edit, button, the slider
    of variant 29, and the three corner entries.
24. Partial update by tile rows, with the menu of variant 23. Fields start
    on a tile row and are a whole number of tile rows high, 4 in the
    reference implementation. On a focus change the CPU redraws and sends
    only one span of whole tile rows, from the first tile row of the upper
    of the two fields to the last tile row of the lower: 8 tile rows
    instead of 30 for the next field, the rows from one field to the other
    for fields further apart. Other changes redraw and send the whole
    screen; new status icons send only the status rows, tile rows 0 and 1.
    The span is sent as one request per tile row, the CPU waiting for DONE
    after each (the reference implementation); or as one request for the
    whole span, a rectangle of the width of the screen (section 4.1), while
    the CPU works, when the bitmap holds the whole span: a full bitmap, or a
    page buffer at least as high as the span. One span needs one request; a second span would need a
    second request after the first has ended (section 4.3). With a page
    buffer (section 4.6), the buffer holds at least the tile rows of one
    field: at a width of 240 pixels, fields of 32 pixels and 2 bits per
    pixel, 1,920 bytes; a field is then drawn in one pass. The drawing code
    draws all fields in each pass, and a pass keeps only the pixels of its
    tile rows; the map entries of all fields are written in the first pass,
    before it is sent. Alternatively each field has a CLUT entry of its
    own: a focus change is then two CLUT writes, and the tile rows of the
    two fields are sent again, without drawing when the bitmap holds the
    whole screen; the 16 entries then limit the number of fields.
25. 2 bits per pixel as built in version 1.2, with a parameter BPP2, a bit
    BPP2 in CTRL and a second shift register for the high bits of a tile:
    described there (DOI 10.5281/zenodo.24289077, variant 25). In the
    engine of section 4, 2 bits per pixel is DEPTH 1, in every engine: the
    layout and the color of a pixel in section 3, the request in section
    4.1, the reads in section 4.2.
26. Parts of the engine left out at build time, by two parameters of the
    model. VERT = 0 leaves out the tile layout, for graphics libraries that
    draw in pixel rows: the bit VERT in CTRL is ignored and reads 0;
    software writes the bit and reads CTRL back to find out whether the
    engine has it. CACHE = 0 leaves out the kept words of section 4.2: the
    engine reads the map word at 1 and 2 bits per pixel, the CLUT word or words and the bitmap word
    or words for every tile and pixel row, and at 4 and 8 bits per pixel a CLUT word for
    every pixel. The bytes are the same, with more reads: a means to tell
    a fault in the logic of the kept words from one elsewhere. 1, 2, 4
    and 8 bits per pixel are in every engine. Sizes in section 4.4.
27. An icon switched off and on by its CLUT entry, without drawing. The
    icon is drawn once, at startup, in tiles of its own, all with one CLUT
    entry that no other tile uses. To switch it off, the CPU writes the
    entry with the foreground equal to the background; to switch it on,
    with a foreground that differs from the background. The bitmap does
    not change; the next transfer shows the icon or not. Also with two
    different pairs, lit and dim: a gauge of 11 segments, each segment in
    three tile columns of its own with an entry of its own, a segment lit
    or dim by one CLUT write (section 7). Per frame the CPU then writes the
    changed entries and draws only the text and numbers that change.
28. A color per character. A character that covers whole tiles and shares
    no tile with its neighbors has a CLUT entry of its own, through the map
    entries of its tiles. The glyphs are 8, 16, 24 or 32 pixels high and
    wide, a 24×24 glyph 3×3 tiles; the font is monospaced, with an advance
    of a multiple of 8, also for Latin letters and digits (8 or 16 pixels
    wide, or a mixed string padded to a multiple of 8); the characters are
    drawn at x and y multiples of 8, the top of the character cell on a
    tile row (with text positioned on its baseline: ascent plus descent
    equal to the glyph height); and the ink of each glyph is inside its
    cell. At most 16 color pairs are on the screen at a time; a pair holds
    for the whole tile, background included, so that a character with
    another background shows as a colored box.
29. Four unrelated colors in one tile, at 2 bits per pixel. The CPU writes
    the four colors of an entry of variant 15 or 22, and they need not be
    blends of two colors. In the reference implementation the bar of a
    numeric field is a slider without a frame, in tiles with an entry of
    its own: code 0 the screen color, code 1 the track, code 2 not drawn
    (it has the track color), code 3 the indicator. The track is a box of
    code 1 across the bar, 16 pixels high, and the indicator a box of code
    3 over it, from the left end of the bar to the value. When the field
    has the focus, or its value is being edited, the focus or edit entry of
    variant 23 takes its tiles over.
30. Only the CLUT words needed. At 2 bits per pixel the engine reads the
    bitmap before the CLUT. It reads word 0 of the entry only if one of the
    pixels to send in this tile row has a code in word 0, and word 1
    likewise. Each word has a valid bit, cleared by START and when the entry
    changes. A tile of plain background takes one read, not two.
    Alternatively a word is read at the first pixel that needs it.
31. Lookup by programmable I/O and DMA channels, without a dedicated engine.
    A state machine joins the CLUT base address, the tile index, the pixel
    and a zero bit into the address of a color. One DMA channel writes this
    address to the read address of a second channel and starts it; the
    second reads the halfword and writes it to the SPI, at the pace of the
    SPI, and then enables the first channel for the next address. Two more
    channels feed the state machine in turn, with a map byte per tile and a
    bitmap byte. At 4 and 8 bits per pixel the pixel is the index and there
    is no map.
32. Enlargement. The engine sends each pixel *S* times and each pixel row *S*
    times, with *S* 2, 3 or 4: the serializer keeps the color register for
    *S* pixels, and FB_START and the map address step after *S* rows. The
    window is *S*·W × *S*·H. A 240×240 screen from 120×120 pixels at 1 bit
    per pixel takes 1,800 bytes of bitmap. A repeated row is read again, or
    kept in a line buffer; a display controller can do the same during
    refresh.
33. Depth per tile. The map has 16 bits per tile: 4 bits of CLUT index, a bit
    for 1 or 2 bits per pixel, and 11 bits of offset of the tile's data, in
    units of 8 bytes. A tile is 8 or 16 bytes, one or two per pixel row. The
    11 bits reach 16 KiB: enough for 240×240 pixels all at 2 bits per pixel
    (14,400 bytes), not for 240×280 (16,800 bytes). More tile data takes a
    wider map entry, with more bits of offset. In
    the coverage order of variant 22 a 1-bit pixel is code 0 or 3, so both
    depths share a CLUT entry. Only tiles with smooth edges take 16 bytes,
    and equal tiles can share their data.
34. A second layer. A second bitmap has its own address, stride, position and
    size, and its own CLUT entry. Inside its rectangle, a pixel with code 0
    is transparent and the pixel below is sent; any other code gives the
    color. The fetch stage makes this choice before it reads the CLUT, so
    there is still one lookup per pixel. A cursor or a pop-up then moves
    without redrawing the bitmap below.

Variants 30 to 34 are proposals: they have not been built or simulated.

The following combination is one solution, built and run as a whole
(section 7). The engine of section 4, at 2 bits per pixel in the row
layout, sends RGB444 over SPI to a 240×280 display, of which the screen is
the upper 240×240 pixels. The codes of the pixels are in the coverage
order of variant 22, with the blends of that variant. The CLUT has the 11
entries of variant 23, of 64 bits, 128-byte aligned; the tile map is 450
bytes; the bitmap is the whole screen, 14,400 bytes, or a page buffer of 4
tile rows, 1,920 bytes. The menu shows its state by the tile map, with
bands of tile rows, a focus entry, an edit entry and a button entry, and
corner tiles with a quarter disc (variant 23). A numeric field has the
slider of variant 29, in tiles with an entry of four colors of its own. On
a focus change the CPU redraws and sends one span of tile rows, as one
request per tile row (variant 24). The tile rows of the display below the
screen, which have no entry in the tile map, are sent with NO_MAP (section 4.1).

## 7. Reference implementation

Software: the u8g2 graphics library with color drivers, branch `clut` of
`\mbox{\url{https://github.com/koendv/u8g2}}`{=latex}, commit
`c647591962893b666d3990be28a9622b6a50dcc8`. The functions
`u8x8_clut_stream_rgb565()` and `u8x8_clut_stream_rgb444()` in
`csrc/u8x8_clut.c` are the software version of the engine at 1 bit per
pixel, for a bitmap
in the tile layout of u8g2. They drive ST7789, ILI9341 and GC9A01
displays, in Arduino and in MicroPython. They are weak functions: the
display driver of u8g2 sets the window for a tile row and calls them, and
an application with the engine replaces them with a function that writes
the registers and starts the request. On a Sunton ESP32-2424S012
(ESP32-C3, round 240×240 GC9A01), the MicroPython display driver,
including the bitmap and tile map, uses 8,384 bytes of heap.

Hardware: a Verilog model of the engine (`rtl/clut_dma.v`), in the files
accompanying this record and in
`\mbox{\url{https://github.com/koendv/clut-dma}}`{=latex}, tag `v1.3`.

### 7.1 Tests and proofs

At 1 bit per pixel, the testbench gives u8g2 the pixels of each request in its tile layout, converted
from the row layout where needed, and compares the bytes from the model with the bytes from
`u8x8_clut_stream_rgb565()` and `u8x8_clut_stream_rgb444()` of u8g2, in
RGB666 with the RGB565 bytes of u8g2 widened by the testbench, for 258
requests: 43 in each of the three formats and the two layouts, 8 of each
43 without tile map, with random memory latency and random output
stalls. It also checks the number of memory reads of each request, and
the values of FB_START, MAP_START, MAP_NIBBLE and H at the end.

u8g2 has no format of 2, 4 or 8 bits per pixel: there the testbench takes the expected
bytes from a C model of the color expansion, itself checked. A 2-bit bitmap
with all high bits 0 gives the bytes of u8g2 for the same 1-bit bitmap
and the first word of each CLUT entry; the byte 0x1b (codes 0, 1, 2, 3) gives the
four colors of the entry in code order; a CLUT of known colors gives the
colors of indices 0 to 3 at 8 bits per pixel, and of 0 and 1 at 4 bits per pixel; and the same codes as 2-bit pixels without map, as
4-bit and as 8-bit pixels give the same bytes. The model passes 711
requests: the 258 above, 135 at 2 bits per pixel and 318 at 4 and 8 bits per
pixel. Built without the tile layout (VERT = 0, variant 26), it passes the 582
requests in the row layout. The 711 requests also pass without the kept words
(CACHE = 0). Behind the AHB-Lite adapters the 258 requests at 1 bit per pixel pass, and a
bus error gives ERR and all bytes of the request.

Invariants of the state of the engine and of its memory and byte stream
interfaces, at all four depths, with and without the kept words, and with the kept words
without the tile layout, are proven by induction, and the APB3 and AHB-Lite adapters
against APB3 and AHB-Lite properties, with SymbiYosys (files in
`formal/`). At 4 and 8 bits per pixel a data property is checked by bounded
model checking, to a depth of 40 cycles, and not proven: in a request of one
pixel row of 1 to 8 pixels, with a memory that answers at once and an output that is always
ready, the bytes of any pixel are those of its CLUT color, in each of the
three formats. The check covers the bytes sent within the 40 cycles; it does not show that
every request ends within them.

### 7.2 FPGA builds

The model also ran, unchanged, on an FPGA (Tang Nano 20K, Gowin GW2AR-18) in three builds, each with an SPI
to a 240×280 display at half the system clock (files in `fpga/`):

\needspace{8\baselineskip}

| build | processor | registers | the engine reads from |
|----|------------------|--------|--------------------------------|
| A | 32-bit ARMv6-M (Cortex-M1), 54 MHz | APB3 | a dual-port block RAM, written by the processor |
| B | 32-bit RISC-V (GoRV32), 24 MHz | AHB-Lite | the RAM of the processor, through its own AHB-Lite master, as in an MCU |
| C | 32-bit RISC-V (GoRV32), 24 MHz | APB3 | a dual-port block RAM, written by the processor |

On builds A and C whole screens and rectangles were sent
in 16.0 system clock cycles per byte, the shortest possible: the SPI
never waited for the engine.

In build A the engine takes 833 LUTs with 4 inputs, 73 ALUs and 399 flip-flops, and
no RAM: the difference between the whole design with and without the engine.
The processor, with debug, interrupt
controller, tightly coupled memories and a UART, takes 5,216 LUTs, 174
ALUs and 2,374 flip-flops: the engine
is 17\ % of its logic and of
its flip-flops. The longest path in the engine is 11.4 ns, 88 MHz: from
DEPTH through the number of the CLUT word of the pixel and its compare with
the tag to the shift register.

The 711 requests of the testbench ran on builds A and C, the bytes on
the SPI captured with a logic analyzer: on both, all 711 gave the expected bytes and DONE,
without a gap between two bytes. So did 1,840 requests at 4 and 8 bits per
pixel made by the menu library of section 7.4, compared with its software expansion. A
whole 240×240 screen of such requests in RGB444, 30 requests of 8 pixel rows, takes
25.95 ms on the wire on build A, SPI at 27 MHz, and 58.3 ms on build C, SPI
at 12 MHz, at 4 and at 8 bits per pixel, from the first window command to the
end of the last pixel. This is the time on the wire only, without
drawing.

### 7.3 Programs at 1 bit per pixel

Example programs of the u8g2 branch (a
palette, a dashboard with color changes, an analog clock, the graphics
test and a menu) ran on builds A and B in the tile layout, through the ST7789 display
driver of u8g2, with the software version of the engine replaced by a
function that starts a request for each tile row; a demo of falling
stars drawn with Adafruit GFX ran in the row layout. With a full bitmap
they need about 10 kB of RAM in all; with a page buffer of one tile row
the display data is 829 bytes (section 4.6). A simulation of the model
with a model of the display gives the image each program ought to show.

A soldering station user interface in 24×24 Chinese characters, with a
settings menu, ran on the same builds: the CPU draws in black and white in a
page buffer of two tile rows, and the engine adds the color. The display
data takes 1,072 bytes in color (bitmap, tile map and CLUT) and 488 bytes
in black and white, and a frame in color takes the same time as in black
and white: color costs memory, not time. On build B, with the
SPI at 12 MHz, a frame in color, drawn and sent, takes 241 ms when the CPU expands the
colors in software, 141 ms of which the CPU spends sending; and 171 ms
with the engine, of which the CPU spends 70 ms sending: the window commands, and the wait for the engine.

The example of an auto gauge (`fpga/tang_nano_20k_arm/fw/async.c`) illustrates these
techniques:

- The whole screen is updated in one request, and the
  CPU is free for other tasks while the engine sends the screen update.
- The gauge is drawn into the bitmap once, at startup, and animated at
  runtime by changing CLUT entries. At runtime, only text and numbers that change are redrawn.
- The CPU starts a display update, and receives an interrupt when the
  update is completed.
- The frame rate is limited by the display interface, not by the CPU.

On build A, SPI at 27 MHz, 240×280 ST7789 display, a whole
screen takes 29.9 ms to send. Measurements show a frame rate of 30 to 32
frames per second; the CPU is busy 3.4 to 8.6 % of the time.

### 7.4 Menus at 2, 4 and 8 bits per pixel

A menu in English and Chinese, anti-aliased at 2 bits per pixel, ran on
builds A and B: the mui menu system of u8g2 over a minimal graphics layer
for the 2-bit bitmap (files in `mui_2bpp/`), with the codes in coverage
order (variant 22), the menu state as tile color (variant 23), partial
update by tile rows (variant 24) and the slider of variant 29. The font
is rendered at 24 pixels, rounded to the four codes; the checkboxes, radio
buttons and status icons are glyphs. Whole 240×240 screens in RGB444,
drawn and sent: on build A, with SPI at 27 MHz and a full bitmap,
14,978 bytes of display data, a screen takes 40.0 ms with the engine and
102.8 ms when the CPU expands the colors, and a focus change to the next
field, 8 tile rows, 13.3 ms. On build B, with SPI at 12 MHz and
a page buffer of 4 tile rows, 2,498 bytes of display data (1,920 bytes of
bitmap, 450 of tile map and 128 of CLUT) and 3,300 bytes of RAM in all,
with the variables and the stack, a screen takes 89.7 ms with the engine
and 172.3 ms in software, and a focus change 26.7 ms; the program, code
and data, is 26,068 bytes.

The menu library minimal-ui, in Rust,
`\mbox{\url{https://github.com/koendv/minimal-ui}}`{=latex}, ran on builds A and C at 2, 4 and 8 bits
per pixel, with the engine and with the CPU expanding the colors (commit
`4ae51e17cf3db20ea92100e8dc24c01f4848b4be`). At 2 bits per pixel the bitmap
is two tile rows, at 4 and 8 bits per pixel strips of 8 pixel rows: with the engine two,
used in turn (section 4.6), the CPU drawing one while the engine sends the other; in software one. A
whole 240×240 screen in RGB444, drawn and sent, and a focus change:

\needspace{10\baselineskip}

| build | bits per pixel | screen, engine | screen, software | focus change, engine |
|---|---|---|---|---|
| A, SPI 27 MHz | 2 | 28.3 ms | 71.4 ms | 7.9 to 8.6 ms |
| A, SPI 27 MHz | 4 | 28.3 ms | 71.6 ms | 7.9 to 8.1 ms |
| A, SPI 27 MHz | 8 | 26.6 ms | 73.8 ms | 7.3 to 7.6 ms |
| C, SPI 12 MHz | 2 | 59.2 ms | 134.6 ms | 16.3 to 16.8 ms |
| C, SPI 12 MHz | 4 | 59.3 ms | 122.5 ms | 16.2 to 16.5 ms |
| C, SPI 12 MHz | 8 | 59.1 ms | 124.9 ms | 16.2 to 16.5 ms |

At 4 and 8 bits per pixel the menu has no map, so its state is in the pixels.
The field with the focus is a filled box with rounded corners of radius 8 pixels, over its
tiles, and its text is drawn on the box in the colors of the box; the value
being edited is a box in the edit color. On a focus change the CPU draws and sends only the
span of pixel rows of the two fields, strip by strip. The CLUT is made at compile time from
the entries of 2 bits per pixel, in the coverage order of variant 22, each
in reverse order: for a text entry the text color, the two blends, the background. At 8
bits per pixel, code *c* of entry *r* is color index 4*r* + 3 − *c*, 64 colors for 16
entries; colors of the application follow from index 64, three indices each,
the color and its two blends. At 4 bits per pixel the 16 colors are four
such entries: the content, the focus, the rounded edge of the focus box, and the
edit color. A glyph pixel of coverage *c*, 1 to 3, is written as the index of that code, and one of coverage 0 is not written, so that
text is anti-aliased at 4 and 8 bits per pixel too. At 2 bits per pixel, the menu state is the tile map (variant 23).

The pixels alone take 25.6 ms at 27 MHz and 57.6 ms at 12 MHz: a
screen takes 1.0 to 2.7 ms more on build A and 1.5 to 1.7 ms more on build C, as the CPU draws while the engine sends. At 2, 4 and
8 bits per pixel the bytes on the SPI, captured over a walk of 43 keys through
the menu, are the bytes of the software expansion, on both builds.

## 8. License

This text: CC BY 4.0. The Verilog model, the testbenches, the formal
properties, the firmware and the scripts: BSD-2-Clause. The soft
processor cores of the FPGA prototypes are IP of the FPGA vendor and are
not included; only their configuration files are. The 24×24 font of the
soldering station is made from gb24st, copyright 1988 The Institute of
Software, Academia Sinica, under the permission notice in its file.

The author does not seek patent rights on these methods, and invites their use to bring color displays to low-cost microcontrollers.

Patent non-assertion covenant. The author does not and will not seek
patent protection for the methods disclosed in this document. To the
extent the author owns or later obtains any patent or patent application
claiming subject matter disclosed herein, the author irrevocably
covenants not to assert it against any person or entity for making,
having made, using, selling, offering for sale, or importing
implementations of the methods disclosed in this document. This
covenant binds the author and any successor in interest to such rights.

## Versions

This document is published on Zenodo. DOI 10.5281/zenodo.23835660 stands
for all versions and resolves to the latest. Each version is public from
its own date.

- Version 1.0, 2026-10-31, DOI 10.5281/zenodo.23835661: variants 1 to 17.
- Version 1.1, 2026-11-11, DOI 10.5281/zenodo.24144768: variants 18 to 21,
  and the registers of section 4.1 in place of those of version 1.0.
- Version 1.2, 2026-11-16, DOI 10.5281/zenodo.24289077:
  variants 22 to 29, and 2 bits per pixel as built.
- Version 1.3, 2026-12-27, DOI 10.5281/zenodo.25689708, this document:
  variants 30 to 34, and the engine as built now, with 1, 2, 4 and 8 bits per
  pixel, in place of the engine of versions 1.0 to 1.2. At 1 bit per pixel, a word of the CLUT
  has the background in bits 15:0 and the foreground in bits 31:16; in
  versions 1.0 to 1.2 the halves are the other way round. At 2 bits per
  pixel the two halves of each of the 2 words are exchanged in the same way.
