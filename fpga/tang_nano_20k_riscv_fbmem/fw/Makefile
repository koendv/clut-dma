# firmware for the Gowin GoRV32 with fbmem on the Tang Nano 20K
#   make vec.elf  requests of test vectors from fbmem: vec.c of the Cortex-M1
#                 build, run by its vec.py (vec.py run --rv OUT)
#   make bit, load, term, scl ... mui2bpp, demo, demo-solder, demo-menu:
#                 the firmware and the targets of the RISC-V build
#                 (../../tang_nano_20k_riscv/fw/Makefile), the same options
#   make mui2bpp MUI2_PAGE_ROWS=30: the menu with a full buffer, the whole
#                 screen, as on the Cortex-M1; it fits in the 32 KiB of fbmem
# That Makefile, included: its start.S and main.c, and hw.h and rv.ld of
# this directory: clut_dma on the APB; the code in the On-Chip RAM, data,
# bss, the buffers and the stack in fbmem. -include hw.h: the hw.h of this
# directory, also for the sources whose #include "hw.h" finds the one
# beside them first; all have the guard HW_H.

RVFW = ../../tang_nano_20k_riscv/fw
include $(RVFW)/Makefile
CFLAGS += -include $(CURDIR)/hw.h

.DEFAULT_GOAL := vec.elf

# the table of vec.c at fbmem 0x7000, 32 requests, to 0x7610: the data below
# it, the stack above it; as table and vec_max of the target rv in vec.py
vec.elf: $(RVFW)/start.S $(M1FW)/vec.c hw.h rv.ld
	$(CC) $(CFLAGS) -DFBMEM_FIXED -DVEC_OFS=0x7000u -DVEC_MAX=32u -o $@ $(RVFW)/start.S $(M1FW)/vec.c $(LDFLAGS) -lc -lgcc
	$(CROSS)size $@
