# LOG

The log of the 4 and 8 bpp mode of clut_dma (`prompt/clut-dma-4-8bpp-prompt.md`).
Out of git. Each stage an entry: what was done, what was measured, the result.

## Stage 0: the start, 2026-12-22

| repository | branch | commit |
|---|---|---|
| `~/src/clut-dma` | bpp48 | `b2d7706` (the prompt added to the index, not committed) |
| `~/src/minimal-ui` | main | `0f36e6d`; the prompt names `65a477e`. `0f36e6d` changes only OVERVIEW and README; the proposal, the plan, `gorv32-ram-fault/` and the vector generator are those of `65a477e` |

minimal-ui's vectors: `cargo run -q -p minimal-ui-demo --features clut-dma --example rtl_requests -- DIR`,
DIR = `/tmp/claude-1000/s/478467657557/scratchpad/vec` (scratch).
2 bpp 1,158 requests in 34 batches; 4 bpp 920 in 17; 8 bpp 920 in 34.
All FB_START word aligned, all strides multiples of 4, CLUTs at 0x0 and 0x80.

The baseline, at `b2d7706`: `make test`, `test-nocache`, `test-bpp2`, `test-lvgl`, `ahb`, `fabric`, `lint` pass, 0 errors.
`make formal`: 18 tasks, all PASS, about 6 minutes. `nightly.sh` not yet run.
`make size`, Yosys 0.70, the same as the 2 bpp LOG:

| parameters | flip-flops | gates | gate equivalents |
|---|---|---|---|
| CACHE=1 | 409 | 1,617 | 5,371 |
| CACHE=0 | 345 | 1,475 | 4,684 |
| CACHE=1, BPP2=1 | 491 | 1,890 | 6,436 |
| CACHE=1, BPP2=1, VERT=0 | 481 | 1,751 | 6,146 |

The probe: XV-Link CMSIS-DAP; the Cortex-M1 bitstream in the FPGA, openocd `m1.cfg` sees the core (DPIDR 0x2ba01477).

## Measured: CLUT reads on minimal-ui's vectors

Recipe: `python3 -I /tmp/claude-1000/s/478467657557/scratchpad/tools/clutreads.py DIR`
(a model of the reads, not the RTL: bitmap words once per pixel row; a CLUT word when the index without bit 0 changes;
two words: slot by index bit 1, tag the index without bits 1:0).

| | 4 bpp | 8 bpp |
|---|---|---|
| pixels | 2,101,760 | 2,101,760 |
| CLUT reads a pixel, CACHE = 0 | 1 | 1 |
| CLUT reads a pixel, one word kept | 0.0428 | 0.0431 |
| CLUT reads a pixel, two words kept | 0.0099 | 0.0103 |
| all reads a pixel, one word | 0.168 | 0.293 |
| all reads a pixel, two words | 0.135 | 0.260 |
| all reads per 64 pixels, one word | 10.7 | 18.8 |
| highest index | 10 | 34 |

The second word saves 77 % of the CLUT reads, 20 % (4 bpp) and 11 % (8 bpp) of all reads; the worst case unchanged.
No index of 64 or above: the application's inks are not in the vectors.

## Assessment of the prompt and the proposal

Before the interface proposal. The open questions to the author:

1. The latency tolerance at 1 and 2 bpp with one colour at a time (clut-dma.md 4.5: no underrun up to 24 wait states).
   Decided (the author, 2026-12-22): 8 wait states at 1 and 2 bpp too (point 5); beyond, reported only. The author:
   1 bit read for 12 or 16 bits sent, no problem. Estimate, the worst tile edge at 2 bpp: map, 2 CLUT, bitmap word,
   4 reads of 2 + 8 + 1 cycles, 44 cycles, against about 5 bytes downstream (the colour handshake, the serializer,
   the 2-byte skid, the SPI data register), 80 cycles at P = 16. So no second set of tile colours; to be checked by
   `make measure` at +spi=16. clut-dma.md 4.5 may change above 8 wait states: its own session.
2. The internal formal assertions of the sentinel and the pairs: rewritten, not "passing".
   Decided (the author, 2026-12-22): yes; the port, bus, register and state properties unchanged, the internal ones
   replaced. The author asked for assertions on the colour handoff between the fetch FSM and the serializer: proposed
   in the reply of 2026-12-22 (protocol, count, serializer phase, abort, addresses, one read a word a row, a symbolic
   word for the cache).
3. ERR: dropping bytes breaks `make ahb` (32 bytes at 1 bpp).
   The author's suggestion (2026-12-22): on a read error set ERR and take the word as 0; the request runs to its end.
   Assessed: no abort path, the byte count always W x H, no RGB444 nibble left; `make ahb` adapted (256 bytes, not 32);
   rtl/README and clut-dma.md 4.3 change. Asked: also no reads after the first error (each later read taken as 0
   without the bus), so a bad address faults once, not for the whole request.
   Decided (the author, 2026-12-22): the word taken as 0 on an error, no reads after the first error, ERR at the end
   (instead of DONE) with the full byte count. Measured on today's engine below. To change: `make ahb` (256 bytes),
   the formal properties of the abort, `rtl/README.md` (real-time properties, ERR); `clut-dma.md` 4.3 in its own session.
   Considered, then dropped (the author: too complicated): the registers stopping at the first failed read. H
   cannot stop, the walk ends the request by it. Final: the word taken as 0 on an error, no reads after the first
   error, ERR at the end with the full byte count; the registers at the end as after DONE.
4. Unsupported DEPTH and VERT with DEPTH: read back 0, as variant 26, not unspecified.
   Decided (the author, 2026-12-22): a DEPTH the build lacks reads back 0 (not bit 7 masked); with VERT, DEPTH 0.
5. The "no gap" SPI rate: P = 16 required, P = 8 reported.
   Decided (the author, 2026-12-22): no gap with the SPI at half the system clock (`+spi=16`) up to 8 wait states:
   random 0 to 3 (the default) and fixed 4, 5, 8, every depth and format, CACHE on. More than 8 wait states, and
   `+spi=8`: reported only. Reason: internal SRAM of STM32 and the RISC-V ESP32s 0 wait states plus bus contention;
   STM32 flash 2 to 5; the RISC-V ESP32s' GDMA cannot read flash (C3, C6, H2).
6. minimal-ui's `Placed` is `align(128)`: at 8 bpp a CLUT of 65 to 128 entries needs 256.
   The author: the CLUT aligned to its size rounded up to a power of two. Checked: at 4 and 8 bpp right with a
   minimum of 64 (CLUT keeps bits 31:6); at 1 bpp always 64; at 2 bpp the concatenation needs 128 whatever the
   size, so a 2 bpp CLUT of 8 entries or fewer (64 bytes or less) needs the minimum 128. Asked: minimum 128 at
   2 bpp, or the OR at 2 bpp too.
   Decided (the author, 2026-12-22): the OR at every depth. The CLUT word address is `{ CLUT[31:6], 6'b0 } | (word << 2)`,
   word = idx at 1 bpp, { idx, code[1] } at 2 bpp, index[3:1] at 4 bpp, index[7:1] at 8 bpp. One rule for every depth:
   the CLUT aligned to its size rounded up to a power of two, at least 64 bytes. 1 bpp unchanged (bits 5:2 below the
   register). 2 bpp: CLUT bit 6 no longer ignored; the same addresses for a 128-aligned CLUT. Every 2 bpp CLUT in
   clut-dma's tests and firmware and in minimal-ui is 128-aligned (ref.c CLUT_D, CLUT_E, CLUT_F; `mui2bpp.c`
   `aligned(128)`; minimal-ui `Placed`): the same bytes. To change: the formal assertion of the 2 bpp CLUT address,
   the `clut_dma.v` header, `rtl/README.md`; `clut-dma.md` (section 4.1, variants 15, 25) asked first, in its own session.
   The author's form: the colour index ci, 8 bits, its bit 0 dropped, ORed with the CLUT base: the RAM address.
   ci = { idx, pixel bit } at 1 bpp, { idx, code } at 2 bpp, the pixel at 4 and 8 bpp; halfword = ci[0].
   The OR: 3 gates (address bits 8:6), bits 5:2 wiring, as CLUT keeps bits 31:6. The multiplexer is in forming ci:
   the pixel at the top of the shift register (bits 31:24) is right-aligned by depth, and idx sits at ci[4:1] at
   1 bpp, ci[5:2] at 2 bpp. Estimate: an 8-bit multiplexer, to be measured.

## Measured: a read error as a word of 0, on today's engine

Scratch, not committed: branch `scratch-err` (worktree `/tmp/claude-1000/s/478467657557/scratchpad/wt-err`) against
`scratch-base` (`wt-base`), both from `b2d7706`. The variant: `rd_err` sets `err_seen`; the word read as 0; no reads
after it (each read state completes at once with 0); S_ABORT gone; the request runs to its end, ERR instead of DONE.
`tb_clut_dma.v`: the bus error test expects 256 bytes (16 x 8, RGB565), not 32.
For Gowin, both fabrics with an error source, `.rd_err(rd_ack && rd_addr[31])` (scratch only): with `rd_err` tied
low, as in `clut_fabric.v`, synthesis removes the error logic of both.

Yosys (`make size` configurations):

| | today | variant |
|---|---|---|
| CACHE=1 | 409 FF, 1,617 gates, 5,371 GE | 409, 1,614, 5,384 |
| CACHE=0 | 345, 1,475, 4,684 | 345, 1,479, 4,703 |
| BPP2=1 | 491, 1,890, 6,436 | 491, 1,897, 6,457 |
| BPP2=1, VERT=0 | 481, 1,751, 6,146 | 481, 1,782, 6,190 |

Gowin GW2AR-18, `fpga/tang_nano_20k_arm/size.sh` in each worktree, BPP2=1, one place-and-route each:

| | LUT | ALU | FF | hclk Fmax | worst path |
|---|---|---|---|---|---|
| today, with an error source | 757 | 84 | 467 | 54.5 MHz, slack 0.18 ns | dma state -> state |
| variant | 805 | 84 | 468 | 61.0 MHz, slack 2.12 ns | dma state -> rd_addr |

Today's error override (`state <= S_ABORT` on `rd_ack && rd_err`) lies on the state path; with `rd_err` tied low it
is removed (rtl/README: Fmax about 65 MHz). One run each: the place-and-route varies by some 100s of ps.

Tests of the variant (`wt-err`, U8G2=~/src/u8g2): `make test`, `test-nocache`, `test-bpp2`, `test-lvgl`, `ahb` (the new
bus error test: 256 bytes, ERR), `lint` pass. `make fabric` failed with the scratch error source: fbmem is at
0x80000000 on the Cortex-M1, so `rd_addr[31]` failed every read. With `rd_err` tied low, as committed, it passes.

## The prototype of the new engine (scratch, not committed)

Branch `scratch-48`, worktree `/tmp/claude-1000/s/478467657557/scratchpad/wt-48`, `rtl/clut_dma.v` rewritten:
one shift register for 1, 2, 4, 8 bpp (byte 0 at the top, pixels leave the top D bits at a time; the vertical layout
loads its 8 pixels into the top byte); the fetch FSM hands one colour of 16 bits at a time to the serializer, which
knows only FORMAT (RGB444: a nibble held between colours, no pairs); no handoff of a tile, no second set of
colours, no sentinel: a 3-bit pixel counter; the CLUT word address `{ CLUT[31:6], 6'b0 } | (word << 2)`; at 4 and 8
bpp one CLUT word kept, tag = index[7:1]; a read error as a word of 0, no reads after it, ERR at the end; DEPTH in
CTRL bits 7:6, a depth the build lacks reads 0, 0 with VERT; parameters CACHE, BPP2, BPP48, VERT. No formal block.
Scratch testbench: CTRL from the format column bits 5:2; LINE_STRIDE `tile_cols << depth`; the final register checks
by depth (MAP_START unchanged at 4 and 8 bpp); the read count not checked with CACHE = 0; the bus error 256 bytes.

Tests (`U8G2=~/src/u8g2`): lint clean in 7 configurations; `make test` (258, the read counts of ref.c),
`test-nocache`, `test-bpp2` (393, with and without cache) pass. minimal-ui's vectors, a sim with BPP2 = BPP48 = 1
(`tools/runvec.sh`): 85 of 85 batches, 2, 4 and 8 bpp, the same bytes as `expand_index()`.

Yosys (`make size` method):

| engine | today | prototype |
|---|---|---|
| 1 bpp, CACHE=1 | 409 FF, 5,371 GE | 380 FF, 5,207 GE |
| 1 + 2 bpp | 491, 6,436 | 414, 5,821 |
| 1 + 4 + 8 bpp | | 385, 5,746 |
| 1, 2, 4, 8 bpp | | 418, 6,346 |
| 1 bpp, VERT=0 | 399, 5,053 | 374, 4,890 |
| 1 + 2 bpp, VERT=0 | 481, 6,146 | 408, 5,557 |
| 1, 2, 4, 8 bpp, VERT=0 | | 412, 6,068 |
| CACHE=0, 1 bpp | 345, 4,684 | 340, 4,720 |
| CACHE=0, 1, 2, 4, 8 bpp | | 385, 6,059 |

Gowin GW2AR-18, the whole ARM design (`tools/gwfull.sh`: the design with `clut_dma #(PARAMS)` in `clut_fabric.v`,
a timing report of `fabric/dma` added to the sdc); clut_dma = the design minus the design without it
(5,371 LUT, 202 ALU, 2,500 FF, 40 BSRAM, from `size.sh`); slack at 54 MHz (18.52 ns) of clut_dma's worst path,
one place-and-route each:

| engine | LUT | ALU | FF | BSRAM | clut_dma slack |
|---|---|---|---|---|---|
| today, 1 bpp | 649 | 84 | 385 | 0 | 2.62 ns |
| today, 1 + 2 bpp (as committed) | 769 | 84 | 466 | 0 | 3.18 ns |
| prototype, 1 bpp | 635 | 84 | 354 | 0 | 5.79 ns |
| prototype, 1 + 2 bpp | 739 | 84 | 387 | 0 | 1.57 ns |
| prototype, 1 + 4 + 8 bpp | 749 | 87 | 359 | 0 | 5.19 ns |
| prototype, 1, 2, 4, 8 bpp | 826 | 87 | 391 | 0 | 4.15 ns |
| prototype, 1, 2, 4, 8 bpp, VERT=0 | 757 | 87 | 385 | 0 | 2.51 ns |

The slack varies by run (1.6 to 4.1 ns on near the same logic): repeated with three placement options, below.
The worst path at 1 and 2 bpp: state -> the operand multiplexer of the map adder -> map_sum[2] -> the nibble
multiplexer (tile_idx) -> the compare with the kept index (need_clut) -> the next state or the enable of rd_addr,
11 logic levels, two thirds routing. The same path as today's (rtl/README.md, Timing).

SPI underruns of the prototype (sim with BPP2 = BPP48 = 1; `tools/meas1.sh`; the sets of `ref measure`, `narrow`,
`vmeasure`, `bmeasure`; minimal-ui's 4 and 8 bpp vectors; a synthetic worst case, `tools/worst.py`: random
indices 0..255, a CLUT word every pixel, RGB444, RGB565, RGB666 at 4 and 8 bpp, bytes from an independent Python
model). Every run: the bytes the same.

| set | +spi=16, ws random 0..3, 4, 5, 8 | +spi=16 ws 16 | ws 24 | ws 32 | +spi=8 ws 8 |
|---|---|---|---|---|---|
| 1 bpp whole screens | 0 | 0 | 0 | 7,840 cycles (0.13 %) | 0 |
| 1 bpp narrow | 0 | 0 | 0 | 988 (0.5 %) | 0 |
| vertical | 0 | 0 | 35,000 (0.6 %) | 293,754 (4.9 %) | 2,000 |
| 2 bpp | 0 | 0 | 35,000 (0.6 %) | 197,528 (3.3 %) | 2,000 |
| 4 bpp vectors | 0 | | | | 0 |
| 8 bpp vectors | 0 | | | | 0 |
| worst case 4 and 8 bpp | 0 | 1,256 (0.3 %) | | | 5,929 (3 %) |

The decided requirement (no gap at +spi=16 up to 8 wait states) is met. Reads on the vectors: 0.168 a pixel at 4 bpp,
0.293 at 8 bpp, as the model.

## Measured: the adders (variants of the prototype, scratch)

In `/tmp/claude-1000/s/478467657557/scratchpad/var/`, from the prototype `clut_dma_P.v`:

- A: the decisions from small counters: `mnib` (3 bits, the map nibble of the tile in the map word) and `fbyte`
  (2 bits, the bitmap byte of the tile), loaded at the first tile of a row (in S_WAIT, as CTRL comes with START),
  stepped per tile; need_map, need_fb, tile_idx and the skip from them, not from the adders. The adders feed only
  rd_addr and the start registers.
- B: A, and one 33-bit adder used in turn: the map in S_WAIT when a map word is read and in a new state S_NEXTM
  (the map step at the end of a tile row, one cycle more per 8 pixel rows), the bitmap otherwise.
- C: A, and both adders 24 bits (map 25 nibble bits), bits 31:24 passed through: a bitmap or map buffer must not
  cross a 16 MiB boundary.
- D: B with the shared adder 25 bits.

Yosys, gate equivalents (flip-flops):

| | 1 bpp | 1, 2, 4, 8 bpp | 1, 2, 4, 8 bpp, VERT=0 |
|---|---|---|---|
| P | 5,207 (380) | 6,344 (418) | 6,066 (412) |
| A | 5,300 (385) | 6,419 (423) | 6,139 (417) |
| B | 5,271 (386) | 6,401 (424) | 6,059 (418) |
| C | 5,204 (385) | 6,328 (423) | 6,054 (417) |
| D | 5,221 (386) | 6,346 (424) | 6,006 (418) |

Gowin, all depths (`.BPP2(1),.BPP48(1)`), `tools/gwfull.sh` with `set_option -place_option 0, 2, 3`
(`gw-jobs.txt`), clut_dma's worst path (slack at 54 MHz, 18.52 ns):

| | LUT | ALU | FF | slack, placement 0 / 2 / 3 | clut_dma Fmax |
|---|---|---|---|---|---|
| today, 1 + 2 bpp | 769 | 84 | 466 | 3.18 / 1.54 / 1.06 | 57 to 65 MHz |
| P | 826 | 87 | 391 | 4.15 / 1.51 / 3.32 | 59 to 70 MHz |
| A | 831 | 87 | 396 | 5.20 / 7.11 / 8.50 | 75 to 100 MHz |
| B | 871, 879 | 54 | 396 | 3.28 / 5.86 / 6.57 | 66 to 83 MHz |
| C | 816 | 71 | 396 | 8.48 / 8.09 / 8.39 | 96 to 100 MHz |
| D | 868 | 46 | 396 | 4.75 / 5.55 / 6.10 | 72 to 81 MHz |

(B and D placement 0: built before a fix of the declaration order, which Gowin accepted.)
C: fewer LUTs and ALUs than P, 5 flip-flops more, and its worst path 10.0 to 10.4 ns in every placement.
Its worst paths: c -> fb_start, depth -> hs_color, vert -> rd_addr; no longer through a decision.
The shared adder saves 33 ALUs and costs 45 to 53 LUTs on this FPGA.

Variant C: all tests pass (test, nocache, bpp2 with BPP2 and with all depths, lvgl with all depths and VERT=0, ahb),
minimal-ui's 85 vector batches the same bytes. Underruns (`measC-jobs.txt`): 0 on measure, narrow, vmeasure, bmeasure
at +spi=16 ws random, 4, 5, 8, 16; 4 and 8 bpp vectors 0 at ws 8; worst case 0 up to ws 8, 1,256 cycles at ws 16.

Variant C by depth (Yosys GE, flip-flops; Gowin placement 0, LUT ALU FF, clut_dma slack at 54 MHz):

| depths | Yosys | Gowin |
|---|---|---|
| 1 bpp | 5,204 (385) | 630, 68, 359, 8.76 ns |
| 1 bpp, VERT=0 | 4,887 (379) | 564, 68, 353, > 9.06 ns |
| 1 + 2 bpp | 5,806 (419) | 719, 68, 392, 8.94 ns |
| 1 + 4 + 8 bpp | 5,717 (390) | |
| 1, 2, 4, 8 bpp | 6,328 (423) | 816, 71, 396, 8.08 to 8.48 ns |
| 1, 2, 4, 8 bpp, VERT=0 | 6,054 (417) | 760, 71, 390, 9.31 ns |

## Decided 2026-12-22: variant C. Measured: an overflow of the 24-bit adders as ERR

Directed test `/tmp/claude-1000/s/478467657557/scratchpad/ovf/tb_ovf.v` (14 requests at 0x20FFxxxx: buffers that end at
0x21000000, and that cross it in the bitmap, the map, within a row, at 1, 4, 8 bpp and vertical; references far
from a boundary with the same low address bits).

- E: 25-bit adds; the carry kept with FB_START and MAP_START (sticky until written) and with the read address; the read
  with a carry is a read error (word 0, no reads after, ERR at the end, full byte count). One read at the wrapped
  address reaches the bus.
- G: E, the carry from bit 23 of the operands and the sum (C's adders unchanged).
- H: 25-bit adds, one sticky flag set when a sum taken (a read address, FB_START, MAP_START) has the carry; ERR at
  the end; reads go on at the wrapped addresses. A request started from a wrapped FB_START that is not written
  again gives no ERR.

All three: ERR in the 9 crossing requests, not in the 5 that end at the boundary; C wraps without ERR.

| | Yosys GE (FF), all depths | Gowin LUT ALU FF | slack at 54 MHz, placement 0 / 2 / 3 |
|---|---|---|---|
| C | 6,328 (423) | 816 71 396 | 8.48 / 8.09 / 8.39 |
| E | 6,377 (426) | 872 73 401 | 7.29 / 6.89 / 8.61 |
| G | 6,374 (426) | 852 71 401 | 7.61 / 7.63 / 8.17 |
| H | 6,382 (425) | 831 73 399 | 7.10 / 7.80 / >= 8.35 (worst path not in clut_dma) |

## Decided 2026-12-22

- Overflow: H. 25-bit adds (map 26 nibble bits), bits 31:24 passed through; a carry in a sum that is taken (a read
  address, FB_START or MAP_START at a row end) sets a sticky flag, cleared at START; ERR at the end, the full byte
  count; reads go on at the wrapped addresses. Documented rule: a bitmap or map buffer does not cross a 16 MiB
  boundary.
- Parameters: VERT and CACHE only; every build has 1, 2, 4 and 8 bpp; BPP2 and BPP48 dropped.
- Documentation: the 16 MiB rule and the overflow behaviour in rtl/README.md; the changes of clut-dma.md listed for
  their own session.

## Proposal for minimal-ui (not applied: minimal-ui is read only)

Today (0f36e6d): only the four 2 bpp cluts are placed (`place!`: `Placed`, `repr(C, align(128))`, section `.clut`,
which memory-m1.x puts in FBMEM and memory-rv.x in RAM). The 4 and 8 bpp CLUTs of a theme are constants promoted
to `.rodata` (`&minimal_ui::clut::clut_4(..)`, `&clut_8_with::<N>(..)`): not aligned, and on the Cortex-M1 not in
memory clut_dma reads. Rule of the engine: the CLUT aligned to its size rounded up to a power of two, at least 64
bytes (2 bpp 128 bytes, 4 bpp 32 -> 64, 8 bpp 2 * (64 + 3 * inks): 128 without inks, 256 up to 21 inks, 512 up to
64 inks).

1. minimal-ui/src/clut.rs: placed wrappers for 4 and 8 bpp, like `Placed`:

       #[cfg_attr(feature = "clut-dma", repr(C, align(64)))]
       #[cfg_attr(not(feature = "clut-dma"), repr(transparent))]
       pub struct Placed4(pub [u16; 16]);
       // 8 bpp: three alignments, the theme tool picks by N
       #[cfg_attr(feature = "clut-dma", repr(C, align(128)))] ... pub struct Placed8x128<const N: usize>(pub [u16; N]);
       #[cfg_attr(feature = "clut-dma", repr(C, align(256)))] ... pub struct Placed8x256<const N: usize>(pub [u16; N]);
       #[cfg_attr(feature = "clut-dma", repr(C, align(512)))] ... pub struct Placed8x512<const N: usize>(pub [u16; N]);

   and `place!` taking the type: `place!(NAME, TYPE, VALUE)` (or keep `place!` for 2 bpp and add a second arm),
   with the feature in section `.clut`. Without the feature: no padding, as now.
2. tools/minimal-ui-theme: emit, for each of the 4 + 4 CLUTs,

       minimal_ui::place!(PLACED_LIGHT_4BPP_444, minimal_ui::clut::Placed4, minimal_ui::clut::clut_4(&LIGHT_444));
       minimal_ui::place!(PLACED_LIGHT_8BPP_444, minimal_ui::clut::Placed8x128<64>,
                          minimal_ui::clut::clut_8_with::<64>(&LIGHT_444, &LIGHT_INKS_444));

   the 8 bpp type by n8 (<= 64: x128, <= 128: x256, else x512), and in the impl
   `const LIGHT_4BPP_444: &'static [u16; 16] = &PLACED_LIGHT_4BPP_444.0;`, `const LIGHT_8BPP_444: &'static [u16] =
   &PLACED_LIGHT_8BPP_444.0;`. The trait `Theme` unchanged.
3. Regenerate themes/default.rs and themes/mui_2bpp.rs.
4. Cost with the feature: 8 more statics in `.clut`. The section has no KEEP in memory-m1.x or memory-rv.x, so an
   unused CLUT is dropped by --gc-sections. Padding at most size - 2 bytes each (4 bpp: 32 bytes).
   FBMEM on the M1: 4 x 64 + 4 x 128 = 768 bytes more if all are linked.
5. Check: a test that the address of each placed CLUT is a multiple of its alignment (as pass.rs checks `r.clut`).

Revised (the author, 2026-12-22): the alignment from the size of the CLUT in bytes: > 256 -> 512, > 128 -> 256,
else 64. Open: a CLUT of 65..128 bytes (2 bpp: 128; 8 bpp without inks: 128) needs 128, as the CLUT address is
base OR word (base bit 6 set and an index with bit 6: the wrong entry). Proposed: > 256 -> 512, > 128 -> 256,
> 64 -> 128, else 64. 2 bpp 128, 4 bpp 64, 8 bpp 128 / 256 / 512. Agreed by the author, 2026-12-22.

## Quick test: a second CLUT word at 4 and 8 bpp (variant K = H + tag1, valid1, LRU; w1 reused)

Bytes the same on minimal-ui's 4 and 8 bpp vectors and the worst case (104 runs, +spi=16 ws 8, no underrun in H or K).

| reads | H, one word | K, two words | saved |
|---|---|---|---|
| 4 bpp vectors | 352,763 | 282,631 | 19.9 % |
| 8 bpp vectors | 615,921 | 546,435 | 11.3 % |
| worst case | 12,956 | 12,189 | 5.9 % |

Cost, all depths: Yosys 6,382 -> 6,502 GE (+120, 1.9 %), 425 -> 435 FF; Gowin 831/73/399 -> 838/81/409
LUT/ALU/FF; slack 7.69 / 8.60 / 8.10 ns (H 7.10 / 7.80 / >= 8.35): Fmax the same.
Decided (the author, 2026-12-22): one CLUT word.

## Trial: a formal data property (scratch, variant H, `/tmp/claude-1000/s/478467657557/scratchpad/fdata/`)

`fdata.v`, a harness around clut_dma: a free request (NO_MAP, horizontal, one row, w 1..8, depth 4 or 8,
RGB565/444/666, free FB_START word-aligned, free CLUT 512-aligned), written by the register port, then START;
free rd_ack and byte_ready. Memory: the word at a free address A is a free word D; any other read any word.
A free pixel I < w; its index taken from the bitmap word at its address when read (assumed the same on a
second read); A assumed the CLUT word of that index. Asserted: the bytes of pixel I in the output (counted)
are those of its colour in D (half by index bit 0), by the byte formats, from the spec, not from the RTL.
`fdata.sby` (smtbmc yices, slow: step 19 after 2 min), `fdata2.sby` (abc bmc3, depth 70).

- Covers: the check reached at 4 and 8 bpp in each format (step 12, 13); the last byte of pixel 7 of 8 in
  RGB666 at step 34: depth 70 leaves 36 steps of wait states and SPI.
- Mutations, each a FAIL within seconds (abc bmc3): the RGB666 red expansion (bits 14:12 for 15:13); the half
  of the 8 bpp word (sr[25] for sr[24]); the 4 bpp nibble (sr[29] for sr[28]); the RGB444 nibbles swapped.
- Free timing (free rd_ack and byte_ready): the time per step doubles: abc bmc3 reached step 23 in 8.5 min, smtbmc
  yices step 21 in 17 min, no failure; stopped. Not usable to the depth of 8 pixels.
- Fixed timing (`-define FIXED`: rd_ack = rd_req, byte_ready = 1; `fixed/f.sby`): abc bmc3 depth 40 PASS in 29 s;
  the four mutations each FAIL within 5 s. smtbmc yices: step 35 after 5 min.
- So: the data property with fixed timing (the timing is the port properties' job), abc bmc3, depth 40, in
  `make formal`; one wait state or a slower SPI only for a shallower request, or in nightly.sh.
Decided (the author, 2026-12-22): the data property dropped for the moment; remind the author once the 4 and 8 bpp
work has landed. The trial harness: `/tmp/claude-1000/s/478467657557/scratchpad/fdata/fixed/` (scratch: may be lost;
the recipe above).

## The interface proposal (stage 0)

The engine of variant H (`build/bpp48-scratch/var/clut_dma_H.v`, git-ignored, not committed; the scratch
testbench `build/bpp48-scratch/tb/`, `wt-48.diff`; the harnesses and tools beside it): the prototype's architecture, the decisions from small
counters, 25-bit adds. Every build has 1, 2, 4 and 8 bpp.

### Parameters

- `CACHE` (default 1): keep the map word and the CLUT word. 0: debug only, as now.
- `VERT` (default 1): the vertical layout of u8g2. 0: CTRL bit 4 reads 0, the layout absent.
- `BPP2` dropped (2 bpp always there). Asked first: the two fabrics instantiate `clut_dma #(.BPP2(1))`
  (`fpga/tang_nano_20k_arm/rtl/clut_fabric.v`, `fpga/tang_nano_20k_riscv/rtl/clut_fabric_ahb.v`): the parameter
  removed there, nothing else in the fabrics changes. Also follows: `tb/tb_clut_dma.v` (parameter BPP2), the
  Makefile (`test-bpp2`, `test-lvgl`, `measure`'s sim_bpp2, `lint`, `SIZE_CONFIGS`), `formal/clut_dma.sby` (the
  `*_b2`, `*_lvgl` tasks, `chparam -set BPP2`), `nightly.sh` (`test-bpp2`, `formal-bpp2`), `fpga/size/clut_dma_stub.v`,
  `fpga/tb/tb_frame.v`, `rtl/README.md`, and the READMEs that name the parameter. The CTRL bit name BPP2 in the
  firmware (`hw.h`) stays as a name of DEPTH = 1, or is renamed: the author's call.
- A user of 1 bpp only now pays for all depths: 5,371 -> 6,382 GE (+19 %); Gowin 649 -> 831 LUT.

### Registers (the same 8; the changes)

- CTRL bits 7:6 DEPTH (bit 6 was BPP2): 0 1 bpp, 1 2 bpp, 2 4 bpp, 3 8 bpp. Every value written now keeps its
  meaning. With VERT (bit 4) set, DEPTH is 0 (written and read back). Readback `{ DEPTH, NO_MAP, VERT, IRQ_EN,
  FORMAT, 0 }`.
- At 4 and 8 bpp: a pixel a plain CLUT index, no tile map: MAP_START, MAP_NIBBLE and NO_MAP not used, MAP_START
  unchanged at the end. FORMAT RGB565, RGB444, RGB666, as at 1 and 2 bpp.
- FB_START at 4 and 8 bpp: bits 1:0 ignored (the first pixel on a whole word, as minimal-ui proposes); the first
  pixel of a byte at 4 bpp in the high nibble. LINE_STRIDE a multiple of 4 at 4 and 8 bpp.
- CLUT: the word address `{ CLUT[31:6], 6'b0 } | (ci[7:1] << 2)`, halfword ci[0]; ci = { idx, pixel } at 1 bpp,
  { idx, code } at 2 bpp, the pixel at 4 and 8 bpp. The CLUT aligned to its size rounded up to a power of two, at
  least 64 bytes (2 bpp: 128). 2 bpp: CLUT bit 6 now used; the same bytes for a 128-aligned CLUT, as every 2 bpp
  CLUT in clut-dma and minimal-ui. Up to 256 entries at 8 bpp.
- SIZE, LINE_STRIDE, STATUS: as now. RGB444: W even, as now.

### Errors and the address width

- A read error: the word taken as 0, no reads after the first, ERR at the end (not DONE), the full byte count; the
  registers at the end as after DONE. (Today: the request stops.)
- FB_START and MAP_START advance by 24-bit adds (map 25 nibble bits), bits 31:24 passed through: a bitmap or map
  buffer does not cross a 16 MiB boundary. If a sum that is taken (a read address, FB_START or MAP_START at a row
  end) carries past bit 23: ERR at the end, the full byte count, the reads go on at the wrapped addresses. A carry
  of MAP_START counts only when the map is used (not with NO_MAP, not at 4 and 8 bpp).
  Fixed in H after the advisor's review: with NO_MAP at 1 and 2 bpp, MAP_START steps but is not read; H raised ERR
  on its carry. Now `grp_end && !dx && !no_map && map_c`. Directed case added (1 bpp, NO_MAP, MAP_START 0x20FFFFFC,
  16 rows): DONE with the fix, ERR without.

### Reads and the bus budget

- 1 and 2 bpp: the same reads as now (`make test` checks the counts of ref.c).
- 4 bpp: a bitmap word every 8 pixels and a CLUT word when the pixel's word differs from the kept one: 0.168 reads
  a pixel on minimal-ui's vectors, 1.125 at worst in wide rows (every pixel another CLUT word), 2 at W = 1.
- 8 bpp: a bitmap word every 4 pixels: 0.293 a pixel on the vectors, 1.25 at worst in wide rows, 2 at W = 1.
- Width sweep (`tools/worstw.py`, W 1..17, RGB444 even, 8 rows, random indices, 4 and 8 bpp, 84 requests): the
  same bytes as the Python model; no gap at +spi=16 ws 8 and ws random; at +spi=8 ws 8 2,362 cycles (2.1 %).
- No gap on the SPI at half the system clock (`+spi=16`) up to 8 wait states, every depth and format, the worst
  case included; beyond, reported: 1 bpp whole screens 0.13 % at 32 wait states, vertical and 2 bpp 0.6 % at 24,
  the 4/8 bpp worst case 0.3 % at 16 (tables above).

### Cost (all depths, CACHE 1)

| | Yosys GE (FF) | Gowin LUT ALU FF BSRAM |
|---|---|---|
| today, 1 + 2 bpp, VERT 1 | 6,436 (491) | 769 84 466 0 |
| proposed, VERT 1 | 6,382 (425) | 831 73 399 0 |
| today, 1 + 2 bpp, VERT 0 | 6,146 (481) | |
| proposed, VERT 0 | 6,113 (419) | 766 73 393 0 |
| proposed, CACHE 0, VERT 1 / 0 | 6,117 (392) / 5,850 (386) | |

So 4 and 8 bpp for about the gates of today's 1 + 2 bpp: Yosys 0.8 % fewer, Gowin 62 LUTs more, 11 ALUs and 67
flip-flops fewer.

### Fmax

- Cortex-M1 build at 54 MHz: the design meets it; clut_dma's worst path 10.2 to 11.4 ns (slack 7.10 / 7.80 / 8.35
  ns, three placements), about 90 MHz; today 15.3 to 17.5 ns. Without VERT the worst path into clut_dma comes from
  the M1's APB bridge (slack 8.05 ns).
- GoRV32 build at 24 MHz (`tools/gwfull_rv.sh`, the generated core copied in): the design 29.1 MHz (today 27.3),
  clut_dma's worst path slack 28.6 ns (today 24.1). Whole design 7,749 LUT, 804 ALU, 3,738 FF, 37 BSRAM (today
  7,631, 815, 3,804, 37).

### Differences from minimal-ui's proposal (docs/clut-dma-4-8bpp.md)

Taken as proposed: DEPTH in CTRL 7:6; the bytes of `expand_index()`; FB_START on a whole word; LINE_STRIDE a
multiple of 4; the CLUT by OR, aligned to its size rounded up, at least 64; no map at 4 and 8 bpp; the vector format
(0x28, 0x29, 0x38, 0x39).

Different or added:
1. The OR at 2 bpp too: CLUT bit 6 used (the same bytes at 128 alignment).
2. RGB666 at 4 and 8 bpp as well (the serializer knows only FORMAT).
3. Any width W (minimal-ui: even), RGB444 W even as now; up to 256 CLUT entries. W 1..17 tested (the sweep);
   ref.c at 4 and 8 bpp in stage 1.
4. A read error: word 0, ERR at the end, the full byte count; the 16 MiB rule with ERR. minimal-ui's `flush()`
   ends at ERR as at DONE; minimal-ui reads ERR, as now.
5. The alignment of minimal-ui's CLUTs: > 256 bytes 512, > 128 256, > 64 128, else 64 (the patch and prompt
   for minimal-ui: `~/src/clut-dma/minimal-ui-clut-align.patch`, `minimal-ui-clut-align-prompt.md`; done by the
   author, tests running).
6. One CLUT word kept (two measured: 11 to 20 % fewer reads, 120 GE; not worth it).

### Not in this proposal

The formal data property (dropped for now, reminder after landing). clut-dma.md: changes listed for its own
session (CTRL DEPTH, 4.1 the CLUT address at 2 bpp, 4.3 ERR, 4.5 the latency above 8 wait states, the variants
15, 25, 26, the 16 MiB rule).

### Tests of the fixed H (before the proposal)

All test sets (test, nocache, bpp2 with BPP2 and with all depths, lvgl with all depths and VERT=0, ahb), minimal-ui's
85 vector batches; the 4 and 8 bpp vectors (batches 0..3), 1/2 bpp batches 0..3 and the width sweep with CACHE=0
and with VERT=0: 26 of 26 the same bytes, no gap at +spi=16 ws 8; the directed overflow test as expected.

Stop: no committed RTL before the author's word.

## Stage 1 committed: 76776f2 tb/ref.c: 4 and 8 bpp (2026-12-22)

Modes bpp48, lvgl48, measure48; the nine other modes byte for byte the same files as b2d7706. Cross-check against
variant H (scratch tb): bpp48 711 tests (CACHE 1 with read counts, CACHE 0), lvgl48 582 (VERT 0), measure48 6:
0 errors, the same bytes. Not pushed.

## Stage 2: RTL and testbench (2026-12-22, not yet committed)

`rtl/clut_dma.v` from prototype H, with these differences:
- parameters CACHE and VERT only; `d1/d4/d8 = depth == 1/2/3`, `dx = depth[1]`; CTRL write
  `depth <= (VERT && wdata[4]) ? 0 : wdata[7:6]`.
- `fb_off` 24 bits and `map_stride` 25 bits (lint: unused high bits).
- CACHE = 0: the bitmap word every tile (`need_fb` with `!CACHE`), the skip from `fbyte`; the old CACHE = 0 read
  formula holds again at 1 and 2 bpp; at 4 and 8 bpp: bitmap words of each tile (8 bpp: 2, 1 for a last tile of 4
  pixels or fewer) + w, per row.
- new header comment; no FORMAL block (stage 3).

Results on the stage 2 tree:
- lint, 4 configurations: clean.
- make test 258/0, test-nocache 258/0, test-bpp48 711/0 (CACHE 1 and 0, read counts), test-lvgl 582/0, ahb 259/0,
  fabric 5/0.
- make size: CACHE=1 425 FF, 2,204 gates, 6,350 GE; CACHE=0 390, 2,148, 5,984; VERT=0 419, 2,095, 6,116.
- fw sim-mui2bpp: clut_dma sends the same bytes as the cpu. ARM `make sim` set (nightly line): rc 0.
- overflow test (`scratchpad/stage2/ovf/tb_ovf.v`) CACHE 1 and 0: output identical to H; the one "error" is the
  testbench counting the reads of "again from the wrapped FB_START" (starts in the wrapped region), as with H.
- read error injected at every read (`scratchpad/stage2/rderr/tb_rderr.v`), 1 bpp map / NO_MAP, 2 bpp, 4, 8 bpp,
  vertical, against a run with words 0 from the same read: CACHE=1 777 cases, CACHE=0 972, 0 errors (map, clut,
  clut1, fb states all hit). Checks: full byte count, ERR not DONE, no read after the error, same bytes.
- make formal: all PASS, clut_dma tasks vacuous (no FORMAL block).
- nightly 20261222-1631 on b2d7706: all PASS, done 18:50.
- ARM fw sim, 10 tests (nightly set), spi.txt against b2d7706 (nightly snapshot): same bytes in all 10.
- make measure, 90 runs (measure narrow vmeasure bmeasure measure48 x spi 8/16/32 x ws 0..16): 0 errors, same bytes. measure48 (561,600 bytes, 280,281 reads): no underrun at spi 16 up to ws 8 (ws 16: 17,389 cycles, max gap 4); spi 8 from ws 8; spi 32 none.
- Stage 2 committed: ed11fb5 (with tb/tb_ovf.v, make ovf, nightly job ovf).

## Stage 3: formal (2026-12-22)

New FORMAL block: the assumptions and port/bus/irq properties of the old block; rd_req == (read state && !err_seen);
read addresses equal to the walk (map_sum, fb_sum, vertical word wcnt, caddr(tag) at 4/8 bpp and with CACHE at 1/2
bpp); clut reads inside the table per depth; c, p, skip, fbyte ranges; 1/2 bpp with CACHE the kept entry is the
tile's (tag == tile_idx, clut_valid); handoff: phase range per format, rgb444 (phase != 0) == p[0] ^ hs_valid, a
color in the middle of its bytes still in hs; idle: all sent, phase 0, p 0. Covers: 1 bpp as before; DEPTH_COVER
(2/4/8 bpp, each format, 4/8 bpp with 3 clut reads); vertical; ERR from a read error and from an overflow.
- prove, prove0, prove_lvgl: PASS, 12 to 20 s each (depth 20, k-induction).
- 13 mutations (no read stop after an error, caddr without the OR, 8 bpp second word early, rgb444 take, DONE before
  drained, last pixel, skip, vertical second word, fbyte step at 2 bpp, clut word 1 address, tag, irq, handoff
  release): all caught by prove (CACHE 1). One equivalent mutation (last_tile written out) passes, as expected.
- cover 193 s, cover0 314 s, cover_depth 578 s, cover_depth0 1639 s, cover_lvgl 559 s, cover_vert 996 s,
  cover_vert0 1382 s: all PASS, every cover reached.
- make formal: 16 tasks PASS, 6 min 13 s.

Stage 3 committed: 79e13b1

## Stage 4: synthesis

Gowin V1.9.12.04, sources at 79e13b1 (rtl/clut_dma.v unchanged since), `make clean` then `make`, twice: the
second build gives the same numbers. Timing met in both, TNS 0.

| build | logic (LUT, ALU) | FF | BSRAM | hclk | Fmax | before (b2d7706) |
|---|---|---|---|---|---|---|
| tang_nano_20k_arm, clut_m1.fs | 6,479 (6,204, 275) | 2,899 | 40 | 54 MHz | 57.97 MHz | 6,426 (6,140, 286), 2,966 FF, 57.42 MHz |
| tang_nano_20k_riscv_fbmem, clut_rvf.fs | 8,356 (7,552, 804) | 3,694 | 45 | 24 MHz | 30.50 MHz | 8,285 (7,470, 815), 3,761 FF, 31.63 MHz |

md5 clut_m1.fs f5ceb5c210b948f500a75c50ac1a2908, clut_rvf.fs ed846267c444d41e04b8d3f5e034d1ca.

clut_dma's worst paths (a copy of each build with `report_timing -mod_ins {fabric/dma}` in the sdc,
scratch `stage4/dmapath.sh`):
- ARM: slack 7.12 ns at 54 MHz, 11.4 ns, about 88 MHz: depth -> px_word -> compare with tag (px_hit) -> sr.
  Before: 15.3 ns, slack 3.2 ns. The design's worst path is in the Cortex-M1 (slack 1.27 ns, was 1.1).
- GoRV32 fbmem: slack 27.8 ns at 24 MHz, from the GoRV32 APB bridge into dma/done.

`size.sh`: clut_dma 833 LUT, 73 ALU, 399 FF, 0 BSRAM (was 769, 84, 466): 17 % of the processor's logic and
flip-flops. Processor alone 5,216 / 174 / 2,374 / 32; spi_lcd, fbmem and glue 155 / 28 / 126 / 8.

Docs: rtl/README.md size and timing lines updated. fpga/tang_nano_20k_riscv_fbmem/README.md (8,711 logic,
31.6 MHz) within 5 %: kept. Not changed: fpga/tang_nano_20k_riscv/README.md:23 (parameter BPP2, not part of
this work), GETTING_STARTED.md:108 and the firmware's "CTRL BPP2" names (the author's), clut-dma.md:400
(769 LUTs; its own session).

Stage 4 committed: d6b9c45

## Stage 5: the board, Cortex-M1 (2026-12-22/23)

Bitstream `clut_m1.fs` of stage 4 (md5 f5ceb5c2...), into the sram with `make load`; the flash not written.
Checked over SWD: CTRL written 0xC0 reads 0xC0 (DEPTH 3), 0x50 reads 0x10 (VERT forces DEPTH 0).

New: `fw/vec.c` (`make vec.elf`, 972 bytes) and `fw/vec.py` (pack, screen, sim, run), section "Test vectors
on the board" in `fpga/tang_nano_20k_arm/README.md`.

Recipe (scratch `stage5/`):
- sources: `build/ref` (1 bpp, 258), `build/ref bpp48` (711); minimal-ui's vectors, `cargo run -q -p
  minimal-ui-demo --features clut-dma --example rtl_requests -- DIR` (bpp4, bpp8 all batches; 2 bpp batch00..03)
- `python3 vec.py pack OUT SRC...`; `screen OUT SRC 0x29` / `0x39` (a 240 x 8 request 30 times)
- `python3 vec.py sim OUT`: all 505 groups through build/sim, 0 differ (the packing checked)
- `python3 vec.py run OUT`: each group loaded and verified, captured (100 MHz), compared

| set | groups | requests | the same bytes | DONE |
|---|---|---|---|---|
| ref 1 bpp | 66 | 258 | 258 | 258 |
| ref bpp48 | 167 | 708 of 711 | 708 | 708 |
| minimal-ui 4 and 8 bpp | 258 | 1,840 | 1,840 | 1,840 |
| minimal-ui 2 bpp, batch00..03 | 12 | 260 | 260 | 260 |
| screen 4 bpp, screen 8 bpp | 1 + 1 | 30 + 30 | 60 | 60 |

- Skipped: ref bpp48 lines 292, 337, 382 (2 bpp, 240 x 240, 14,400 bytes of bitmap; fbmem 16 KiB with the table).
- SPI busy: longest gap between two bytes 4 ns (under a sample) in every capture; START to DONE 11 to 31 hclk
  cycles over 16 a byte (the start and the drain), at every depth and format.
- A whole screen 240 x 240 RGB444, 30 requests of 8 rows: 25.95 ms on the wire at 4 and at 8 bpp (first CASET to
  the end of the last pixel), the pixels alone 25.6 ms, START..DONE summed 25.61 ms. Without the drawing; the
  software baseline (minimal-ui, drawing included) 72.5 and 72.0 ms; 2 bpp by clut_dma with drawing 29.3 ms.
- On the way: a request of width or height 0 sends RAMWR without data; the decoder prints it without a colon;
  vec.py fixed. The image of the screen rebuilt from the captures (`fpga/tb/st7789.py`): as the panel showed.

## Where the work stands, for minimal-ui (2026-12-23)

Commits on bpp48 (not pushed): 76776f2 ref.c, ed11fb5 RTL and testbench, 79e13b1 formal, d6b9c45 synthesis,
08efb9d board test. Both bitstreams built from the RTL of ed11fb5 (unchanged since, the FORMAL block aside).

- Registers: CTRL bits 7:6 DEPTH (0 1 bpp, 1 2 bpp, 2 4 bpp, 3 8 bpp); NO_MAP implicit at 4 and 8 bpp; VERT forces
  DEPTH 0. STATUS bit 2 ERR: a read error (the word taken as 0, no reads after it, the
  full byte count sent) or an address overflow (the 16 MiB rule: a request's bitmap and map inside the 16 MiB of
  their start, bits 31:24 pass through). Others as before.
- Alignment: CLUT aligned to its size rounded up to a power of two, at least 64 bytes (4 bpp 64, 8 bpp 512, 1 bpp
  64, 2 bpp 128); CLUT address = base OR word. 4 and 8 bpp bitmap word aligned; LINE_STRIDE as proposed.
- The CLUT: halfwords, little endian, index bit 0 selects the halfword; 16 colors at 4 bpp, up to 256 at 8 bpp.
- Format values of the testbench: bits 5:4 the depth, as proposed (0x28, 0x29, 0x38, 0x39).
- Bitstreams: tang_nano_20k_arm clut_m1.fs (md5 f5ceb5c210b948f500a75c50ac1a2908), tang_nano_20k_riscv_fbmem
  clut_rvf.fs (md5 ed846267c444d41e04b8d3f5e034d1ca), sources at d6b9c45.
- Resources: ARM 6,479 logic, 2,899 FF, 40 BSRAM, 57.97 MHz at 54; clut_dma 833 LUT, 73 ALU, 399 FF; RISC-V fbmem
  8,356 logic, 3,694 FF, 45 BSRAM, 30.50 MHz at 24.
- Times: a whole screen at 4 or 8 bpp, 25.95 ms on the wire (Cortex-M1, SPI 27 MHz), without the drawing;
  58.3 ms on the GoRV32 with fbmem (SPI 12 MHz).

Open:
- The GoRV32 with fbmem: vec.c ported and run (below), committed edb08f1.
- `fpga/tang_nano_20k_riscv/README.md:23` (parameter BPP2): the author's call; that build not part of this work.
- Names: `DMA_BPP2` in hw.h, "CTRL BPP2" in the firmware and GETTING_STARTED.md:108: the author's.
- clut-dma.md, its own session: CTRL DEPTH, 4.1 the CLUT address at 2 bpp, 4.3 ERR, 4.5 the latency above 8
  wait states, variants 15, 25, 26, the 16 MiB rule, 769 LUTs.
- The formal data property: reminder after landing.

Stage 5 committed: 08efb9d

## GoRV32 port of the board test (after 08efb9d)

New `fpga/tang_nano_20k_riscv_fbmem/fw/` (hw.h, rv.ld, Makefile, .gitignore): builds `../../tang_nano_20k_arm/fw/vec.c`
for the GoRV32 with fbmem, `-include hw.h` (vec.c's own `#include "hw.h"` would find the ARM one). vec.elf 660 bytes.
vec.c: cycle counter per CPU (mcycle, SysTick), VEC_MAX 42 -> 32 (stack above the table on the GoRV32; largest packed
group has 30). vec.py: `run --rv` (fbmem 0xE8000000, rv.cfg, SPI 12 MHz, halt around each memory access).
Cortex-M1 recheck after the last vec.c and vec.py change (ARM bitstream reloaded): screen4 30, mui2 260, 0 differ.

GoRV32, clut_rvf.fs (md5 ed846267c444d41e04b8d3f5e034d1ca) in sram, 24 MHz, SPI 12 MHz, the same packed groups:
ref1 258, bpp48 708, mui48 1,840, mui2 260, screen4 30, screen8 30: all the same bytes, STATUS DONE.
Longest gap 3-4 ns; START..DONE minus 16 x bytes 0..14 cycles (Cortex-M1 11..31).
Whole screen 4 and 8 bpp: 58.3 ms on the wire (first CASET to the end of the last pixel), pixels alone 57.6 ms,
START..DONE summed 57.60 ms.

GoRV32 port committed: edb08f1

## After edb08f1: tb timeout, BPP2 names, numbers measured again (2026-12-23)

- Nightly 20261223-0215 (08efb9d): all PASS but measure: measure48 spi 8 ws 32 "output differs", a tb timeout
  (limit 40 cycles a pixel; 8 bpp at 32 wait states needs more), the bytes before it the same. tb limit now adds
  2*(ws+2) a pixel. Rerun: spi 8 ws 32 6 tests 0 errors, output same, underrun 5,633,541 of 10,126,229 cycles,
  max gap 56. make test PASS (258 tests).
- BPP2 names: DMA_DEPTH(d) in both hw.h, FMT_2BPP, comments and docs; values unchanged (0x40, 16). Both fw build,
  sim-mui2bpp same bytes, mui2bpp on both boards with clut_dma.
- RISC-V build (tang_nano_20k_riscv) rebuilt: logic 8,969, Fmax 28.2 MHz (was 8,972, 26.6 with BPP2).
  clut_rv.fs md5 27677d873e2ec6e4b7ad8dd847e2cfe5. make size unchanged (425 FF); rtl/README "409" -> 425.
- Demos measured again. Cortex-M1: solder full screen 57.8/57.8 (was 57.9/58.0), software stack 752; ClutClock
  136/90/43, stars 4.9/18.7 and 23 fps 29.9/43.4, gauge 30.6-32.3 fps CPU 3.4-8.6 %; menu 40.0 ms (39.5), software
  102.8 (102.3), focus 13.3 (13.1), checkbox 8.7, baud 10.8 (10.9), text 24,592/24,540 (23,572/23,504).
  GoRV32: solder the same except software color 241.1 (244.8); menu 89.7 (85.5), software 172.3 (169.6), focus 26.7
  (24.9), checkbox 15.4, baud 20.1, program 28,604/28,336 (27,300/26,988); gauge 13.9-14.3 fps, CPU 3.5-6.2 %.
- Not measured again: mui_2bpp README RAM table (stack fill), README.md top (frozen; RISC-V focus "25 ms", now 26.7).
- The FPGA holds clut_rv.fs (RISC-V build).

Committed: 5768bf2 (tb timeout), 65a5b34 (BPP2 names, numbers measured again)

## Formal data property; demos on the fbmem build (2026-12-23)

- formal/data.v, data.sby: the trial harness (variant H) on the committed RTL; clut_dma.v read without FORMAL
  (read -sv), CLUT aligned 64 at 4 bpp, 512 at 8 bpp. Tasks bmc (abc bmc3, depth 40), bmc0 (CACHE 0), cover
  (smtbmc yices): all PASS, about 10 s; 8 covers reached (step 12 to 34). Mutations, each FAIL within seconds:
  RGB666 red (15:13 -> 14:12), 8 bpp halfword (sr[24] -> sr[25]), 4 bpp nibble (sr[28] -> sr[29]), 8 bpp CLUT
  word (sr[31:25] -> sr[30:24]), RGB444 nibbles swapped. In make formal; rtl/README.
- fbmem demos: fw/Makefile includes ../../tang_nano_20k_riscv/fw/Makefile (RVFW ?= . there for start.S, main.c);
  -include hw.h (the riscv hw.h with clut_dma on the APB, __ASSEMBLER__ guard for start.S, FBMEM_FIXED for vec.c);
  rv.ld: data, bss, stack in fbmem, at least 1 KiB stack. _code_bytes symbol in both rv.ld for mui2bpp.c's about
  form (riscv 25,600 as before; fbmem text+data). All fw, solder, async, mui2bpp, vec build for both.
  Board (clut_rvf.fs): fw test 16.0 cycles a byte; solder COLOR PAGE_ROWS=35 115.2 ms (riscv 109.9); mui2bpp
  89.5 ms (89.7), focus 26.5 (26.7); clutclock draw and send 85 ms; stars run; async 14 fps, CPU 5-6.3 %.
  vec.elf loaded bytes the same. nightly job fw-rvf. riscv mui2bpp program 28,336 -> 28,300 (code of CODE_BYTES).
- The FPGA holds clut_rvf.fs.

Committed: c6e2fe5 (formal data property), 77184be (RISC-V firmware on the fbmem build)

## README top, mui_2bpp RAM table, GoRV32 Fmax (2026-12-23)

- RAM of the menu (stackmeas.sh in scratch: openocd fills _ebss.._stack_top with 0xDEADBEEF, fill check 0 wrong,
  make demo-menu STATS=1 to its end, halt, the deepest word changed). RISC-V build: clut_dma stack 520 (twice;
  was 648), CPU 772; text+data 26,068 / 26,328. Cortex-M1: 656 / 720; 25,028 / 25,084. Other variables 282 / 196
  as before. mui_2bpp make size 24,070 (24,082).
- README.md menu line: 3.2 KB RAM (3,300), focus change 27 ms (26.7), full screen 90 ms (89.7).
- GoRV32 alone: scratch rebuild of tang_nano_20k_riscv with report_timing 3000 paths and set_false_path through
  fabric/pready_Z_s/F and fabric/pslverr_Z_s/F (the APB response of the fabric, combinational into the core):
  worst path 29.8 MHz, inside the IP (apbbrg cmd_fifo -> bmc -> uart1 -> fetchPc -> bmc -> spi_1 spi_addr_r).
  Without the false paths the design Fmax 28.2 MHz runs through the fabric's pready. Docs: 35 -> 30 MHz.
- Not measured: mui_2bpp comparison "code, without fonts 12.2 KB"; README.md "25.5 KB code, 11.5 KB fonts".

Committed: eb6ff19 (menu RAM, GoRV32 30 MHz)

Merged: main fast-forwarded to bpp48 (eb6ff19), local; main ahead of origin/main by 15; not pushed.

- Nightly 20261223-0759 on eb6ff19 (main): all 18 jobs PASS, measure (incl. 8 bpp ws 32), formal (data bmc/bmc0/cover), fw-rvf.
- Measured from mui2bpp.map/nm (RISC-V, default build, 25,536 B text+data): fonts 11,874; library 9,538, driver 158, menu 2,378 (lib+drv+menu 12,074 = 11.8 KiB); board main 930; start and padding 658. All within 5% of the docs; not changed.
- Correction, by the linker map (all 25,520 B of .text): library 9,726, driver 158, menu 2,410 (lib+drv+menu 12,294 = 12.0 KiB), board main 1,274, start.S 78, fonts 11,874. nm missed unsized literals. README.md line 19: 24.9 KB code, 11.6 KB fonts (edited, not committed). RAM table 26,068 is the STATS=1 build (+532).
- Committed: 97dea55 (README.md 24.9/11.6 KB; mui_2bpp code 12.0 KB and how it is measured). main ahead of origin/main by 16; not pushed.
- Deleted minimal-ui-clut-align-prompt.md and .patch (done in minimal-ui). fbmem README logic 8,356 (LUT+ALU) -> 8,782 (report Logic line, as the RISC-V README); not committed. Wrote minimal-ui-clut-dma-align-prompt.md (untracked): both boards, built bitstreams (md5 in it), sigrok as measuring.md, proposal doc + "As built", fbmem stays 16 KiB. Vectors bpp4/bpp8 batch00 through tb without BPP2: 0 errors, same, CACHE 1 and 0.
- Committed: 567cd42 (fbmem README logic 8,782). main ahead of origin/main by 17; not pushed.
- minimal-ui updated by the prompt (clut-engine: 65105f6, 0e84e72, 85a299d, 613894d). Prompt file deleted.
