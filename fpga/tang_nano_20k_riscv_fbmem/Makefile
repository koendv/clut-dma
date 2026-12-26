# Tang Nano 20K bitstream: Gowin GoRV32 with clut_fabric and fbmem
#   make        build impl/pnr/clut_rvf.fs with Gowin EDA
#   make load   load the bitstream into the fpga (sram, lost at power off)
#   make flash  write the bitstream to the flash of the board

GWPATH ?= /opt/Gowin_V1.9.12.04
BITSTREAM = impl/pnr/clut_rvf.fs

# gw_sh needs the system freetype, as in gw_ide.sh of Gowin
GW_SH = env LD_LIBRARY_PATH=$(GWPATH)/IDE/lib \
	LD_PRELOAD=/usr/lib/x86_64-linux-gnu/libfreetype.so.6 \
	$(GWPATH)/IDE/bin/gw_sh

SRC = build.tcl top.v tang_nano_20k_riscv_fbmem.cst tang_nano_20k_riscv_fbmem.sdc \
	src/gowin_gorv32/gowin_gorv32.v \
	../tang_nano_20k_arm/rtl/clut_fabric.v ../tang_nano_20k_arm/rtl/apb_reg_slave.v ../rtl/fbmem.v \
	../rtl/spi_lcd.v ../../rtl/clut_dma.v

$(BITSTREAM): $(SRC)
	$(GW_SH) build.tcl > build.log 2>&1 || (tail -20 build.log; false)
	@grep -h 'WARN\|ERROR' build.log | sort -u || true

load: $(BITSTREAM)
	openFPGALoader -b tangnano20k $(BITSTREAM)

flash: $(BITSTREAM)
	openFPGALoader -b tangnano20k -f $(BITSTREAM)

clean:
	rm -rf impl build.log

.PHONY: load flash clean
