/* SPDX-License-Identifier: BSD-2-Clause */
/* Copyright (c) 2026 Koen De Vleeschauwer */

/* Gowin GoRV32 with fbmem: the code and the constants in On-Chip RAM, loaded
   over JTAG and then only read; data, bss and the stack in fbmem (a store to
   the On-Chip RAM can change a word stored before it, ../README.md). The
   data loaded over JTAG in place, as the bss and the stack. vec.c has no
   data: fbmem is its vectors and table, the stack at the top. */

MEMORY
{
  ROM (rx)  : ORIGIN = 0x40000000, LENGTH = 32K
  RAM (rw)  : ORIGIN = 0xE8000000, LENGTH = 32K
}

ENTRY(_start)

SECTIONS
{
  .text :
  {
    KEEP(*(.text.start))
    *(.text*)
    *(.rodata*)
    *(.srodata*)
    . = ALIGN(4);
    _etext = .;
  } > ROM

  .data :
  {
    _sdata = .;
    *(.data*)
    . = ALIGN(4);
    __global_pointer$ = . + 0x800;
    *(.sdata*)
    . = ALIGN(4);
    _edata = .;
  } > RAM

  .bss (NOLOAD) :
  {
    _sbss = .;
    *(.sbss*)
    *(.bss*)
    *(COMMON)
    . = ALIGN(4);
    _ebss = .;
  } > RAM

  _stack_top = ORIGIN(RAM) + LENGTH(RAM);
  /* code and data, as the about form of mui2bpp.c shows it */
  _code_bytes = (_etext - ORIGIN(ROM)) + (_edata - _sdata);
  /* stack: the rest of fbmem, at least 1 KiB, as in the RISC-V build */
  ASSERT(_ebss + 1024 <= _stack_top, "fbmem: less than 1 KiB left for the stack")
}
