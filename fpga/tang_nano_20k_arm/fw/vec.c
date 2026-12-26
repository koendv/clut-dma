/* SPDX-License-Identifier: BSD-2-Clause */
/* Copyright (c) 2026 Koen De Vleeschauwer */

/*
  vec.c: requests of test vectors on the board, from fbmem, on the
  Cortex-M1 and on the GoRV32 with fbmem (its fw/Makefile, its hw.h:
  fbmem at 0xE8000000, the stack at its top, above the table). vec.py writes
  the bitmaps, maps and CLUTs of a group of requests into fbmem, and the
  table below; this firmware sends each request of the table to the
  display through clut_dma, and writes the hclk cycles from START to DONE
  or ERR and the STATUS of each. A capture of the display's SPI (sigrok/)
  then holds the bytes of each request, one RAMWR each.

  The table, at fbmem offset VEC_OFS, 16 + 48 * VEC_MAX bytes, words:
    0  go: vec.py writes 1; 0 when the requests are done
    1  VEC_MAX after the start, for vec.py to check; then the number of
       requests, at most VEC_MAX
    2  groups done, counted up
    3  VEC_READY after the display init
    4  + 12 * i, request i:
       0 CTRL without START   1 FB_START    2 MAP_START   3 CLUT
       4 LINE_STRIDE          5 MAP_NIBBLE  6 SIZE        7 COLMOD
       8 cycles, written      9 STATUS, written: 0 timeout
  The data below VEC_OFS; addresses in the table are bus addresses.
  VEC_OFS and VEC_MAX per build, as table and vec_max of vec.py: the
  Cortex-M1 these defaults, the table at the top of its 16 KiB of fbmem
  (the stack in DTCM), ending at 0x3FE0; the GoRV32 with fbmem its
  fw/Makefile, the table below the stack.
*/

#include <stdint.h>
#include "hw.h"

#define LCD_DIV    1u              /* sck = hclk / 2 */
#define LCD_YOFS   20u
#define ON (SPI_RST_N | SPI_BL | (128u << 8))

#ifndef VEC_OFS
#define VEC_OFS   0x3C10u
#endif
#ifndef VEC_MAX
#define VEC_MAX   20u
#endif
#define VEC       ((volatile uint32_t *)(FBMEM + VEC_OFS))
#define VEC_READY 0x56454331u
#define TIMEOUT   54000000u        /* about a second of polls */

/* hclk cycles, counting up, modulo CYC_MASK + 1 */
#ifdef __riscv
#define CYC_MASK 0xFFFFFFFFu

static uint32_t cycles(void)
{
  uint32_t v;

  __asm volatile ("csrr %0, mcycle" : "=r"(v));
  return v;
}

void trap_handler(void);
void trap_handler(void)
{
  for (;;)
    ;
}
#else
#define CYC_MASK 0xFFFFFFu        /* SysTick, 24 bits, counting down */

static uint32_t cycles(void)
{
  return CYC_MASK - SYST_CVR;
}

void fault(const char *what)
{
  (void)what;
  for (;;)
    ;
}

void systick_handler(void)
{
}
#endif

static void delay_ms(uint32_t ms)
{
  while (ms--) {
    uint32_t t0 = cycles();
    while (((cycles() - t0) & CYC_MASK) < HCLK_HZ / 1000)
      ;
  }
}

static void spi_wait(void)
{
  while (SPI_STATUS & 1)
    ;
}

static void lcd_cmd(uint8_t c)
{
  spi_wait();
  SPI_CTRL = ON | SPI_CS_N;
  SPI_CTRL = ON;                 /* chip select low, DC low: command */
  SPI_DATA = c;
  spi_wait();
  SPI_CTRL = ON | SPI_DC;        /* DC high: data */
}

static void lcd_data(uint8_t d)
{
  SPI_DATA = d;
}

static void lcd_cmd1(uint8_t c, uint8_t d)
{
  lcd_cmd(c);
  lcd_data(d);
}

static void lcd_window(unsigned x0, unsigned y0, unsigned x1, unsigned y1)
{
  y0 += LCD_YOFS;
  y1 += LCD_YOFS;
  lcd_cmd(0x2A);                 /* CASET */
  lcd_data((uint8_t)(x0 >> 8)); lcd_data((uint8_t)x0);
  lcd_data((uint8_t)(x1 >> 8)); lcd_data((uint8_t)x1);
  lcd_cmd(0x2B);                 /* RASET */
  lcd_data((uint8_t)(y0 >> 8)); lcd_data((uint8_t)y0);
  lcd_data((uint8_t)(y1 >> 8)); lcd_data((uint8_t)y1);
  lcd_cmd(0x2C);                 /* RAMWR */
}

static void lcd_init(void)
{
  SPI_DIV = LCD_DIV;
  SPI_CTRL = SPI_CS_N;           /* reset low, chip select high */
  delay_ms(10);
  SPI_CTRL = SPI_CS_N | SPI_RST_N;
  delay_ms(120);
  lcd_cmd(0x01);                 /* software reset */
  delay_ms(150);
  lcd_cmd(0x11);                 /* sleep out */
  delay_ms(120);
  lcd_cmd1(0x3A, 0x03);          /* COLMOD: rgb444 */
  lcd_cmd1(0x36, 0x00);          /* MADCTL */
  lcd_cmd(0x21);                 /* display inversion on */
  lcd_cmd(0x13);                 /* normal display mode on */
  lcd_cmd(0x29);                 /* display on */
  delay_ms(10);
  spi_wait();
  SPI_CTRL = ON | SPI_CS_N;
}

static void request(volatile uint32_t *r, uint32_t *colmod)
{
  uint32_t w = r[6] & 0xFFFu, h = (r[6] >> 16) & 0xFFFu;
  uint32_t t0, s, n = TIMEOUT;

  if (r[7] != *colmod) {
    *colmod = r[7];
    lcd_cmd1(0x3A, (uint8_t)*colmod);
  }
  lcd_window(0, 0, w - 1, h - 1);
  spi_wait();
  SPI_CTRL = ON | SPI_DC | SPI_STREAM;
  DMA_FB_START = r[1];
  DMA_MAP_START = r[2];
  DMA_CLUT = r[3];
  DMA_LINE_STRIDE = r[4];
  DMA_MAP_NIBBLE = r[5];
  DMA_SIZE = r[6];
  GPIO = GPIO_LED | GPIO_MARK;
  t0 = cycles();
  DMA_CTRL = r[0] | DMA_START;
  while (!((s = DMA_STATUS) & 6u) && --n)
    ;
  r[8] = (cycles() - t0) & CYC_MASK;
  GPIO = GPIO_LED;
  DMA_STATUS = 6u;               /* clear DONE and ERR */
  r[9] = n ? s : 0;
  spi_wait();
  SPI_CTRL = ON | SPI_CS_N;
}

int main(void)
{
  uint32_t colmod = 0x03;

#ifndef __riscv
  SYST_RVR = 0xFFFFFFu;
  SYST_CVR = 0;
  SYST_CSR = 5;                  /* enable, hclk, no interrupt */
#endif
  VEC[0] = 0;
  lcd_init();
  VEC[1] = VEC_MAX;
  VEC[2] = 0;
  VEC[3] = VEC_READY;
  for (;;) {
    while (VEC[0] != 1u)
      ;
    uint32_t n = VEC[1] < VEC_MAX ? VEC[1] : VEC_MAX;
    for (uint32_t i = 0; i < n; i++)
      request(VEC + 4 + 12 * i, &colmod);
    VEC[2] = VEC[2] + 1;
    VEC[0] = 0;
  }
}
