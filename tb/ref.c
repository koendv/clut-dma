/* SPDX-License-Identifier: BSD-2-Clause */
/* Copyright (c) 2026 Koen De Vleeschauwer */

/*
  reference for clut_dma.
  the bitmap is in horizontal layout: a byte is 8 pixels of a pixel row,
  leftmost pixel in bit 7. for each request, the same pixels are put in the
  vertical tile layout of u8g2, and u8x8_clut_stream_rgb565() or
  u8x8_clut_stream_rgb444() of u8g2 (csrc/u8x8_clut.c) gives the expected
  bytes. pixels and rows outside the request (W, H not a multiple of 8) are
  dropped. rgb666 is the rgb565 stream of u8g2, converted here. writes:
    mem.hex       memory image, 32-bit little-endian words, for $readmemh
    tests.txt     one request per line: format tile_cols first w h fb_start map clut
    expected.txt  the bytes u8g2 sends to the display, per request
    reads.txt     the memory reads of clut_dma per request, one per line:
                  a map word at the first tile of a pixel row and at a multiple
                  of 8 tiles, a bitmap word at the first tile of a pixel row
                  and at a word boundary, a clut word when the index changes
  "measure": only whole screens, for the spi underrun measurement.
  "narrow": a rectangle 1 tile wide on a 320x240 display, for the spi
  underrun measurement.
  "uniform": as "measure", with one clut index for all tiles.
  "vmeasure": as "measure", the bitmap in vertical layout.
  vertical layout (clut_dma CTRL bit 4): the bitmap is the tile layout of
  u8g2, tile t is 8 bytes at fb + 8*t, byte c the pixel column c, bit r the
  pixel row r; fb 8-byte aligned. FB_START is the address of the first tile. the memory is given to
  u8x8_clut_stream_rgb565/444() as it is, without conversion. in tests.txt
  and expected.txt, bit 2 of the format is the vertical layout, bit 3 NO_MAP
  (clut_dma CTRL bit 5): no map, every tile clut entry 0, as u8g2 without a
  tile_clut_map; no map reads, one clut read per request. memory
  reads: a map word and a clut word as for the horizontal layout, and 2
  bitmap words per tile and pixel row.
  "fabric": for fpga/tb/tb_fabric.v, a 240x280 display in the 16 kbyte memory
  of clut_fabric. tests.txt: format tile_cols first w h fb_start. expected.txt:
  the spi bytes with d/c, "c 2a" a command, "d 00" data: the display window
  commands and the pixels.
  "bpp2": the tests above, then requests in 2 bits per pixel (CTRL DEPTH
  1; bits 5:4 of the format in tests.txt), horizontal
  layout. u8g2 has no 2 bpp; the expected bytes come from the model in
  request2(): a byte is 4 pixels, the leftmost in bits 7:6; a pixel is a
  code c of 2 bits; clut entry of 64 bits at clut + 8 * idx, c selects
  word c >> 1, bits 31:16 when c is odd, bits 15:0 when even: the color of
  code c is the halfword at clut + 8 * idx + 2 * c (word 0 as the 1-bit
  clut word). What the 4 colors mean is up to the software that
  fills the clut. two checks of the model itself: a 2 bpp bitmap with the
  high bits 0 gives the bytes of u8g2 for the same 1-bit bitmap and word 0
  of the clut, and the byte 0x1b (codes 0 1 2 3) gives the four colors in
  code order (variant 15 of the publication).
  A clut word: code 0, the background, in bits 15:0; code 1, the
  foreground, in bits 31:16. At 2 bpp an entry is two words: the color
  of code c is the halfword at clut + 8 * idx + 2 * c.
  memory reads: 2 clut words when the index changes, a bitmap word holds 2
  tiles of a pixel row.
  "lvgl": as "bpp2" without the vertical layout, for clut_dma with VERT = 0.
  "bmeasure": as "measure", in 2 bits per pixel: whole 240x240 screens, a
  random bitmap of 14,400 bytes at FB_D, MAP_A, CLUT_D.
  "bpp48": the tests of "bpp2", then requests in 4 and 8 bits per pixel
  (CTRL DEPTH, bits 7:6, 2 and 3; bits 5:4 of the format in tests.txt),
  horizontal layout, no tile map (NO_MAP ignored). The expected bytes come
  from the model in request48(): at 4 bpp a byte is 2 pixels, the first
  pixel in the high nibble; at 8 bpp a byte is a pixel; a pixel is a CLUT
  index i, its color the halfword at clut + 2 * i (little endian: index 2k
  in bits 15:0 of word k, 2k + 1 in bits 31:16); RGB444 the low 12 bits.
  A pixel row is 4 * tile_cols bytes at 4 bpp, 8 * tile_cols at 8 bpp
  (LINE_STRIDE); FB_START the first tile, on a whole word. The CLUT is
  aligned to its size rounded up to a power of two, at least 64 bytes.
  Two checks of the model itself: known colors in index order (CLUT_I), and
  a 2 bpp request without map gives the same bytes as the same codes as
  4 bpp and as 8 bpp pixels (the color of code c is then the halfword c of
  the CLUT in both).
  memory reads: a bitmap word per tile and pixel row at 4 bpp, at 8 bpp a
  word per 4 pixels of a tile that the request covers; a CLUT word when the
  pixel's word (index >> 1) is not the one kept, one word kept over the
  request.
  "lvgl48": as "bpp48" without the vertical layout, for clut_dma with VERT = 0.
  "measure48": 4 and 8 bpp only, for the spi underrun measurement: a
  240x240 screen at 4 bpp, 240x120 at 8 bpp, a random bitmap of 28,800 bytes
  at FB_M, CLUT_H (every pixel likely another CLUT word).
*/

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "u8x8_clut_driver.h"

#define MEM_SIZE 65536

/* formats */
#define F_RGB565 0
#define F_RGB444 1
#define F_RGB666 2

/* memory layout */
#define CLUT_A 0x0000   /* random */
#define CLUT_B 0x0040   /* vga palette */
#define MAP_A  0x0100   /* random */
#define MAP_B  0x0400   /* all index 5 */
#define MAP_C  0x0800   /* alternating index 0, 15 */
#define FB_A   0x1003   /* random. not aligned */
#define FB_B   0x4000   /* all pixels clear */
#define FB_C   0x6800   /* all pixels set */
#define MAX_TILES 1200  /* 320x240 */

/* 2 bpp ("bpp2"), filled only in that mode */
#define CLUT_D 0x0080   /* random, 128 bytes */
#define CLUT_E 0x0C00   /* word 0 of each entry the 1-bit word of CLUT_A, word 1 random */
#define CLUT_F 0x0C80   /* every entry fg 0xaaaa, bg 0xbbbb, near fg 0xcccc, near bg 0xdddd */
#define FB_F   0x0D00   /* 480 bytes 0x1b: pixels 00 01 10 11 */
#define FB_D   0x9000   /* random, 16 * MAX_TILES2 bytes */
#define FB_E   0xB800   /* FB_A, 30 tiles wide and 240 rows, in 2 bpp with the high bits 0 */
#define MAX_TILES2 600

/* 4 and 8 bpp ("bpp48", "lvgl48"), filled only in those modes */
#define FB_K4  0x3600   /* 64x16 at 4 bpp: the 2 bpp codes of FB_D, 512 bytes */
#define FB_K8  0x3800   /* 64x16 at 8 bpp: the same codes, 1 kbyte */
#define FB_L   0x3C00   /* 64x16 at 8 bpp, random indices 0..63, 1 kbyte */
#define CLUT_H 0xF200   /* 256 random colors, 512 bytes */
#define CLUT_G 0xF440   /* 16 random colors, 32 bytes: 64-aligned, not 128 */
#define CLUT_J 0xF480   /* 64 random colors, 128 bytes: 128-aligned, not 256 */
#define CLUT_I 0xF600   /* color of index i: 0x0101 * i */
#define FB_G   0xF800   /* 1 kbyte: byte k is k mod 256 */
#define FB_M   0x4000   /* "measure48": random, 28,800 bytes */

/* fabric: 240x280, 30x35 tiles, in 16 kbyte */
#define FAB_SIZE   0x4000
#define FAB_FB     0x0000   /* 8400 bytes */
#define FAB_MAP    0x2100   /* 525 bytes */
#define FAB_CLUT   0x2340
#define FAB_COLS   30
#define FAB_ROWS   35
#define FAB_YOFS   20       /* st7789 240x280: glass starts at ram row 20 */

static uint8_t mem[MEM_SIZE];
static FILE *tests;
static FILE *expected;
static FILE *reads;
static uint32_t rnd_state = 1;
static int fabric;      /* spi bytes with d/c */
static int no_map;      /* requests with CTRL NO_MAP */
static int quiet;       /* no tests.txt, reads.txt, expected.txt header */
static int tnum;        /* test number */

/* the bytes of put_data into a buffer instead of expected.txt */
static uint8_t *capout;
static int ncapout;
static uint8_t cap_a[240 * 240 * 3], cap_b[240 * 240 * 3];

/* output of u8x8_clut_stream_rgb565/444() for one run of tiles */
static uint8_t cap[8 * 40 * 8 * 2];
static int ncap;

/* xorshift32 */
static uint32_t rnd(void)
{
  rnd_state ^= rnd_state << 13;
  rnd_state ^= rnd_state >> 17;
  rnd_state ^= rnd_state << 5;
  return rnd_state;
}

static void put_data(uint8_t b)
{
  if ( capout != NULL )
    capout[ncapout++] = b;
  else
    fprintf(expected, fabric ? "d %02x\n" : "%02x\n", b);
}

static void put_cmd(uint8_t b)
{
  fprintf(expected, "c %02x\n", b);
}

/* rgb565 to rgb666: 8 bits per color, widened by replicating the most significant bits */
static void put_rgb666(uint16_t c)
{
  uint8_t r5 = (uint8_t)(c >> 11);
  uint8_t g6 = (uint8_t)((c >> 5) & 0x3f);
  uint8_t b5 = (uint8_t)(c & 0x1f);

  put_data((uint8_t)((r5 << 3) | (r5 >> 2)));
  put_data((uint8_t)((g6 << 2) | (g6 >> 4)));
  put_data((uint8_t)((b5 << 3) | (b5 >> 2)));
}

/* output of u8x8_clut_stream_rgb565() and u8x8_clut_stream_rgb444() */
uint8_t u8x8_cad_SendData(u8x8_t *u8x8, uint8_t cnt, uint8_t *data)
{
  (void)u8x8;
  memcpy(cap + ncap, data, cnt);
  ncap += cnt;
  return 1;
}

static uint16_t rd16(uint32_t addr)
{
  return (uint16_t)(mem[addr] | (mem[addr + 1] << 8));
}

static void wr16(uint32_t addr, uint16_t v)
{
  mem[addr] = (uint8_t)v;
  mem[addr + 1] = (uint8_t)(v >> 8);
}

/*
  rectangle of w by h pixels, top left at tile (tx, ty). tile_cols tiles per
  tile row, and bitmap bytes per pixel row. per tile row of the rectangle:
  the tiles in u8g2 vertical layout, one u8x8 draw tile run, then only the
  pixels and rows inside the rectangle.
*/
static void request(int vert, int fmt, int tile_cols, int tx, int ty, int w, int h, uint32_t fb, uint32_t map, uint32_t clut)
{
  static clut_t tab;
  u8x8_t u8x8;
  uint8_t vt[8 * 40];
  int first = ty * tile_cols + tx;
  uint32_t fb_start = vert ? fb + 8 * first : fb + 8 * ty * tile_cols + tx;   /* the first tile */
  int fmt_v = fmt | (vert << 2) | (no_map << 3);
  int n = (w + 7) / 8;
  int i, c, r, k, p;

  if ( fabric )
  {
    /* display window, as tb_fabric.v sends it: CASET, RASET, RAMWR */
    int x0 = 8 * tx;
    int x1 = x0 + w - 1;
    int y0 = 8 * ty + FAB_YOFS;
    int y1 = y0 + h - 1;

    fprintf(tests, "%x %x %x %x %x %x\n", fmt, tile_cols, first, w, h, fb_start);
    put_cmd(0x2a);
    put_data((uint8_t)(x0 >> 8)); put_data((uint8_t)x0);
    put_data((uint8_t)(x1 >> 8)); put_data((uint8_t)x1);
    put_cmd(0x2b);
    put_data((uint8_t)(y0 >> 8)); put_data((uint8_t)y0);
    put_data((uint8_t)(y1 >> 8)); put_data((uint8_t)y1);
    put_cmd(0x2c);
  }
  else if ( !quiet )
  {
    fprintf(tests, "%x %x %x %x %x %x %x %x\n", fmt_v, tile_cols, first, w, h, fb_start, map, clut);
    fprintf(expected, "# %d %d %d %d %d %d\n", tnum++, fmt_v, tile_cols, first, w, h);
  }

  memset(&u8x8, 0, sizeof(u8x8));
  for ( i = 0; i < U8X8_CLUT_ENTRY_CNT; i++ )
  {
    tab[i][0] = rd16(clut + 4 * i);
    tab[i][1] = rd16(clut + 4 * i + 2);
  }
  u8x8.clut = tab;
  u8x8.tile_clut_map = no_map ? NULL : mem + map;

  /* memory reads of clut_dma, with the clut index kept over the request */
  {
    int nreads = 0, valid = 0, last_idx = 0, y;

    for ( y = 0; y < h && w > 0; y++ )
      for ( c = 0; c < n; c++ )
      {
        int tile = first + (y / 8) * tile_cols + c;
        uint32_t fbaddr = fb_start + y * tile_cols + c;
        int idx = no_map ? 0 : (mem[map + tile / 2] >> (4 * (tile & 1))) & 15;

        if ( !no_map && (c == 0 || tile % 8 == 0) )
          nreads++;
        if ( !valid || idx != last_idx )
          nreads++;
        valid = 1;
        last_idx = idx;
        if ( vert )
          nreads += 2;
        else if ( c == 0 || fbaddr % 4 == 0 )
          nreads++;
      }
    if ( !quiet )
      fprintf(reads, "%d\n", nreads);
  }

  if ( w == 0 || h == 0 )
    return;

  for ( k = 0; k * 8 < h; k++ )
  {
    /* the tiles of this tile row in u8g2 vertical layout: in the memory as
       it is, or converted from the horizontal layout */
    uint8_t *tp = vt;

    if ( vert )
      tp = mem + fb + 8 * (first + k * tile_cols);
    else
    {
      memset(vt, 0, sizeof(vt));
      for ( i = 0; i < n; i++ )
        for ( c = 0; c < 8; c++ )
          for ( r = 0; r < 8; r++ )
          {
            int y = 8 * (ty + k) + r;
            uint8_t b = mem[fb + y * tile_cols + tx + i];
            if ( b & (0x80 >> c) )
              vt[8 * i + c] |= (uint8_t)(1 << r);
          }
    }

    ncap = 0;
    if ( fmt == F_RGB444 )
      u8x8_clut_stream_rgb444(&u8x8, tp, (uint8_t)n, (uint16_t)(first + k * tile_cols));
    else
      u8x8_clut_stream_rgb565(&u8x8, tp, (uint8_t)n, (uint16_t)(first + k * tile_cols));

    /* pixel rows of the tile row, w pixels each */
    for ( r = 0; r < 8 && k * 8 + r < h; r++ )
    {
      if ( fmt == F_RGB444 )
      {
        uint8_t *row = cap + r * 12 * n;
        for ( p = 0; p < w / 2 * 3; p++ )
          put_data(row[p]);
      }
      else
      {
        uint8_t *row = cap + r * 16 * n;
        for ( p = 0; p < w; p++ )
        {
          if ( fmt == F_RGB666 )
            put_rgb666((uint16_t)((row[2 * p] << 8) | row[2 * p + 1]));
          else
          {
            put_data(row[2 * p]);
            put_data(row[2 * p + 1]);
          }
        }
      }
    }
  }
}

/* random rectangle on a random display. rgb444: even width */
static void random_request(int vert, int fmt)
{
  int tile_cols = 1 + rnd() % 40;
  int tile_rows = MAX_TILES / tile_cols;
  int tx, ty, w, h;

  /* SIZE.H has 12 bits: at most 4095 pixel rows */
  if ( tile_rows > 511 )
    tile_rows = 511;
  tx = rnd() % tile_cols;
  ty = rnd() % tile_rows;
  w = 1 + rnd() % ((tile_cols - tx) * 8);
  h = 1 + rnd() % ((tile_rows - ty) * 8);

  if ( fmt == F_RGB444 && (w & 1) )
    w++;
  request(vert, fmt, tile_cols, tx, ty, w, h, vert ? FB_A + 5 : FB_A, MAP_A, CLUT_A);
}

/*
  2 bpp, horizontal layout: rectangle of w by h pixels, top left at tile (tx,
  ty); tile_cols tiles per tile row, 2 * tile_cols bitmap bytes per pixel row
*/
static uint16_t color2(uint32_t clut, int idx, int code)
{
  return rd16(clut + 8 * (uint32_t)idx + 2 * (uint32_t)code);   /* halfword c of the entry */
}

static void request2(int fmt, int tile_cols, int tx, int ty, int w, int h, uint32_t fb, uint32_t map, uint32_t clut)
{
  int first = ty * tile_cols + tx;
  int stride = 2 * tile_cols;
  uint32_t fb_start = fb + 8 * ty * stride + 2 * tx;   /* the first tile */
  int fmt_v = fmt | (no_map << 3) | 16;
  int n = (w + 7) / 8;
  int x, y, c;

  if ( !quiet )
  {
    fprintf(tests, "%x %x %x %x %x %x %x %x\n", fmt_v, tile_cols, first, w, h, fb_start, map, clut);
    fprintf(expected, "# %d %d %d %d %d %d\n", tnum++, fmt_v, tile_cols, first, w, h);
  }

  /* memory reads of clut_dma: a map word as in 1 bpp, 2 clut words when the
     index changes, a bitmap word at the first tile of a pixel row and at a
     word boundary */
  {
    int nreads = 0, valid = 0, last_idx = 0;

    for ( y = 0; y < h && w > 0; y++ )
      for ( c = 0; c < n; c++ )
      {
        int tile = first + (y / 8) * tile_cols + c;
        uint32_t fbaddr = fb_start + y * stride + 2 * c;
        int idx = no_map ? 0 : (mem[map + tile / 2] >> (4 * (tile & 1))) & 15;

        if ( !no_map && (c == 0 || tile % 8 == 0) )
          nreads++;
        if ( !valid || idx != last_idx )
          nreads += 2;
        valid = 1;
        last_idx = idx;
        if ( c == 0 || fbaddr % 4 == 0 )
          nreads++;
      }
    if ( !quiet )
      fprintf(reads, "%d\n", nreads);
  }

  for ( y = 0; y < h && w > 0; y++ )
    for ( x = 0; x < w; x++ )
    {
      int tile = first + (y / 8) * tile_cols + x / 8;
      int idx = no_map ? 0 : (mem[map + tile / 2] >> (4 * (tile & 1))) & 15;
      int code = (mem[fb_start + y * stride + x / 4] >> (6 - 2 * (x % 4))) & 3;
      uint16_t p = color2(clut, idx, code);

      if ( fmt == F_RGB444 )
      {
        /* pixel pairs: 3 bytes, {p0[11:0], p1[11:0]} */
        if ( x % 2 == 0 )
          continue;
        {
          int code0 = (mem[fb_start + y * stride + (x - 1) / 4] >> (6 - 2 * ((x - 1) % 4))) & 3;
          uint16_t p0 = color2(clut, idx, code0);   /* same tile: x odd */

          put_data((uint8_t)(p0 >> 4));
          put_data((uint8_t)(((p0 & 0xf) << 4) | ((p >> 8) & 0xf)));
          put_data((uint8_t)p);
        }
      }
      else if ( fmt == F_RGB666 )
        put_rgb666(p);
      else
      {
        put_data((uint8_t)(p >> 8));
        put_data((uint8_t)p);
      }
    }
}

/* random 2 bpp rectangle on a random display. rgb444: even width */
static void random_request2(int fmt)
{
  int tile_cols = 1 + rnd() % 40;
  int tile_rows = MAX_TILES2 / tile_cols;
  int tx, ty, w, h;

  if ( tile_rows > 511 )
    tile_rows = 511;
  tx = rnd() % tile_cols;
  ty = rnd() % tile_rows;
  w = 1 + rnd() % ((tile_cols - tx) * 8);
  h = 1 + rnd() % ((tile_rows - ty) * 8);

  if ( fmt == F_RGB444 && (w & 1) )
    w++;
  request2(fmt, tile_cols, tx, ty, w, h, FB_D, MAP_A, CLUT_D);
}

/* the 2 bpp regions, after fill_memory */
static void fill_memory2(void)
{
  int i, x, y;

  /* random colors, in each word first bits 31:16, then bits 15:0 */
  for ( i = 0; i < 128; i += 2 )
    wr16(CLUT_D + (i ^ 2), (uint16_t)rnd());
  for ( i = 0; i < 16; i++ )
  {
    wr16(CLUT_E + 8 * i, rd16(CLUT_A + 4 * i));
    wr16(CLUT_E + 8 * i + 2, rd16(CLUT_A + 4 * i + 2));
    wr16(CLUT_E + 8 * i + 6, (uint16_t)rnd());   /* code 3 */
    wr16(CLUT_E + 8 * i + 4, (uint16_t)rnd());   /* code 2 */
    wr16(CLUT_F + 8 * i, 0xbbbb);
    wr16(CLUT_F + 8 * i + 2, 0xaaaa);
    wr16(CLUT_F + 8 * i + 4, 0xdddd);
    wr16(CLUT_F + 8 * i + 6, 0xcccc);
  }
  for ( i = 0; i < 480; i++ )
    mem[FB_F + i] = 0x1b;
  for ( i = 0; i < 16 * MAX_TILES2; i++ )
    mem[FB_D + i] = (uint8_t)rnd();
  /* FB_A in 2 bpp: pixel b becomes 0b */
  for ( y = 0; y < 240; y++ )
    for ( x = 0; x < 240; x++ )
      if ( mem[FB_A + 30 * y + x / 8] & (0x80 >> (x % 8)) )
        mem[FB_E + 60 * y + x / 4] |= (uint8_t)(1 << (6 - 2 * (x % 4)));
}

/*
  check of the model: FB_E with CLUT_E in 2 bpp gives the bytes of u8g2 for
  FB_A with CLUT_A in 1 bpp. then the same request as a test of clut_dma
*/
static int check_degenerate(int fmt, int tx, int ty, int w, int h)
{
  int na;

  quiet = 1;
  capout = cap_a; ncapout = 0;
  request(0, fmt, 30, tx, ty, w, h, FB_A, MAP_A, CLUT_A);
  na = ncapout;
  capout = cap_b; ncapout = 0;
  request2(fmt, 30, tx, ty, w, h, FB_E, MAP_A, CLUT_E);
  capout = NULL;
  quiet = 0;
  if ( na != ncapout || memcmp(cap_a, cap_b, (size_t)na) != 0 )
  {
    fprintf(stderr, "ref: 2 bpp model differs from u8g2: fmt %d %d %d %d %d\n", fmt, tx, ty, w, h);
    return 0;
  }
  request2(fmt, 30, tx, ty, w, h, FB_E, MAP_A, CLUT_E);
  return 1;
}

/* check of the model: codes 0 1 2 3, the four colors in code order */
static int check_directed(void)
{
  static const uint8_t want[8] = { 0xbb, 0xbb, 0xaa, 0xaa, 0xdd, 0xdd, 0xcc, 0xcc };

  quiet = 1;
  capout = cap_a; ncapout = 0;
  request2(F_RGB565, 30, 0, 0, 4, 1, FB_F, MAP_A, CLUT_F);
  capout = NULL;
  quiet = 0;
  if ( ncapout != 8 || memcmp(cap_a, want, 8) != 0 )
  {
    fprintf(stderr, "ref: 2 bpp model: wrong colors for 0x1b\n");
    return 0;
  }
  return 1;
}

/* the 2 bpp tests */
static int tests2(void)
{
  int fmt, i;

  if ( !check_directed() )
    return 0;
  for ( fmt = F_RGB565; fmt <= F_RGB666; fmt++ )
  {
    int odd = (fmt == F_RGB444) ? 0 : 1;   /* rgb444: even widths */

    request2(fmt, 30, 0, 0, 240, 8, FB_D, MAP_A, CLUT_D);             /* one tile row */
    request2(fmt, 30, 7, 5, 88, 8, FB_D, MAP_A, CLUT_D);              /* run in the middle of a tile row */
    request2(fmt, 30, 29, 19, 8, 8, FB_D, MAP_A, CLUT_D);             /* last tile of 240x160 */
    request2(fmt, 30, 0, 0, 240, 160, FB_D, MAP_A, CLUT_D);           /* 240x160, the random bitmap */
    request2(fmt, 30, 4, 10, 72, 48, FB_D, MAP_A, CLUT_D);            /* rectangle */
    request2(fmt, 30, 29, 3, 8, 80, FB_D, MAP_A, CLUT_D);             /* one tile column, right edge */
    request2(fmt, 17, 0, 0, 134 + odd, 32, FB_D, MAP_A, CLUT_D);      /* odd width */
    request2(fmt, 30, 0, 0, 240, 135, FB_D, MAP_A, CLUT_D);           /* partial tile row */
    request2(fmt, 30, 3, 2, 6 + odd, 3, FB_D, MAP_A, CLUT_D);         /* less than a tile */
    request2(fmt, 30, 0, 0, 240, 16, FB_B, MAP_B, CLUT_D);            /* all 00: background */
    request2(fmt, 30, 0, 0, 240, 16, FB_C, MAP_C, CLUT_D);            /* all 11: near the foreground */
    request2(fmt, 30, 0, 0, 240, 8, FB_F, MAP_A, CLUT_F);             /* 00 01 10 11 */
    request2(fmt, 30, 0, 0, 0, 40, FB_D, MAP_A, CLUT_D);              /* empty: w = 0 */
    request2(fmt, 30, 0, 0, 40, 0, FB_D, MAP_A, CLUT_D);              /* empty: h = 0 */
    for ( i = 0; i < 20; i++ )
      random_request2(fmt);
    /* the high bits 0: as u8g2 in 1 bpp */
    if ( !check_degenerate(fmt, 0, 0, 240, 240) ||
         !check_degenerate(fmt, 4, 10, 72, 48) ||
         !check_degenerate(fmt, 20, 12, 80, 40) ||
         !check_degenerate(fmt, 1, 1, 36 + odd, 13) )
      return 0;
    no_map = 1;
    request2(fmt, 30, 0, 0, 240, 160, FB_D, MAP_C, CLUT_D);           /* whole bitmap */
    request2(fmt, 30, 4, 10, 72 + odd, 45, FB_D, MAP_C, CLUT_D);      /* rectangle, partial tiles */
    for ( i = 0; i < 5; i++ )
      random_request2(fmt);
    no_map = 0;
  }
  return 1;
}

/*
  4 and 8 bpp, horizontal layout, no map: rectangle of w by h pixels, top
  left at tile (tx, ty); tile_cols tiles per tile row, bpp * tile_cols
  bitmap bytes per pixel row
*/
static int pixel48(int bpp, uint32_t row, int x)
{
  if ( bpp == 8 )
    return mem[row + x];
  return (mem[row + x / 2] >> (x % 2 ? 0 : 4)) & 15;   /* the first pixel in the high nibble */
}

static void request48(int fmt, int bpp, int tile_cols, int tx, int ty, int w, int h, uint32_t fb, uint32_t clut)
{
  int first = ty * tile_cols + tx;
  int stride = bpp * tile_cols;
  uint32_t fb_start = fb + 8 * ty * stride + bpp * tx;   /* the first tile */
  int fmt_v = fmt | (no_map << 3) | ((bpp == 8 ? 3 : 2) << 4);
  int n = (w + 7) / 8;
  int x, y, c;

  if ( !quiet )
  {
    fprintf(tests, "%x %x %x %x %x %x %x %x\n", fmt_v, tile_cols, first, w, h, fb_start, MAP_A, clut);
    fprintf(expected, "# %d %d %d %d %d %d\n", tnum++, fmt_v, tile_cols, first, w, h);
  }

  /* memory reads of clut_dma: the bitmap words of each tile and pixel row
     the request covers, a CLUT word when the pixel's word is not the one
     kept */
  {
    int nreads = 0, valid = 0, last_word = 0;

    for ( y = 0; y < h && w > 0; y++ )
    {
      for ( c = 0; c < n; c++ )
      {
        int px = w - 8 * c < 8 ? w - 8 * c : 8;   /* pixels of the tile in the request */
        nreads += bpp == 8 && px > 4 ? 2 : 1;
      }
      for ( x = 0; x < w; x++ )
      {
        int word = pixel48(bpp, fb_start + y * stride, x) >> 1;

        if ( !valid || word != last_word )
          nreads++;
        valid = 1;
        last_word = word;
      }
    }
    if ( !quiet )
      fprintf(reads, "%d\n", nreads);
  }

  for ( y = 0; y < h && w > 0; y++ )
    for ( x = 0; x < w; x++ )
    {
      uint32_t row = fb_start + y * stride;
      uint16_t p = rd16(clut + 2 * (uint32_t)pixel48(bpp, row, x));

      if ( fmt == F_RGB444 )
      {
        /* pixel pairs: 3 bytes, {p0[11:0], p1[11:0]} */
        if ( x % 2 == 0 )
          continue;
        {
          uint16_t p0 = rd16(clut + 2 * (uint32_t)pixel48(bpp, row, x - 1));

          put_data((uint8_t)(p0 >> 4));
          put_data((uint8_t)(((p0 & 0xf) << 4) | ((p >> 8) & 0xf)));
          put_data((uint8_t)p);
        }
      }
      else if ( fmt == F_RGB666 )
        put_rgb666(p);
      else
      {
        put_data((uint8_t)(p >> 8));
        put_data((uint8_t)p);
      }
    }
}

/* random 4 or 8 bpp rectangle on a random display, in the 9,600 random bytes at FB_D. rgb444: even width */
static void random_request48(int fmt, int bpp)
{
  int tile_cols = 1 + rnd() % 40;
  int tile_rows = 9600 / (8 * bpp * tile_cols);
  int tx, ty, w, h;

  if ( tile_rows < 1 )
  {
    tile_cols = 9600 / (8 * bpp);
    tile_rows = 1;
  }
  tx = rnd() % tile_cols;
  ty = rnd() % tile_rows;
  w = 1 + rnd() % ((tile_cols - tx) * 8);
  h = 1 + rnd() % ((tile_rows - ty) * 8);

  if ( fmt == F_RGB444 && (w & 1) )
    w++;
  request48(fmt, bpp, tile_cols, tx, ty, w, h, FB_D, CLUT_H);
}

/* the 4 and 8 bpp regions, after fill_memory2 */
static void fill_memory48(void)
{
  int i, x, y;

  for ( i = 0; i < 256; i++ )
    wr16(CLUT_H + 2 * i, (uint16_t)rnd());
  for ( i = 0; i < 16; i++ )
    wr16(CLUT_G + 2 * i, (uint16_t)rnd());
  for ( i = 0; i < 64; i++ )
    wr16(CLUT_J + 2 * i, (uint16_t)rnd());
  for ( i = 0; i < 256; i++ )
    wr16(CLUT_I + 2 * i, (uint16_t)(0x0101 * i));
  for ( i = 0; i < 1024; i++ )
  {
    mem[FB_G + i] = (uint8_t)i;
    mem[FB_L + i] = (uint8_t)(rnd() & 63);
  }
  /* the codes of FB_D at 2 bpp (30 tiles a row, 60 bytes), pixels 0..63 of rows 0..15 */
  for ( y = 0; y < 16; y++ )
    for ( x = 0; x < 64; x++ )
    {
      int code = (mem[FB_D + 60 * y + x / 4] >> (6 - 2 * (x % 4))) & 3;

      mem[FB_K4 + 32 * y + x / 2] |= (uint8_t)(code << (x % 2 ? 0 : 4));
      mem[FB_K8 + 64 * y + x] = (uint8_t)code;
    }
}

/* check of the model: known colors in index order */
static int check_directed48(void)
{
  static const uint8_t want[8] = { 0x00, 0x00, 0x01, 0x01, 0x02, 0x02, 0x03, 0x03 };
  int ok;

  quiet = 1;
  capout = cap_a; ncapout = 0;
  request48(F_RGB565, 8, 30, 0, 0, 4, 1, FB_G, CLUT_I);   /* bytes 00 01 02 03 */
  ok = ncapout == 8 && memcmp(cap_a, want, 8) == 0;
  capout = cap_a; ncapout = 0;
  request48(F_RGB565, 4, 30, 0, 0, 4, 1, FB_G, CLUT_I);   /* bytes 00 01: pixels 0 0 0 1 */
  ok = ok && ncapout == 8 && cap_a[0] == 0 && cap_a[6] == 1 && cap_a[7] == 1;
  capout = NULL;
  quiet = 0;
  if ( !ok )
    fprintf(stderr, "ref: 4/8 bpp model: wrong colors\n");
  return ok;
}

/*
  check of the model: a 2 bpp request without map (the color of code c the
  halfword c of the CLUT) gives the same bytes as the same codes at 4 bpp
  and at 8 bpp. then the requests as tests of clut_dma
*/
static int check_degenerate48(int fmt, int w, int h)
{
  int na, nb, nc, nm = no_map;

  quiet = 1;
  no_map = 1;
  capout = cap_a; ncapout = 0;
  request2(fmt, 30, 0, 0, w, h, FB_D, MAP_A, CLUT_D);
  na = ncapout;
  capout = cap_b; ncapout = 0;
  request48(fmt, 4, 8, 0, 0, w, h, FB_K4, CLUT_D);
  nb = ncapout;
  if ( na != nb || memcmp(cap_a, cap_b, (size_t)na) != 0 )
    na = -1;
  capout = cap_b; ncapout = 0;
  request48(fmt, 8, 8, 0, 0, w, h, FB_K8, CLUT_D);
  nc = ncapout;
  capout = NULL;
  quiet = 0;
  no_map = nm;
  if ( na != nc || memcmp(cap_a, cap_b, (size_t)nc) != 0 )
  {
    fprintf(stderr, "ref: 4/8 bpp model differs from the 2 bpp model: fmt %d %d %d\n", fmt, w, h);
    return 0;
  }
  request48(fmt, 4, 8, 0, 0, w, h, FB_K4, CLUT_D);
  request48(fmt, 8, 8, 0, 0, w, h, FB_K8, CLUT_D);
  return 1;
}

/* the 4 and 8 bpp tests: NO_MAP set, as minimal-ui; a few without */
static int tests48(void)
{
  int fmt, bpp, i;

  if ( !check_directed48() )
    return 0;
  no_map = 1;
  for ( fmt = F_RGB565; fmt <= F_RGB666; fmt++ )
  {
    int odd = (fmt == F_RGB444) ? 0 : 1;   /* rgb444: even widths */

    for ( bpp = 4; bpp <= 8; bpp += 4 )
    {
      int rows = 9600 / (30 * bpp);         /* pixel rows of FB_D, 30 tiles wide: 80 at 4 bpp, 40 at 8 bpp */

      request48(fmt, bpp, 30, 0, 0, 240, 8, FB_D, CLUT_H);            /* one strip */
      request48(fmt, bpp, 30, 7, 1, 88, 8, FB_D, CLUT_H);             /* run in the middle of a strip */
      request48(fmt, bpp, 30, 29, 2, 8, 8, FB_D, CLUT_H);             /* last tile of a row */
      request48(fmt, bpp, 30, 0, 0, 240, rows, FB_D, CLUT_H);         /* all of FB_D */
      request48(fmt, bpp, 30, 4, 1, 72, 24, FB_D, CLUT_H);            /* rectangle */
      request48(fmt, bpp, 30, 29, 0, 8, 32, FB_D, CLUT_H);            /* one tile column, right edge */
      request48(fmt, bpp, 17, 0, 0, 134 + odd, 32, FB_D, CLUT_H);     /* odd width */
      request48(fmt, bpp, 30, 0, 0, 240, rows - 5, FB_D, CLUT_H);     /* not a multiple of 8 rows */
      request48(fmt, bpp, 30, 3, 1, 6 + odd, 3, FB_D, CLUT_H);        /* less than a tile */
      for ( i = 1 + !odd; i <= 17; i += 1 + !odd )                      /* narrow: the 8 bpp word boundary */
        request48(fmt, bpp, 30, 5, 0, i, 2, FB_D, CLUT_H);
      request48(fmt, bpp, 30, 0, 0, 240, 16, FB_B, CLUT_H);           /* all index 0: one CLUT read */
      request48(fmt, bpp, 30, 0, 0, 240, 16, FB_C, CLUT_H);           /* all index 15 or 255 */
      request48(fmt, bpp, 256 / bpp, 0, 0, 2048 / bpp, 1, FB_G, CLUT_H);       /* 256 bytes 0..255: every index in order */
      request48(fmt, bpp, 256 / bpp, 0, 0, 2048 / bpp, 1, FB_G, CLUT_I);       /* known colors */
      request48(fmt, bpp, 30, 0, 0, 0, 40, FB_D, CLUT_H);             /* empty: w = 0 */
      request48(fmt, bpp, 30, 0, 0, 40, 0, FB_D, CLUT_H);             /* empty: h = 0 */
      for ( i = 0; i < 20; i++ )
        random_request48(fmt, bpp);
      no_map = 0;                                                       /* NO_MAP clear: no map at 4 and 8 bpp all the same */
      request48(fmt, bpp, 30, 4, 1, 72 + odd, 21, FB_D, CLUT_H);
      no_map = 1;
    }
    request48(fmt, 4, 30, 0, 0, 240, 16, FB_D, CLUT_G);               /* 4 bpp, CLUT 64-aligned, bit 6 set */
    request48(fmt, 8, 8, 0, 0, 64, 16, FB_L, CLUT_J);                 /* 8 bpp, 64 colors, CLUT 128-aligned, bit 7 set */
    if ( !check_degenerate48(fmt, 64, 16) ||
         !check_degenerate48(fmt, 36 + odd, 13) )
      return 0;
  }
  no_map = 0;
  return 1;
}

static void fill_memory(void)
{
  /* vga palette as rgb565, foreground/background swapped half way */
  static const uint16_t vga[16] = {
    0x0000, 0x0015, 0x0540, 0x0555, 0xA800, 0xA815, 0xAAA0, 0xAD55,
    0x52AA, 0x52BF, 0x57EA, 0x57FF, 0xFAAA, 0xFABF, 0xFFEA, 0xFFFF };
  int i;

  for ( i = 0; i < 16; i++ )
  {
    /* random 16-bit, also in the upper bits that rgb444 ignores. each
       entry: first the foreground, bits 31:16, then the background, bits
       15:0 */
    wr16(CLUT_A + 4 * i + 2, (uint16_t)rnd());
    wr16(CLUT_A + 4 * i, (uint16_t)rnd());
    wr16(CLUT_B + 4 * i + 2, vga[15 - i]);
    wr16(CLUT_B + 4 * i, vga[i]);
  }
  for ( i = 0; i < MAX_TILES / 2; i++ )
  {
    mem[MAP_A + i] = (uint8_t)rnd();
    mem[MAP_B + i] = 0x55;
    mem[MAP_C + i] = 0xF0;
  }
  for ( i = 0; i < MAX_TILES * 8; i++ )
  {
    mem[FB_A + i] = (uint8_t)rnd();
    mem[FB_B + i] = 0x00;
    mem[FB_C + i] = 0xFF;
  }
}

static int open_files(int size)
{
  FILE *hex;
  int i;

  hex = fopen("mem.hex", "w");
  tests = fopen("tests.txt", "w");
  expected = fopen("expected.txt", "w");
  reads = fopen("reads.txt", "w");
  if ( hex == NULL || tests == NULL || expected == NULL || reads == NULL )
  {
    perror("ref");
    return 0;
  }
  for ( i = 0; i < size; i += 4 )
    fprintf(hex, "%02x%02x%02x%02x\n", mem[i + 3], mem[i + 2], mem[i + 1], mem[i]);
  fclose(hex);
  return 1;
}

/* memory of clut_fabric, 240x280 */
static int fabric_main(void)
{
  int i;

  for ( i = 0; i < FAB_COLS * FAB_ROWS * 8; i++ )
    mem[FAB_FB + i] = (uint8_t)rnd();
  for ( i = 0; i < (FAB_COLS * FAB_ROWS + 1) / 2; i++ )
    mem[FAB_MAP + i] = (uint8_t)rnd();
  for ( i = 0; i < 16 * 4; i++ )
    mem[FAB_CLUT + (i ^ 2)] = (uint8_t)rnd();   /* in each word first bits 31:16, then bits 15:0 */
  if ( !open_files(FAB_SIZE) )
    return 1;

  fabric = 1;
  request(0, F_RGB444, FAB_COLS, 0, 0, 240, 280, FAB_FB, FAB_MAP, FAB_CLUT);      /* whole screen */
  request(0, F_RGB565, FAB_COLS, 3, 5, 56, 32, FAB_FB, FAB_MAP, FAB_CLUT);        /* rectangle */
  request(0, F_RGB666, FAB_COLS, 25, 34, 40, 8, FAB_FB, FAB_MAP, FAB_CLUT);       /* bottom right */
  request(0, F_RGB565, FAB_COLS, 0, 0, 240, 8, FAB_FB, FAB_MAP, FAB_CLUT);        /* top tile row */
  request(0, F_RGB565, FAB_COLS, 1, 1, 37, 13, FAB_FB, FAB_MAP, FAB_CLUT);        /* odd size */

  fclose(tests);
  fclose(expected);
  fclose(reads);
  return 0;
}

/* "measure": only whole screens, for the spi underrun measurement */
int main(int argc, char **argv)
{
  int fmt, i;
  int measure = argc > 1 && strcmp(argv[1], "measure") == 0;
  int narrow = argc > 1 && strcmp(argv[1], "narrow") == 0;
  int uniform = argc > 1 && strcmp(argv[1], "uniform") == 0;
  int vmeasure = argc > 1 && strcmp(argv[1], "vmeasure") == 0;
  int lvgl = argc > 1 && strcmp(argv[1], "lvgl") == 0;
  int bpp2 = lvgl || (argc > 1 && strcmp(argv[1], "bpp2") == 0);
  int bmeasure = argc > 1 && strcmp(argv[1], "bmeasure") == 0;
  int lvgl48 = argc > 1 && strcmp(argv[1], "lvgl48") == 0;
  int bpp48 = lvgl48 || (argc > 1 && strcmp(argv[1], "bpp48") == 0);
  int measure48 = argc > 1 && strcmp(argv[1], "measure48") == 0;
  int vert;

  if ( argc > 1 && strcmp(argv[1], "fabric") == 0 )
    return fabric_main();

  fill_memory();
  if ( bpp2 || bmeasure || bpp48 || measure48 )
    fill_memory2();
  if ( bpp48 || measure48 )
    fill_memory48();
  if ( measure48 )   /* 28,800 random bytes, over FB_B, FB_C, FB_D */
    for ( i = 0; i < 28800; i++ )
      mem[FB_M + i] = (uint8_t)rnd();
  if ( bpp48 )
    bpp2 = 1, lvgl = lvgl48;
  if ( bmeasure )   /* a whole 240x240 screen in 2 bpp, over FB_E */
    for ( i = 0; i < 16 * 900; i++ )
      mem[FB_D + i] = (uint8_t)rnd();
  if ( !open_files(MEM_SIZE) )
    return 1;

  for ( vert = 0; vert <= 1; vert++ )
  for ( fmt = F_RGB565; fmt <= F_RGB666; fmt++ )
  {
    int odd = (fmt == F_RGB444) ? 0 : 1;   /* rgb444: even widths */
    /* vertical: the random bitmap 8-byte aligned, FB_A + 5 */
    uint32_t fb = vert ? FB_A + 5 : FB_A;

    if ( lvgl && vert )
      continue;
    if ( measure48 )
    {
      if ( !vert )
      {
        request48(fmt, 4, 30, 0, 0, 240, 240, FB_M, CLUT_H);         /* 240x240 at 4 bpp */
        request48(fmt, 8, 30, 0, 0, 240, 120, FB_M, CLUT_H);         /* 240x120 at 8 bpp */
      }
      continue;
    }
    if ( bmeasure )
    {
      if ( !vert )
        request2(fmt, 30, 0, 0, 240, 240, FB_D, MAP_A, CLUT_D);       /* whole screen, 2 bpp */
      continue;
    }
    if ( narrow || uniform || measure )
    {
      if ( vert )
        continue;
      if ( narrow )
        request(0, fmt, 40, 20, 0, 8, 240, FB_A, MAP_A, CLUT_A);    /* 1 tile wide, 320x240 */
      else
        request(0, fmt, 30, 0, 0, 240, 240, FB_A, uniform ? MAP_B : MAP_A, CLUT_A); /* whole screen */
      continue;
    }
    if ( vmeasure )
    {
      if ( vert )
        request(1, fmt, 30, 0, 0, 240, 240, fb, MAP_A, CLUT_A);     /* whole screen, vertical */
      continue;
    }
    request(vert, fmt, 30, 0, 0, 240, 8, fb, MAP_A, CLUT_A);            /* one tile row, 240 wide */
    request(vert, fmt, 30, 7, 5, 88, 8, fb, MAP_A, CLUT_A);             /* run in the middle of a tile row */
    request(vert, fmt, 30, 29, 29, 8, 8, fb, MAP_A, CLUT_A);            /* last tile of 240x240 */
    request(vert, fmt, 30, 0, 0, 240, 240, fb, MAP_A, CLUT_A);          /* whole screen, 240x240 */
    request(vert, fmt, 30, 4, 10, 72, 48, fb, MAP_A, CLUT_A);           /* rectangle */
    request(vert, fmt, 30, 29, 3, 8, 80, fb, MAP_A, CLUT_A);            /* one tile column, right edge */
    request(vert, fmt, 30, 20, 12, 80, 40, fb, MAP_A, CLUT_A);          /* rectangle at the right edge */
    request(vert, fmt, 40, 0, 0, 320, 240, fb, MAP_A, CLUT_A);          /* whole screen, 320x240 */
    request(vert, fmt, 17, 0, 0, 134 + odd, 240, fb, MAP_A, CLUT_A);    /* 135x240, odd width */
    request(vert, fmt, 30, 0, 0, 240, 135, fb, MAP_A, CLUT_A);          /* 240x135, partial tile row */
    request(vert, fmt, 30, 3, 2, 6 + odd, 3, fb, MAP_A, CLUT_A);        /* less than a tile */
    request(vert, fmt, 30, 0, 0, 240, 16, FB_B, MAP_B, CLUT_B);         /* all background, index 5 */
    request(vert, fmt, 30, 0, 0, 240, 16, FB_C, MAP_C, CLUT_B);         /* all foreground, index 0 and 15 */
    request(vert, fmt, 30, 0, 0, 0, 40, fb, MAP_A, CLUT_A);             /* empty: w = 0 */
    request(vert, fmt, 30, 0, 0, 40, 0, fb, MAP_A, CLUT_A);             /* empty: h = 0 */
    for ( i = 0; i < 20; i++ )
      random_request(vert, fmt);
    /* NO_MAP: the map is not read; MAP_C would give index 0 and 15 */
    no_map = 1;
    request(vert, fmt, 30, 0, 0, 240, 240, fb, MAP_C, CLUT_A);          /* whole screen, 240x240 */
    request(vert, fmt, 30, 4, 10, 72 + odd, 45, fb, MAP_C, CLUT_A);     /* rectangle, partial tiles */
    request(vert, fmt, 30, 0, 0, 240, 16, FB_C, MAP_C, CLUT_B);         /* all foreground */
    for ( i = 0; i < 5; i++ )
      random_request(vert, fmt);
    no_map = 0;
  }
  if ( bpp2 && !tests2() )
    return 1;
  if ( bpp48 && !tests48() )
    return 1;

  fclose(tests);
  fclose(expected);
  fclose(reads);
  return 0;
}
