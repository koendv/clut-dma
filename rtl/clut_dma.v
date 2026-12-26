// SPDX-License-Identifier: BSD-2-Clause
// Copyright (c) 2026 Koen De Vleeschauwer
//
// clut_dma: color expansion of a frame buffer of 1, 2, 4 or 8 bits per pixel
// with a color lookup table, in a DMA engine. The deliverable of this
// repository; the FPGA builds in fpga/ validate and demonstrate it. At 1 bpp
// in RGB565 and RGB444 the same output as u8x8_clut_stream_rgb565() and
// u8x8_clut_stream_rgb444() in u8g2 (csrc/u8x8_clut.c), for a frame buffer in
// horizontal or vertical layout.
//
// Memory, little-endian:
//   bitmap  1 bpp, horizontal: a byte is 8 pixels of a pixel row, the
//           leftmost pixel in bit 7. as u8g2_ll_hvline_horizontal_right_lsb
//           in u8g2, the 1-bit buffers of LVGL and Adafruit GFX. no alignment.
//           or vertical (CTRL VERT, 1 bpp only), the tile layout of u8g2: a
//           tile is 8 bytes, byte j the pixel column j, bit r the pixel row r.
//           as u8g2_ll_hvline_vertical_top_lsb. 8-byte aligned.
//           2 bpp: a byte is 4 pixels, the leftmost in bits 7:6; a tile is 2
//           bytes of a pixel row; FB_START bit 0 ignored.
//           4 bpp: a byte is 2 pixels, the leftmost in bits 7:4; a tile is a
//           word of a pixel row. 8 bpp: a byte is a pixel; a tile is 2 words
//           of a pixel row. At 4 and 8 bpp FB_START bits 1:0 are ignored and
//           LINE_STRIDE is a multiple of 4.
//   map     tile clut map, 1 and 2 bpp: 4-bit clut index per 8x8 tile, two
//           per byte, the even tile in the low nibble. the map has as many
//           tiles per tile row as the bitmap. no map at 4 and 8 bpp.
//   CLUT    halfwords, each a color: rgb565, or rgb444 in bits 11:0. The
//           color of the color index ci is the halfword ci of the CLUT, at
//           the word address { CLUT[31:6], 6'b0 } | (ci[7:1] << 2), no adder;
//           ci[0] selects the halfword (bits 31:16 when set). ci is
//             1 bpp  { idx, pixel }: entry idx is a word, the background in
//                    bits 15:0, the foreground in bits 31:16
//             2 bpp  { idx, code }: entry idx is 2 words, the colors of
//                    codes 0..3; the software that fills the clut decides
//                    what they are (e.g. the coverage of an anti-aliased edge)
//             4 bpp  the pixel, 16 colors
//             8 bpp  the pixel, up to 256 colors
//           The CLUT is aligned to its size rounded up to a power of two, at
//           least 64 bytes (CLUT bits 5:0 are ignored and read as 0).
//
// Request: a rectangle of W by H pixels, top left on a tile boundary. The cpu
// writes
//   FB_START     the bitmap address of the first tile: horizontal the byte of
//                the top left pixel, vertical the first byte of the top left
//                tile (bits 2:0 ignored)
//   MAP_START    the byte of the map that holds the entry of the top left
//                tile
//   MAP_NIBBLE   which nibble of that byte: 0 low, 1 high
//                with CTRL NO_MAP, and at 4 and 8 bpp, the map is not read:
//                at 1 and 2 bpp every tile has clut entry 0; MAP_START and
//                MAP_NIBBLE are not used
//   LINE_STRIDE  bitmap bytes from a line to the next: horizontal from a pixel
//                row to the next (TILE_COLS at 1 bpp, 2, 4, 8 * TILE_COLS at
//                2, 4, 8 bpp), vertical from a tile row to the next
//                (8 * TILE_COLS). the map steps LINE_STRIDE (1 bpp),
//                LINE_STRIDE / 2 (2 bpp) or LINE_STRIDE / 8 (vertical)
//                entries per tile row
//   SIZE         W and H in pixels. W = 8 * W[11:3] + W[2:0]: W[11:3] full
//                tiles and a last tile of W[2:0] pixels. for rgb444 W even
// The rectangle is sent pixel row by pixel row; the window of the display is
// set to the rectangle beforehand.
// FB_START and MAP_START advance by adders of 24 bits (the map 25 nibble
// bits); bits 31:24 pass through, so a bitmap or map buffer must not cross a
// 16 MiB boundary. A sum that is used (a read address, FB_START or MAP_START
// at the end of a line) that carries past bit 23 sets ERR at the end of the
// request; the reads go on at the wrapped addresses.
// As in a DMA channel, the engine updates FB_START, MAP_START, MAP_NIBBLE and
// H during the transfer (MAP_START and MAP_NIBBLE not at 4 and 8 bpp); write
// them again for the next request.
//
// Output: a stream of bytes, valid/ready, for a byte-wide peripheral (SPI).
//   rgb565: 2 bytes per pixel, most significant byte first.
//   rgb444: 3 bytes per two pixels, {pixel0, pixel1} most significant byte first.
//   rgb666: 3 bytes per pixel, r, g, b, 8 bits each: the rgb565 clut color
//           widened to 8 bits by replicating the most significant bits.
//           18-bit displays use bits 7:2, 24-bit (rgb888) displays all 8.
// Two stages, working in parallel:
//   fetch:      addresses and memory reads; the bitmap word in a shift
//               register, byte 0 at the top, the pixels leave the top D bits
//               at a time. hands the color of one pixel at a time to the
//               serializer.
//   serializer: the bytes of each color by FORMAT; rgb444 holds a nibble
//               between the two colors of a pair. a 2-byte skid buffer to the
//               peripheral.
// The fetch keeps the last map word, the last bitmap word, and the last clut
// word (1 bpp: the entry; 2 bpp: the 2 words of the entry; 4 and 8 bpp: the
// word of the last pixel). It reads a map word at a word boundary of the map,
// a bitmap word at a word boundary, both also at the first tile of a pixel
// row, and a clut word when the entry, or at 4 and 8 bpp the pixel's word
// (ci[7:1]), changes. Vertical: the 2 bitmap words of every tile in every
// pixel row, keeping bit r of each byte. A change in memory during a transfer
// may take effect only at the next read of that word.
// Parameter CACHE = 0: no kept words. Every tile reads the map word, the clut
// word(s) and the bitmap word(s), at 4 and 8 bpp every pixel its clut word.
// The same output, more reads; to tell a fault in the cache logic from one
// elsewhere.
//
// Parameter VERT = 0: no vertical layout; CTRL VERT is ignored and reads 0.
// For graphics libraries that draw in the horizontal layout (LVGL, Adafruit
// GFX), not u8g2. VERT = 1 (default): both layouts.
// DONE is set when the last byte has left the skid buffer.
// Read error, a read with rd_err: the word is taken as 0 and the engine makes
// no more reads (each later word is 0); the request runs to its end, all
// W x H pixels, then ERR is set instead of DONE.
//
// Register interface, for a bus adapter (APB3, AHB-Lite) outside this module:
//   reg_wr     one cycle: write reg_wdata to the register at reg_addr, in
//              this cycle
//   reg_rd     one cycle: read the register at reg_addr; reg_rdata is valid
//              in the next cycle, and stays until the next reg_rd
//   reg_addr   bits 4:2 of the byte offset below
// No wait states and no errors.
//
// Registers, byte offsets:
//   0x00 CTRL         bit 0 START (write 1),
//                     bits 2:1 FORMAT (0 rgb565, 1 rgb444, 2 rgb666, 3 reserved),
//                     bit 3 IRQ_EN,
//                     bit 4 VERT, bitmap in vertical layout (1 bpp)
//                     bit 5 NO_MAP, no tile map: all tiles clut entry 0
//                     bits 7:6 DEPTH: 0 1 bpp, 1 2 bpp, 2 4 bpp, 3 8 bpp;
//                     with VERT, DEPTH is 0
//   0x04 STATUS       bit 0 BUSY, bit 1 DONE (write 1 to clear),
//                     bit 2 ERR, read error or address overflow (write 1 to clear)
//   0x08 FB_START     bitmap address of the first tile
//   0x0C MAP_START    map byte of the entry of the first tile
//   0x10 CLUT         bits 5:0 are ignored and read as 0
//   0x14 LINE_STRIDE  bits 15:0, bitmap bytes from a line to the next
//   0x18 MAP_NIBBLE   bit 0, the nibble of MAP_START: 0 low, 1 high
//   0x1C SIZE         bits 11:0 W, bits 27:16 H, in pixels
//
// All outputs come from flip-flops.

module clut_dma #(
  parameter CACHE = 1,            // keep the map word, the bitmap word, the clut word(s)
  parameter VERT  = 1             // the vertical layout of u8g2
) (
  input             clk,
  input             rst_n,

  input             reg_wr,
  input             reg_rd,
  input      [4:2]  reg_addr,
  input      [31:0] reg_wdata,
  output reg [31:0] reg_rdata,
  output reg        irq,

  output reg        rd_req,
  output reg [31:0] rd_addr,
  input             rd_ack,
  input      [31:0] rd_data,
  input             rd_err,

  output reg        byte_valid,
  output reg [7:0]  byte_data,
  input             byte_ready
);

  localparam S_IDLE  = 4'd0;
  localparam S_WAIT  = 4'd1;
  localparam S_MAP   = 4'd2;
  localparam S_IDX   = 4'd3;
  localparam S_CLUT  = 4'd4;
  localparam S_CLUT1 = 4'd5;
  localparam S_FB    = 4'd6;
  localparam S_SKIP  = 4'd7;
  localparam S_EMIT  = 4'd8;
  localparam S_NEXT  = 4'd9;
  localparam S_DRAIN = 4'd10;

  localparam F_RGB565 = 2'd0;
  localparam F_RGB444 = 2'd1;
  localparam F_RGB666 = 2'd2;

  // registers
  reg [31:0] fb_start;
  reg [32:0] map_start;
  reg [31:6] clut;
  reg [15:0] line_stride;
  reg [11:0] w, h;
  reg [1:0]  fmt;
  reg        vert, no_map;
  reg [1:0]  depth;
  reg        irq_en, busy, done, err;
  reg        err_seen;    // a read failed: no more reads, words read as 0
  reg        ovf;         // an address went past bit 23: ERR at the end
  reg        rd_ovf;      // the address of this read went past bit 23: ERR at the end

  // fetch
  reg [3:0]  state;
  reg [8:0]  c;
  reg [2:0]  row;
  reg [2:0]  p;           // pixel in the tile
  reg [1:0]  skip;        // bytes to skip at the start of a pixel row
  reg [2:0]  mnib;        // map nibble of the tile in the map word
  reg [1:0]  fbyte;       // bitmap byte of the tile in the bitmap word
  reg [31:0] map_word;
  reg [31:0] sr;          // bitmap: byte 0 in bits 31:24, pixels leave the top
  reg [31:0] w0, w1;      // clut word 0 (4/8 bpp: the kept word), word 1 (2 bpp)
  reg [6:0]  tag;         // the word in w0: 1/2 bpp tile index, 4/8 bpp index[7:1]
  reg        clut_valid;
  reg        wcnt;        // vertical: word of the tile
  reg [3:0]  vacc;        // vertical: bit r of the bytes of word 0

  // color handoff, fetch to serializer
  reg [15:0] hs_color;
  reg        hs_valid;

  // serializer
  reg [1:0]  phase;       // byte of the color (pair)
  reg [3:0]  nib;         // rgb444: low nibble of the first color of a pair

  reg [7:0]  skid_data;
  reg        skid_valid;

  // depth: d1 2 bpp, d4 4 bpp, d8 8 bpp, dx 4 or 8 bpp (no map, a clut word per pixel)
  wire d1 = depth == 2'd1;
  wire d4 = depth == 2'd2;
  wire d8 = depth == 2'd3;
  wire dx = depth[1];

  wire start = reg_wr && reg_addr == 3'd0 && reg_wdata[0];

  // read error: the word as 0; after it each read state completes at once
  wire        rd_state = state == S_MAP || state == S_CLUT || state == S_CLUT1 || state == S_FB;
  wire        ack      = rd_ack || (err_seen && rd_state);
  wire [31:0] rdat     = (rd_err || err_seen) ? 32'd0 : rd_data;

  // the walk
  wire [8:0]  c_next    = c + 9'd1;
  wire        step      = state == S_NEXT;
  wire        part_w    = w[2:0] != 3'd0;
  wire        last_tile = part_w ? (c == w[11:3]) : (c_next == w[11:3]);
  wire        req_end   = step && h == 12'd1 && last_tile;
  wire        row_end   = step && last_tile && !req_end;
  wire        grp_end   = row_end && row == 3'd7;
  wire        fb_line   = vert ? grp_end : row_end;
  wire        half      = p[2] | (p[1] & p[0]);   // 8 bpp: second word of the tile
  wire [31:0] fb_a      = { fb_start[31:3], vert ? 3'b000
                                                 : { fb_start[2], fb_start[1] & !dx, fb_start[0] & !(d1 || dx) } };
  wire [23:0] fb_off    = vert ? { 12'd0, c, 3'b000 }
                        : d8   ? { 12'd0, c, half, 2'b00 }
                        : d4   ? { 13'd0, c, 2'b00 }
                        : d1   ? { 14'd0, c, 1'b0 } : { 15'd0, c };
  wire [24:0] fb_add    = { 1'b0, fb_a[23:0] } + { 1'b0, step ? { 8'd0, line_stride } : fb_off };
  wire [31:0] fb_sum    = { fb_a[31:24], fb_add[23:0] };   // bits 31:24 passed through
  wire        fb_c      = fb_add[24];                       // past bit 23
  wire [24:0] map_stride = vert ? { 12'd0, line_stride[15:3] } : d1 ? { 10'd0, line_stride[15:1] } : { 9'd0, line_stride };
  wire [25:0] map_add   = { 1'b0, map_start[24:0] } + { 1'b0, step ? map_stride : { 16'd0, c } };
  wire [32:0] map_sum   = { map_start[32:25], map_add[24:0] };
  wire        map_c     = map_add[25];

  wire [3:0]  tile_idx  = (no_map || dx) ? 4'd0 : map_word[{ mnib, 2'b00 } +: 4];
  wire [3:0]  rd_idx    = rdat[{ mnib, 2'b00 } +: 4];

  wire        need_map  = !no_map && !dx && (!CACHE || c == 9'd0 || mnib == 3'd0);
  wire        need_fb   = vert || !CACHE || c == 9'd0 || fbyte == 2'd0;
  wire        need_clut = !dx && (!CACHE || !clut_valid || { 3'd0, tile_idx } != tag);

  // clut word address: the base ORed with the word number
  function [31:0] caddr(input [6:0] wd);
    caddr = { clut[31:9], clut[8:6] | wd[6:4], wd[3:0], 2'b00 };
  endfunction
  function [6:0] tword(input [3:0] i);        // 1/2 bpp: word 0 of entry i
    tword = d1 ? { 2'd0, i, 1'b0 } : { 3'd0, i };
  endfunction

  // 4/8 bpp: the word of the pixel at the top, and whether it is kept
  wire [6:0]  px_word = d8 ? sr[31:25] : { 4'd0, sr[31:29] };
  wire        px_hit  = clut_valid && px_word == tag;

  // the color of the pixel at the top
  wire [31:0] wsel   = (d1 && sr[31]) ? w1 : w0;
  wire        hbit   = d8 ? sr[24] : d4 ? sr[28] : d1 ? sr[30] : sr[31];
  wire [15:0] color  = hbit ? wsel[31:16] : wsel[15:0];
  wire [31:0] sr_sh  = d8 ? { sr[23:0], 8'd0 } : d4 ? { sr[27:0], 4'd0 }
                     : d1 ? { sr[29:0], 2'd0 } : { sr[30:0], 1'b0 };
  wire [2:0]  p_next = p + 3'd1;
  wire        last_px = p_next == ((part_w && last_tile) ? w[2:0] : 3'd0);

  // vertical: bit r of each byte of the word just read
  wire [3:0]  rd_nib = { rdat[{ 2'd3, row }], rdat[{ 2'd2, row }],
                         rdat[{ 2'd1, row }], rdat[{ 2'd0, row }] };
  wire [7:0]  vfull  = { rd_nib, vacc };   // leftmost pixel in bit 0

  // serializer
  wire push    = hs_valid && !skid_valid;
  wire take_c  = (fmt == F_RGB565) ? phase[0] : (fmt == F_RGB444) ? phase != 2'd1 : phase == 2'd2;
  wire hs_take = push && take_c;
  wire hs_free = !hs_valid || hs_take;
  wire pop     = byte_valid && byte_ready;
  reg  [7:0] out_byte;
  always @(*) begin
    case (fmt)
      F_RGB444: out_byte = phase == 2'd0 ? hs_color[11:4]
                         : phase == 2'd1 ? { nib, hs_color[11:8] } : hs_color[7:0];
      F_RGB666: out_byte = phase == 2'd0 ? { hs_color[15:11], hs_color[15:13] }
                         : phase == 2'd1 ? { hs_color[10:5], hs_color[10:9] }
                         : { hs_color[4:0], hs_color[4:2] };
      default:  out_byte = phase[0] ? hs_color[7:0] : hs_color[15:8];
    endcase
  end
  wire drained = !hs_valid && !byte_valid && !skid_valid;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      byte_valid <= 0; byte_data <= 0;
      skid_valid <= 0; skid_data <= 0;
    end else if (!byte_valid || pop) begin
      if (skid_valid) begin
        byte_data  <= skid_data;
        byte_valid <= 1;
        skid_valid <= 0;
      end else begin
        byte_data  <= out_byte;
        byte_valid <= push;
      end
    end else if (push) begin
      skid_data  <= out_byte;
      skid_valid <= 1;
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      phase <= 0; nib <= 0;
    end else if (start && !busy)
      phase <= 0;
    else if (push) begin
      if (fmt == F_RGB444 && phase == 2'd0)
        nib <= hs_color[3:0];
      phase <= (fmt == F_RGB565) ? { 1'b0, !phase[0] } : (phase == 2'd2) ? 2'd0 : phase + 2'd1;
    end
  end

  // registers
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fb_start <= 0; map_start <= 0; clut <= 0;
      line_stride <= 0; w <= 0; h <= 0;
      fmt <= 0; vert <= 0; no_map <= 0; depth <= 0; irq_en <= 0;
      reg_rdata <= 0;
      irq <= 0;
    end else begin
      if (reg_wr) begin
        case (reg_addr)
          3'd0: if (!busy) begin
                  fmt    <= reg_wdata[2:1];
                  irq_en <= reg_wdata[3];
                  vert   <= VERT != 0 && reg_wdata[4];
                  no_map <= reg_wdata[5];
                  depth  <= (VERT != 0 && reg_wdata[4]) ? 2'd0 : reg_wdata[7:6];
                end
          3'd2: if (!busy) fb_start <= reg_wdata;
          3'd3: if (!busy) map_start[32:1] <= reg_wdata;
          3'd4: if (!busy) clut <= reg_wdata[31:6];
          3'd5: if (!busy) line_stride <= reg_wdata[15:0];
          3'd6: if (!busy) map_start[0] <= reg_wdata[0];
          3'd7: if (!busy) begin
                  w <= reg_wdata[11:0];
                  h <= reg_wdata[27:16];
                end
          default: ;
        endcase
      end
      if (fb_line) begin
        fb_start <= fb_sum;
      end
      if (grp_end && !dx) begin
        map_start <= map_sum;
      end
      if (row_end || req_end)
        h <= h - 12'd1;
      if (reg_rd) begin
        case (reg_addr)
          3'd0:    reg_rdata <= { 24'd0, depth, no_map, vert, irq_en, fmt, 1'b0 };
          3'd1:    reg_rdata <= { 29'd0, err, done, busy };
          3'd2:    reg_rdata <= fb_start;
          3'd3:    reg_rdata <= map_start[32:1];
          3'd4:    reg_rdata <= { clut, 6'd0 };
          3'd5:    reg_rdata <= { 16'd0, line_stride };
          3'd6:    reg_rdata <= { 31'd0, map_start[0] };
          default: reg_rdata <= { 4'd0, h, 4'd0, w };
        endcase
      end
      irq <= (done | err) & irq_en;
    end
  end

  // fetch
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy <= 0; done <= 0; err <= 0; err_seen <= 0;
      state <= S_IDLE;
      rd_req <= 0; rd_addr <= 0; rd_ovf <= 0; ovf <= 0;
      c <= 0; row <= 0; p <= 0; skip <= 0; mnib <= 0; fbyte <= 0;
      map_word <= 0; sr <= 0; w0 <= 0; w1 <= 0; tag <= 0; clut_valid <= 0;
      wcnt <= 0; vacc <= 0;
      hs_color <= 0; hs_valid <= 0;
    end else begin

      if (reg_wr && reg_addr == 3'd1 && reg_wdata[1])
        done <= 0;
      if (reg_wr && reg_addr == 3'd1 && reg_wdata[2])
        err <= 0;

      if (hs_take)
        hs_valid <= 0;

      case (state)
        S_IDLE:
          if (start) begin
            c          <= 0;
            row        <= 0;
            p          <= 0;
            clut_valid <= 0;
            err_seen   <= 0;
            ovf        <= 0;
            rd_ovf     <= 0;
            busy       <= 1;
            done       <= 0;
            err        <= 0;
            state      <= (w == 0 || h == 0) ? S_DRAIN : S_WAIT;
          end

        // the start of a tile: the map word, the clut word(s), the bitmap word
        S_WAIT: begin
          if (c == 9'd0) begin
            mnib  <= map_start[2:0];
            fbyte <= fb_a[1:0];
          end
          if (need_map) begin
            rd_req  <= 1;
            rd_addr <= { map_sum[32:3], 2'b00 }; rd_ovf <= map_c;
            state   <= S_MAP;
          end else if (need_clut) begin
            tag     <= { 3'd0, tile_idx };
            rd_req  <= 1;
            rd_addr <= caddr(tword(tile_idx)); rd_ovf <= 0;
            state   <= S_CLUT;
          end else if (need_fb) begin
            rd_req  <= 1;
            rd_addr <= { fb_sum[31:2], 2'b00 }; rd_ovf <= fb_c;
            state   <= S_FB;
          end else
            state <= S_EMIT;
          end

        S_MAP:
          if (ack) begin
            if (CACHE) begin
              map_word <= rdat;
              rd_req   <= 0;
              state    <= S_IDX;
            end else begin
              rd_addr  <= caddr(tword(rd_idx)); rd_ovf <= 0;
              state    <= S_CLUT;
            end
          end

        S_IDX:
          if (need_clut) begin
            tag     <= { 3'd0, tile_idx };
            rd_req  <= 1;
            rd_addr <= caddr(tword(tile_idx)); rd_ovf <= 0;
            state   <= S_CLUT;
          end else if (need_fb) begin
            rd_req  <= 1;
            rd_addr <= { fb_sum[31:2], 2'b00 }; rd_ovf <= fb_c;
            state   <= S_FB;
          end else
            state <= S_EMIT;

        // word 0 of the entry (4/8 bpp: the word of the pixel). 2 bpp: then word 1
        S_CLUT:
          if (ack) begin
            w0         <= rdat;
            clut_valid <= 1;
            if (dx) begin
              rd_req <= 0;
              state  <= S_EMIT;
            end else if (d1) begin
              rd_addr <= { rd_addr[31:3], 1'b1, 2'b00 };
              state   <= S_CLUT1;
            end else if (need_fb) begin
              rd_addr <= { fb_sum[31:2], 2'b00 }; rd_ovf <= fb_c;
              state   <= S_FB;
            end else begin
              rd_req  <= 0;
              state   <= S_EMIT;
            end
          end

        S_CLUT1:
          if (ack) begin
            w1 <= rdat;
            if (need_fb) begin
              rd_addr <= { fb_sum[31:2], 2'b00 }; rd_ovf <= fb_c;
              state   <= S_FB;
            end else begin
              rd_req  <= 0;
              state   <= S_EMIT;
            end
          end

        // the bitmap word, byte 0 to the top. vertical: 2 words, bit r of each byte
        S_FB:
          if (ack) begin
            if (vert) begin
              if (wcnt) begin
                wcnt   <= 0;
                rd_req <= 0;
                sr     <= { vfull[0], vfull[1], vfull[2], vfull[3],
                            vfull[4], vfull[5], vfull[6], vfull[7], 24'd0 };
                state  <= S_EMIT;
              end else begin
                vacc    <= rd_nib;
                wcnt    <= 1;
                rd_addr <= { rd_addr[31:3], 1'b1, 2'b00 };
              end
            end else begin
              sr     <= { rdat[7:0], rdat[15:8], rdat[23:16], rdat[31:24] };
              skip   <= fbyte;
              rd_req <= 0;
              state  <= fbyte != 2'd0 ? S_SKIP : S_EMIT;
            end
          end

        // a tile at a byte of the word (the first tile of a pixel row; CACHE = 0 every
        // tile): skip the bytes before it
        S_SKIP:
          begin
            sr   <= { sr[23:0], 8'd0 };
            skip <= skip - 2'd1;
            if (skip == 2'd1)
              state <= S_EMIT;
          end

        // a color per cycle to the serializer. 4/8 bpp: the clut word first if
        // not kept; 8 bpp: the second word of the tile after pixel 3
        S_EMIT:
          if (dx && !px_hit) begin
            tag     <= px_word;
            rd_req  <= 1;
            rd_addr <= caddr(px_word); rd_ovf <= 0;
            state   <= S_CLUT;
          end else if (hs_free) begin
            hs_color <= color;
            hs_valid <= 1;
            sr       <= sr_sh;
            p        <= p_next;
            if (dx && !CACHE)
              clut_valid <= 0;
            if (last_px)
              state <= S_NEXT;
            else if (d8 && p == 3'd3) begin
              rd_req  <= 1;
              rd_addr <= { fb_sum[31:2], 2'b00 }; rd_ovf <= fb_c;
              state   <= S_FB;
            end
          end

        S_NEXT:
          begin
            p <= 0;
            if (req_end)
              state <= S_DRAIN;
            else if (row_end) begin
              c     <= 0;
              row   <= row + 3'd1;
              state <= S_WAIT;
            end else begin
              c     <= c_next;
              mnib  <= mnib + 3'd1;
              fbyte <= fbyte + (d1 ? 2'd2 : dx ? 2'd0 : 2'd1);
              state <= S_WAIT;
            end
          end

        S_DRAIN:
          if (drained) begin
            busy  <= 0;
            done  <= !(err_seen || ovf);
            err   <= err_seen || ovf;
            state <= S_IDLE;
          end

        default:
          state <= S_IDLE;
      endcase

      // read error: no more reads in this request
      if (busy && ((fb_line && fb_c) || (grp_end && !dx && !no_map && map_c) || rd_ovf))
        ovf <= 1;
      if (rd_ack && rd_err)
        err_seen <= 1;
      if ((rd_ack && rd_err) || err_seen)
        rd_req <= 0;
    end
  end

`ifdef FORMAL
  // Formal properties, for SymbiYosys (formal/clut_dma.sby). Assumptions
  // about the inputs, assertions about the outputs and the internal state.

  reg f_past_valid = 0;
  always @(posedge clk)
    f_past_valid <= 1;

  // start in reset
  always @(*)
    if (!f_past_valid)
      assume(!rst_n);

  // out of reset now and in the previous cycle
  reg  f_rst_n_d = 0;
  always @(posedge clk)
    f_rst_n_d <= rst_n;
  wire f_run = f_past_valid && rst_n && f_rst_n_d;

  // memory: rd_ack only during a request, not in two cycles in a row
  always @(*)
    if (rd_ack)
      assume(rd_req);
  always @(posedge clk)
    if (f_past_valid && $past(rd_ack))
      assume(!rd_ack);

  // a request in rgb444 has an even width
  always @(*)
    if (start && reg_wdata[2:1] == F_RGB444)
      assume(!w[0]);

  // memory read port: address stable and word aligned during a request
  always @(posedge clk)
    if (f_run && $past(rd_req && !rd_ack))
      assert(rd_req && $stable(rd_addr));
  always @(*)
    if (rd_req)
      assert(rd_addr[1:0] == 2'b00);

  // byte stream: a byte stays until it is taken
  always @(posedge clk)
    if (f_run && $past(byte_valid && !byte_ready))
      assert(byte_valid && $stable(byte_data));

  // interrupt
  always @(posedge clk)
    if (f_run)
      assert(irq == $past((done || err) && irq_en));

  // fetch: legal states, busy outside S_IDLE; a read in the read states,
  // none after a read error
  wire f_fetch = busy && state != S_DRAIN;
  always @(*)
    if (rst_n) begin
      assert(state <= S_DRAIN);
      assert(busy == (state != S_IDLE));
      assert(!(busy && done));
      assert(!(busy && err));
      assert(!(done && err));
      assert(rd_req == (rd_state && !err_seen));
      // the vertical layout only with the parameter, and at 1 bpp
      assert(VERT || !vert);
      assert(!(vert && depth != 2'd0));
      // no map with NO_MAP and at 4 and 8 bpp; word 1 of the clut entry
      // only at 2 bpp; skip only in the horizontal layout at 1 and 2 bpp
      assert(!(state == S_MAP && (no_map || dx)));
      assert(state != S_CLUT1 || d1);
      assert(state != S_SKIP || (!vert && !dx && skip != 2'd0));
      // 4 and 8 bpp: the bitmap word holds whole tiles; 2 bpp: even bytes
      if (f_fetch && !(state == S_WAIT && c == 9'd0)) begin
        assert(!dx || fbyte == 2'd0);
        assert(!d1 || !fbyte[0]);
      end
    end

  // the walk: the tile in the line, at most the last one, W[11:3] - 1, or
  // W[11:3] with a partial last tile; the pixel in the tile
  always @(*)
    if (rst_n && f_fetch) begin
      assert(w != 0 && h != 0);
      assert(part_w ? c <= w[11:3] : c < w[11:3]);
      if (state == S_WAIT || state == S_MAP || state == S_IDX ||
          state == S_CLUT1 || state == S_SKIP)
        assert(p == 3'd0);
      if (state == S_CLUT)
        assert(dx || p == 3'd0);
      if (state == S_FB)
        assert(p == 3'd0 || (d8 && p == 3'd4));
      if (state == S_NEXT)
        assert(p == ((part_w && last_tile) ? w[2:0] : 3'd0));
      else if (part_w && last_tile)
        assert(p < w[2:0]);
    end
  always @(*)
    if (rst_n && state == S_DRAIN)
      assert(p == 3'd0);

  // read addresses: the map word, the bitmap word of the tile (8 bpp: of the
  // pixel), vertical the word wcnt of the tile; clut reads inside the table
  always @(*)
    if (rst_n && rd_req) begin
      if (state == S_MAP)
        assert(rd_addr == { map_sum[32:3], 2'b00 });
      if (state == S_FB)
        assert(rd_addr == (vert ? { fb_sum[31:3], wcnt, 2'b00 } : { fb_sum[31:2], 2'b00 }));
      if (state == S_CLUT) begin
        if (dx)
          assert(rd_addr == caddr(tag));
        else if (CACHE)
          assert(rd_addr == caddr(tword(tag[3:0])));
        case (depth)
          2'd0: assert(rd_addr[31:6] == clut);
          2'd1: assert(rd_addr[31:7] == clut[31:7] && !rd_addr[2]);
          2'd2: assert(rd_addr[31:5] == { clut, 1'b0 });
          default: assert(rd_addr[31:9] == clut[31:9] && (rd_addr[8:6] & clut[8:6]) == clut[8:6]);
        endcase
      end
      if (state == S_CLUT1)
        assert(rd_addr[31:7] == clut[31:7] && rd_addr[2]);
    end

  // vertical: the word counter only in S_FB
  always @(*)
    if (rst_n && (state != S_FB || !vert))
      assert(!wcnt);

  // 1 and 2 bpp, with cache: from the clut read on, the kept clut entry is
  // that of the tile
  always @(*)
    if (rst_n && CACHE && !dx && (state == S_CLUT1 || state == S_FB || state == S_SKIP ||
                                  state == S_EMIT || state == S_NEXT))
      assert(clut_valid && tag == { 3'd0, tile_idx });
  always @(*)
    if (rst_n && CACHE && !dx && state == S_CLUT)
      assert(tag == { 3'd0, tile_idx });

  // the color handoff, fetch to serializer. the byte of the color: rgb565
  // 0..1, rgb444 and rgb666 0..2; a color in the middle of its bytes is still
  // in the handoff register. rgb444: a pair; the phase is past the first color
  // of a pair when an odd number of colors has been taken, the colors handed
  // in this tile (p, every tile before has an even count) less the one waiting
  always @(*)
    if (rst_n) begin
      assert(phase <= (fmt == F_RGB565 ? 2'd1 : 2'd2));
      if (fmt == F_RGB444) begin
        if (busy)
          assert(!w[0]);
        assert((phase != 2'd0) == (p[0] ^ hs_valid));
        if (phase == 2'd2)
          assert(hs_valid);
      end else if (phase != 2'd0)
        assert(hs_valid);
      if (skid_valid)
        assert(byte_valid);
      // idle: everything sent
      if (state == S_IDLE)
        assert(!hs_valid && !byte_valid && !skid_valid && phase == 2'd0 && p == 3'd0);
    end

  // covers of one layout only, to keep the search short: the requests are
  // horizontal (ROW_COVER) or vertical (VERT_COVER). not in the proofs
`ifdef ROW_COVER
  always @(*)
    if (reg_wr && reg_addr == 3'd0)
      assume(!reg_wdata[4]);
`endif
`ifdef VERT_COVER
  always @(*)
    if (reg_wr && reg_addr == 3'd0)
      assume(reg_wdata[4]);
`endif

  // requests that complete
  reg [1:0]  f_fmt, f_depth;
  reg        f_vert, f_nomap;
  reg [11:0] f_w, f_h;
  reg [3:0]  f_cluts;     // clut reads in the request
  always @(posedge clk)
    if (start && !busy) begin
      f_fmt   <= reg_wdata[2:1];
      f_vert  <= VERT != 0 && reg_wdata[4];
      f_nomap <= reg_wdata[5];
      f_depth <= (VERT != 0 && reg_wdata[4]) ? 2'd0 : reg_wdata[7:6];
      f_w     <= w;
      f_h     <= h;
      f_cluts <= 0;
    end else if (rd_ack && state == S_CLUT && f_cluts != 4'hf)
      f_cluts <= f_cluts + 4'd1;
  always @(posedge clk)
    if (f_run && done && !$past(done)) begin
`ifndef VERT_COVER
`ifndef DEPTH_COVER
      cover(f_depth == 0 && f_fmt == F_RGB565 && f_w[0] && f_h == 2);
      cover(f_depth == 0 && f_fmt == F_RGB444 && f_w == 10 && f_h == 2);
      cover(f_depth == 0 && f_fmt == F_RGB666 && f_w == 3 && f_h == 1);
      cover(f_depth == 0 && f_w == 1 && f_h == 9);    // two tile rows
      cover(f_depth == 0 && f_nomap && f_w == 9 && f_h == 2);   // no map, two tiles
`else
      // 2, 4 and 8 bpp, the long covers (clut_dma.sby cover_depth): two
      // tiles, two tile rows; 4 and 8 bpp, three clut reads in a tile
      cover(f_depth == 1 && f_fmt == F_RGB565 && f_w == 9 && f_h == 2);
      cover(f_depth == 1 && f_fmt == F_RGB444 && f_w == 10 && f_h == 1);
      cover(f_depth == 1 && f_fmt == F_RGB666 && f_w == 3 && f_h == 1);
      cover(f_depth == 1 && f_w == 1 && f_h == 9);
      cover(f_depth == 1 && f_nomap && f_w == 9 && f_h == 1);
      cover(f_depth == 2 && f_fmt == F_RGB565 && f_w == 9 && f_h == 2);
      cover(f_depth == 2 && f_fmt == F_RGB444 && f_w == 10 && f_h == 1);
      cover(f_depth == 2 && f_fmt == F_RGB666 && f_w == 3 && f_h == 1);
      cover(f_depth == 2 && f_w == 5 && f_h == 1 && f_cluts >= 3);
      cover(f_depth == 3 && f_fmt == F_RGB565 && f_w == 9 && f_h == 2);
      cover(f_depth == 3 && f_fmt == F_RGB444 && f_w == 10 && f_h == 1);
      cover(f_depth == 3 && f_fmt == F_RGB666 && f_w == 3 && f_h == 1);
      cover(f_depth == 3 && f_w == 6 && f_h == 1 && f_cluts >= 3);
`endif
`else
      // vertical, the long covers (clut_dma.sby cover_vert): two tiles, two
      // tile rows
      cover(f_vert && f_fmt == F_RGB565 && f_w == 9 && f_h == 2);
      cover(f_vert && f_fmt == F_RGB444 && f_w == 10 && f_h == 1);
      cover(f_vert && f_fmt == F_RGB666 && f_w == 3 && f_h == 1);
      cover(f_vert && f_w == 1 && f_h == 9);
`endif
    end

  // a request that ends with ERR: a read error, an address overflow
  always @(posedge clk)
    if (f_run && err && !$past(err) && f_w != 0 && f_h != 0) begin
      cover(err_seen);
      cover(!err_seen);
    end
`endif

endmodule
