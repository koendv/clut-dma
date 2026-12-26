// SPDX-License-Identifier: BSD-2-Clause
// Copyright (c) 2026 Koen De Vleeschauwer
//
// data.v: a data property of clut_dma at 4 and 8 bpp (formal/data.sby).
// A free request: NO_MAP, row layout, one pixel row, W 1 to 8, depth 4 or
// 8, RGB565, RGB444 or RGB666, a free FB_START (word aligned) and CLUT
// (aligned to 64 bytes at 4 bpp, 512 at 8 bpp), written by the register
// port, then START. Memory: the word at a free address A is a free word D,
// any other read returns any word. A free pixel I < W; A is the CLUT word
// of its index. Asserted: the bytes of pixel I are those of its color in
// D (the halfword by bit 0 of the index), by the byte formats of
// rtl/README.md, written from the spec, not from the RTL.
// Fixed timing: a read is acknowledged at once, the SPI always ready; the
// timing of the ports is in the FORMAL block of rtl/clut_dma.v.
// clut_dma.v is read without FORMAL: its own assumptions do not apply.

module data (input clk);
  (* anyconst *) reg [31:0] fb, clutb, A, D;
  (* anyconst *) reg [3:0]  w;
  (* anyconst *) reg [2:0]  I;
  (* anyconst *) reg [1:0]  fmt;
  (* anyconst *) reg        d8;           // 8 bpp, else 4 bpp
  (* anyseq *)   reg [31:0] any_data;

  reg rst_n = 0;
  always @(posedge clk)
    rst_n <= 1;

  // the request
  always @(*) begin
    assume(fb[1:0] == 2'b00);
    assume(clutb[5:0] == 6'd0);
    assume(!d8 || clutb[8:6] == 3'd0);
    assume(w >= 1 && w <= 8);
    assume({ 1'b0, I } < w);
    assume(fmt != 2'd3);
    assume(fmt != 2'd1 || !w[0]);         // RGB444: W even
    assume(fb[23:0] < 24'hfffff0);        // no 16 MiB boundary
  end

  // the register writes, then START
  reg [2:0] step = 0;
  reg reg_wr; reg [4:2] reg_addr; reg [31:0] reg_wdata;
  always @(*) begin
    reg_wr = rst_n && step < 4;
    reg_addr = 0;
    reg_wdata = 0;
    case (step)
      0: begin reg_addr = 3'd2; reg_wdata = fb; end                             // FB_START
      1: begin reg_addr = 3'd4; reg_wdata = clutb; end                          // CLUT
      2: begin reg_addr = 3'd7; reg_wdata = { 4'd0, 12'd1, 4'd0, 8'd0, w }; end // SIZE
      3: begin reg_addr = 3'd0;                                                 // CTRL
               reg_wdata = { 24'd0, d8 ? 2'd3 : 2'd2, 1'b1, 1'b0, 1'b0, fmt, 1'b1 }; end
      default: ;
    endcase
  end
  always @(posedge clk)
    if (rst_n && step < 4)
      step <= step + 1;

  // memory and SPI, fixed timing
  wire        rd_req;
  wire [31:0] rd_addr;
  wire        rd_ack = rd_req;
  wire        ready = 1;
  wire [31:0] rd_data = rd_addr == A ? D : any_data;

  wire byte_valid; wire [7:0] byte_data; wire [31:0] reg_rdata; wire irq;
  clut_dma dut (.clk(clk), .rst_n(rst_n), .reg_wr(reg_wr), .reg_rd(1'b0),
    .reg_addr(reg_addr), .reg_wdata(reg_wdata), .reg_rdata(reg_rdata), .irq(irq),
    .rd_req(rd_req), .rd_addr(rd_addr), .rd_ack(rd_ack), .rd_data(rd_data), .rd_err(1'b0),
    .byte_valid(byte_valid), .byte_data(byte_data), .byte_ready(ready));

  // the index of pixel I, from the bitmap word it is in (the same on a
  // second read of that word)
  wire [31:0] paddr = d8 ? fb + I : fb + (I >> 1);
  wire [7:0]  pbyte = rd_data[{ paddr[1:0], 3'b000 } +: 8];
  wire [7:0]  pidx_now = d8 ? pbyte : { 4'd0, I[0] ? pbyte[3:0] : pbyte[7:4] };
  reg  [7:0]  pidx;
  reg         got = 0;
  wire prd = rd_ack && rd_addr == { paddr[31:2], 2'b00 } && step == 4;
  always @(posedge clk)
    if (prd && !got) begin
      got <= 1;
      pidx <= pidx_now;
    end
  always @(*)
    if (prd && got)
      assume(pidx_now == pidx);
  // A is the CLUT word of the pixel: the CLUT address OR the word index
  always @(*)
    if (got)
      assume(A == (clutb | { 23'd0, pidx[7:1], 2'b00 }));

  wire [15:0] c = pidx[0] ? D[31:16] : D[15:0];

  // the bytes out
  reg  [5:0] n = 0;                         // bytes out so far
  always @(posedge clk)
    if (byte_valid && ready)
      n <= n + 1;
  wire [5:0] i3 = { I, 1'b0 } + I;          // 3 I
  wire [5:0] k3 = { I[2:1], 1'b0 } + I[2:1]; // 3 (I / 2)
  always @(*)
    if (rst_n && step == 4 && byte_valid && ready)
      case (fmt)
        2'd0: begin                         // RGB565: 2 bytes
          if (n == { I, 1'b0 })      assert(got && byte_data == c[15:8]);
          if (n == { I, 1'b0 } + 1)  assert(got && byte_data == c[7:0]);
        end
        2'd2: begin                         // RGB666: 3 bytes, the top bits repeated
          if (n == i3)               assert(got && byte_data == { c[15:11], c[15:13] });
          if (n == i3 + 1)           assert(got && byte_data == { c[10:5], c[10:9] });
          if (n == i3 + 2)           assert(got && byte_data == { c[4:0], c[4:2] });
        end
        2'd1: begin                         // RGB444: 3 bytes per 2 pixels
          if (!I[0] && n == k3)      assert(got && byte_data == c[11:4]);
          if (!I[0] && n == k3 + 1)  assert(got && byte_data[7:4] == c[3:0]);
          if (I[0] && n == k3 + 1)   assert(got && byte_data[3:0] == c[11:8]);
          if (I[0] && n == k3 + 2)   assert(got && byte_data == c[7:0]);
        end
        default: ;
      endcase

  // the check reached: the last byte of the pixel, at each depth and format
  wire [5:0] last = fmt == 2'd0 ? { I, 1'b0 } + 1 : fmt == 2'd2 ? i3 + 2 : (I[0] ? k3 + 2 : k3 + 1);
  always @(*)
    if (rst_n && step == 4 && byte_valid && ready && n == last) begin
      cover(d8 && fmt == 2'd0); cover(!d8 && fmt == 2'd0);
      cover(d8 && fmt == 2'd1); cover(!d8 && fmt == 2'd1);
      cover(d8 && fmt == 2'd2); cover(!d8 && fmt == 2'd2);
      cover(d8 && fmt == 2'd2 && w == 8 && I == 7);
      cover(!d8 && fmt == 2'd2 && w == 8 && I == 7);
    end
endmodule
