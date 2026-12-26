# 4 and 8 bpp modes in clut_dma

The goal: the display at 4 and 8 bpp without the CPU, as at 2 bpp. A
request started, the CPU and its RAM free for the application, the SPI
kept busy. The hardware as small as can be: the gate count and Fmax
decide.

Work in `~/src/clut-dma`, branch `bpp48` (from `main`, `b2d7706`). Read
`README.md`, `GETTING_STARTED.md`, `rtl/README.md`, sections 3, 4 and 6 of
`clut-dma.md`, `sigrok/README.md`, and the READMEs of the three builds in
`fpga/`. Then, read only, in `~/src/minimal-ui` (commit `65a477e`):
`docs/clut-dma-4-8bpp.md`, minimal-ui's needs and proposal; in
`CLUT-ENGINE-PLAN.md` the sections "The bus budget of the 8 bpp mode" and
"clut-dma at 4 and 8 bpp, the preparation, agreed"; `gorv32-ram-fault/README.md`.
minimal-ui is read only, except that `cargo run` builds into its
`target/`. If a change is needed in minimal-ui, ask the author.

Keep a log, `LOG.md` in `~/src/clut-dma`, out of git, as the log of the
2 bpp work (`~/src/clut-dma.OLD/LOG.md`, read only). Record the starting
revisions in it: clut-dma `b2d7706`, minimal-ui `65a477e`. Preserve existing
working-tree changes.

## Where the work stands

- clut_dma has a 1 bpp engine and, with the parameter BPP2, a 2 bpp mode
  (CTRL bit 6), horizontal layout. Both are verified by the testbench, the
  formal proofs and the boards. minimal-ui draws its menus at 2 bpp through
  it on both Tang Nano 20K builds.
- minimal-ui also draws at 4 and 8 bpp. There the colours are expanded in
  software, `expand_index()` in minimal-ui's `minimal-display`. A strip of
  `STRIP` pixel rows (8 by default), the whole width, a byte or a nibble a
  pixel, a plain CLUT index; no tile map.
- What minimal-ui needs, and its proposal: `docs/clut-dma-4-8bpp.md`. A
  proposal, not a decision.
- The test vectors: minimal-ui's `examples/rtl_requests.rs` writes the
  requests of the demo menu at 4 and 8 bpp in the format of
  `tb/tb_clut_dma.v`, each with the bytes of `expand_index()`:
  `cargo run -p minimal-ui-demo --features clut-dma --example rtl_requests -- DIR`,
  in `~/src/minimal-ui`; the 4 and 8 bpp batches in `DIR/bpp4/` and
  `DIR/bpp8/`. The format column of `tests.txt` is not CTRL: bits 1:0
  FORMAT, 2 VERT, 3 NO_MAP, 4 BPP2, each bit above 1 CTRL's bit two
  higher, as the testbench maps it (`wr_reg(5'h00, ...)`). It proposes the
  depth in bits 5:4, CTRL's DEPTH 7:6 below. The values: `0x10`, `0x11`
  at 2 bpp, `0x28`, `0x29` at 4 bpp, `0x38`, `0x39` at 8 bpp (NO_MAP,
  RGB565 or RGB444). At 4 and 8 bpp the testbench's LINE_STRIDE is
  `tile_cols` × 4 and × 8. If clut-dma chooses otherwise, the files are
  converted.
- The reference on the wire: the Tang Nano 20K at 4 and 8 bpp in software,
  captured with `sigrok/`, the same bytes as minimal-ui's model on the PC,
  on the Cortex-M1 and on the GoRV32. minimal-ui's `examples/wire.rs` dumps
  the bytes of a key on the PC in the lines of `sigrok/decode.sh`.
- The software baseline, a whole screen of 240 × 240, RGB444, strips of 8
  rows: the Cortex-M1 at 54 MHz, SPI 27 MHz, 72.5 ms at 4 bpp, 72.0 ms at
  8 bpp; the GoRV32 at 24 MHz, SPI 12 MHz, 124.0 ms and 125.1 ms. At 2 bpp
  by clut_dma: 29.3 ms on the Cortex-M1, 59.5 ms on the GoRV32.

## The RAM of the soft cores

- The Cortex-M1's DTCM: a write can change a bit of the word next to it. A
  firmware loaded by openocd can have a byte wrong. After `load_image`,
  `verify_image`; a wrong byte written again with `mwb`, the image verified
  again.
- The GoRV32's On-Chip RAM: a store can change a bit of a word stored a
  moment before, in every configuration of the IP, 32 KiB included
  (`gorv32-ram-fault/` in minimal-ui: the tests, designs and results). So
  `fpga/tang_nano_20k_riscv/README.md` is wrong where it calls the 32 KB
  configuration correct.
- The workaround: `fpga/tang_nano_20k_riscv_fbmem`, the GoRV32 with the
  fabric of the ARM build, `clut_fabric.v`: fbmem, 16 KiB on the AHB slave
  port, holds the data, the stack and what clut_dma reads; the On-Chip RAM
  only the code and the constants. Block RAM 45 of 46. minimal-ui's
  `boards/tang_nano_20k` runs on it, every mode the same bytes as the PC.
  clut-dma's own `fpga/tang_nano_20k_riscv/fw` is not ported to it.

## Decided

- The priority: the hardware over the firmware, the firmware over the
  software. clut-dma decides its registers by the FPGA's resources in
  synthesis and the maximum clock. minimal-ui proposes and adapts.
- The RTL, the software engine on the Tang Nano and minimal-ui's model on
  the PC give the same pixel bytes.
- The software and firmware are unreleased (the author): the registers may
  change where that gives an advantage, the author asked first. The bytes
  on the wire for each request stay the same at 1 and 2 bpp, every existing
  test and proof passing, the testbench's count of the reads without cache
  excepted (below). The RTL of 1 and 2 bpp may change (the author's
  suggestions below: the depth field, the one shift register).
- The boards: the Tang Nano 20K, the Cortex-M1 build
  (`fpga/tang_nano_20k_arm`) and the GoRV32 build with fbmem
  (`fpga/tang_nano_20k_riscv_fbmem`). The RISC-V build with the AHB read
  master (`fpga/tang_nano_20k_riscv`) is not part of this work: its data
  lies in the faulty On-Chip RAM.
- The display wiring, the clocks and the pins of clut-dma's builds stay.
- At 1 and 2 bpp FB_START and LINE_STRIDE as now: in the row layout at 1
  bpp FB_START any byte (`rtl/README.md`: "any address"), at 2 bpp a tile,
  2 bytes (`clut_dma.v`: "FB_START bit 0 is ignored"); in the vertical
  layout a tile, 8 bytes; LINE_STRIDE any value of its layout (`ref.c`
  tests narrow requests at any tile column; minimal-ui at 2 bpp and 280
  wide has a stride of 70 bytes). SIZE's width even in RGB444, as now.
- NO_MAP at 4 and 8 bpp (the author): implicit. DEPTH 2 and 3 turn off the
  map reads, whatever NO_MAP holds; MAP_START and MAP_NIBBLE not used.
  NO_MAP may read back as 0 or 1, whichever needs less logic. minimal-ui
  sets it all the same.
- The address of a CLUT word at 4 and 8 bpp (the author): the CLUT's base
  ORed with the index without bit 0, shifted to bits 2 and up; no adder.
  The register CLUT keeps bits 31:6, as now. At 4 bpp `{ clut[31:6], 6'b0 }
  | { index[3:1], 2'b00 }`, the same as `{ clut[31:6], 1'b0, index[3:1],
  2'b00 }`: the CLUT, 32 bytes, at a 64-byte boundary as now. At 8 bpp `{
  clut[31:6], 6'b0 } | { index[7:1], 2'b00 }`: the CLUT aligned to its size
  rounded up to a power of two, at least 64 bytes, so that the bits of the
  base the index reaches are zero. A CLUT of 64 entries at a 128-byte
  boundary, of 65 to 128 entries at 256, of 129 to 256 at 512. The OR saves
  the RAM or flash a 512-byte alignment would pad. An index beyond the CLUT
  reads past it: the application's responsibility. The CLUT a whole number
  of words: with an odd number of colours the last halfword belongs to the
  CLUT, unused (minimal-ui pads to an even count). minimal-ui's vectors
  place their CLUTs of 64 entries at multiples of 128 bytes: right for the
  OR.

## First: the interface, then stop

Propose the 4 and 8 bpp mode:

- the registers: how CTRL selects the depth (the author's suggestion
  below), beside VERT and NO_MAP; what FB_START, LINE_STRIDE, SIZE and CLUT
  mean at 4 and 8 bpp; the alignments (the first pixel and the stride, the
  author's suggestion below; the width and the CLUT's, decided above); the
  CLUT's size at each depth (16 entries at 4 bpp; at 8 bpp up to 256
  addressable, minimal-ui's 64 and a few inks after them);
- the parameters: a 4 and 8 bpp mode as a Verilog parameter, as BPP2: a
  build without it should not grow; if it does, say so;
- the reads: the bitmap words and the CLUT words, which are held, the
  bus budget at the worst case and on the menu's strips (minimal-ui's
  vectors), RGB444 and RGB565;
- the cost: Yosys (`make size`) and the Gowin GW2AR-18 (`size.sh`) in
  LUTs, ALUs, flip-flops and block RAM; Fmax against 54 MHz on the
  Cortex-M1 and 24 MHz on the GoRV32. No block RAM if possible: the GoRV32
  build has one block left;
- where it differs from minimal-ui's proposal, and why.

The author's suggestion for the implementation, to use or to improve on:

- The depth in CTRL: BPP2, bit 6, widened to a field DEPTH, bits 7:6: 0 1
  bpp, 1 2 bpp (BPP2 as now), 2 4 bpp, 3 8 bpp. Every value written now
  keeps its meaning; bit 7 is free. One field, so two depths cannot be set
  at once: fewer cases for the proofs. VERT stays bit 4: with VERT = 1 and
  DEPTH = 0, as now; with VERT = 1 and DEPTH != 0, unspecified. A DEPTH
  value whose parameter is absent, unspecified. A field of 3 bits for 1, 2,
  4, 8 bpp and VERT would move bits in use: if that, or another change of
  the registers, offers advantages, ask (below).
- Suggestion, not requirement: at 4 and 8 bpp FB_START on a word,
  LINE_STRIDE a multiple of 4 bytes; every pixel row then starts on a word.
  minimal-ui meets both. If the byte skip at the start of a row, needed at
  1 and 2 bpp, serves 4 and 8 bpp at no cost (with the one shift register:
  shifted 0 to 3 times by 8 bits), the alignment may be dropped: synthesis
  decides.
- One shift register for 1, 2, 4 and 8 bpp in the horizontal layout, a
  separate path for u8g2's vertical layout. A word read from memory is byte
  3, byte 2, byte 1, byte 0; in the shift register it is stored byte 0,
  byte 1, byte 2, byte 3. The pixels then leave the top of the register in
  memory order, shifted D bits at a time at D bpp: at 1 bpp bit 31 first,
  at 2 bpp bits 31:30, at 4 bpp bits 31:28 (the high nibble of byte 0), at
  8 bpp bits 31:24. At every depth a byte holds its leftmost pixel in its
  top bits, so one register serves all four. The byte order is wiring, no
  logic. It replaces today's shifter of 1 and 2 bpp (a byte of the bitmap
  word, bit-reversed, into a 9-bit register with a sentinel) and its byte
  multiplexer. To work out: the first pixel at a byte offset of FB_START
  and a row of a stride not a multiple of 4, at 1 and 2 bpp, and at 4 and 8
  bpp unless aligned (a skip at the start of the row); the tile's edge at 1
  and 2 bpp, where the colours of the next map entry take over (a byte at 1
  bpp, two at 2 bpp); the last tile in part, by the count of pixels in
  place of the sentinel; the fetch of the next word while the register
  shifts, as the handoff register `h_sh` now. In the horizontal layout each
  bitmap word a pixel row needs is read once per pixel row, at every depth,
  with CACHE = 0 too (the author): no reuse across row boundaries. With
  CACHE on this is today's count of the reads. CACHE = 0 makes the colour
  lookups, and at 1 and 2 bpp the map entries, read again, not the bitmap.
  The vertical layout reads two words per tile and pixel row, as now.
  Today's engine with CACHE = 0 reads the bitmap word again for every tile:
  at 1 and 2 bpp the testbench's count of the reads without cache
  (`exp_reads`, 3 a tile and pixel row) then changes, the formula adapted,
  the bytes the same. Synthesized against today's shifter with and without
  the 4 and 8 bpp parameter: a build without it should not grow; if it
  does, say so. The 1 and 2 bpp bytes the same, every other existing test
  and proof passing.
- The colour: a word read from the CLUT is two colours of 16 bits, little
  endian: index bit 0 selects the halfword, 0 bits 15:0, 1 bits 31:16. The
  colours as at 1 and 2 bpp; RGB666 from the 16-bit colour.
- The address of the colour word: decided, above, the index without bit 0
  ORed into the base. At 4 bpp the index bits 3:1 are bits 31:29 of the
  shift register, the halfword bit 28; at 8 bpp the index bits 7:1 are bits
  31:25, the halfword bit 24.
- The cache. With CACHE = 0 the colour is looked up for every pixel: a CLUT
  word read for every pixel. With CACHE on, the colour word read last is
  kept: when the previous pixel already read the 32-bit word the current
  pixel needs, that word is used again, not read again. Its tag is the
  colour index without bit 0: 3 bits at 4 bpp, 7 bits at 8 bpp. The CLUT's
  base does not change during a request (the register is written only when
  not busy), so the index identifies the word, as the 1 and 2 bpp path
  keeps its clut index. When the next pixel's index without bit 0 equals
  the tag, the word is not read again; the halfword is taken from the word
  kept by bit 0. A valid bit, cleared at START: a request can name another
  CLUT, or the CLUT can have changed, so the first pixel of a request
  always reads.
- The RGB serializer: the goal is to share as much RGB serialization logic
  as possible across all depths and layouts. Synthesis determines the
  extent of sharing. FORMAT is the input of the serializer FSM; DEPTH, VERT
  and NO_MAP are the inputs of the memory fetch FSM. Between them, one
  colour of 16 bits at a time, with a handshake: the fetch FSM chooses the
  colour at every depth (at 1 and 2 bpp from the tile's colours, at 4 and 8
  bpp from the CLUT word) and never knows the format; the serializer knows
  nothing of depth and layout. In RGB444 the serializer sends 12 bits a
  colour and holds a nibble between colours (`c0[11:4]`; then `{c0[3:0],
  c1[11:8]}`, `c1[7:0]`): no pairs. Today's second colour path (`pix1`) and
  the pairs at the sentinel go.
- In RGB444 a colour every 12 bits on the wire: the fastest colour rate of
  the three formats, so the worst case for the fetch FSM and the CLUT
  reads. There the cache saves the most.
- To measure, on minimal-ui's vectors: the CLUT reads per pixel with one
  word kept, and with two words kept, placed by index bit 1, each with its
  own tag (the index without bits 1:0: 2 bits at 4 bpp, 6 at 8 bpp) and its
  own valid bit (the author). Two consecutive words differ in index bit 1,
  and 3 or 4 consecutive indices span at most two consecutive words: two
  words placed so hold every anti-aliased ink whole, a role of the menu,
  four indices from a multiple of 4, 4r to 4r + 3 (`clut_8()`,
  `minimal-ui/src/clut.rs`), and an application's ink, three indices from
  64 + 3n (`ink()`), not aligned on four. The menu's text and the
  application's drawing then read the CLUT only when the ink changes. The
  cost of the second word from the synthesis.

If this prompt causes friction, and a change of it, a decision or a
suggestion, would reduce the gate count, raise the maximum clock, or bring
another advantage, ask the author: say what, and what it would gain. The
same if dropping backward compatibility offers advantages, for example in
the CTRL register.

RTL for the synthesis figures of this proposal is allowed: on a scratch
branch, not committed, thrown away after; the figures and how they were
made in LOG.md. Write the proposal in LOG.md. **Stop: no committed RTL
before the author's word.**

## After agreement

One commit a stage:

1. `tb/ref.c` at 4 and 8 bpp, written from the spec of the bytes in
   `docs/clut-dma-4-8bpp.md`, not from the RTL; minimal-ui's vectors
   against it. `ref.c` counts the memory reads by the rules above: in the
   horizontal layout each bitmap word read once per pixel row; with CACHE
   on, a colour word read only when the current pixel needs another word
   than the previous one; with CACHE = 0, a colour word every pixel.
2. The RTL, and the testbench: `make test`, `make test-nocache`,
   `make lint`; minimal-ui's vectors at 2, 4 and 8 bpp, out.txt the same as
   expected.txt; the worst cases from `ref.c` (a colour every pixel, narrow
   requests, every index, random wait states and SPI stalls).
3. The formal proofs extended to the new mode; every existing proof
   passing (`make formal`).
4. The synthesis: both Tang Nano bitstreams, the resources and Fmax,
   timing met.
5. The board, the Cortex-M1: a test in `fpga/tang_nano_20k_arm/fw` that
   runs requests of the vectors from fbmem, captured with `sigrok/` and
   compared with `expected.txt`. The GoRV32 with fbmem: after a port of
   `fpga/tang_nano_20k_riscv/fw` to it, asked first.

What goes back to minimal-ui, in LOG.md's last entry: the registers and
bits decided, the alignments, the CLUT's size and place, the format values
of the testbench if not `0x20` and `0x30` in bits 5:4, the commit of each
bitstream, the resources and the times. minimal-ui then writes its
`start_index()` for the Tang Nano and checks the board on the wire against
its own reference.

Ask first before a change of the 1 or 2 bpp modes that changes their bytes
or the meaning of a register value, a block RAM, a change of a fabric or of
fbmem beyond the new mode, a change of the FPGA memory configuration, or
any pin, wire or clock not yet agreed. Ask before editing `clut-dma.md`.
Load into the SRAM of the FPGA and the CPU's RAM; the board's flash is not
written. If the probe cannot see a core, ask the author to check the
wiring. The rule on friction above holds in every stage. If something is
unclear, ask.

## Verify and measure

- Every test of the Makefile and `nightly.sh` passing, before and after:
  the 1 and 2 bpp bytes the same; the count of the reads without cache as
  adapted.
- The bytes of the RTL, of `ref.c` and of minimal-ui's `expand_index()`
  the same, at 4 and 8 bpp, RGB444 and RGB565.
- On the board: the capture the same as the expected bytes; the time of a
  request against the wire (bytes × 8 / SPI clock); the SPI kept busy, no
  gap between bytes, with fbmem's read latency. In the testbench no gap
  with CACHE on at random wait states 0 to 3, its default. Memory stalls
  beyond may delay the bytes, a gap on the SPI, but never cause an
  underrun: no byte wrong, lost or repeated.
- A read error ends the request with ERR, at every depth. The request may
  stop early: the bytes already produced sent or dropped, whichever costs
  less; a pending RGB444 nibble dropped. Whole bytes on the wire; the
  engine idle and ready for the next START, nothing left in the
  serializer, the cache or the shift register.
- RGB666 at 4 and 8 bpp, from `ref.c`: minimal-ui's vectors have RGB444
  and RGB565 only.
- The testbench's final register checks extended to the new depths:
  MAP_START and MAP_NIBBLE unchanged at 4 and 8 bpp.
- On the board, minimal-ui's vectors repacked per request or in small
  batches: their memory images are 64 KiB, fbmem 16 KiB.
- The size: `make size` and the Gowin builds with and without the
  parameter.
- A reproducible recipe for every measurement, beside its result.

## Documents and log

- `rtl/README.md` (registers, size), the READMEs of the builds, and
  `GETTING_STARTED.md` where they change.
- Each stage an entry in LOG.md: what was done, what was measured, the
  result, the commit. The last entry says where the work stands and what
  is open, for the next session.
- Every commit message goes to the author before the commit. Nothing is
  pushed without the author's word.
