// SPDX-License-Identifier: BSD-2-Clause
// Copyright (c) 2026 Koen De Vleeschauwer
//
// directed test of the address overflow of clut_dma: FB_START and MAP_START
// advance by 24-bit adders, bits 31:24 pass through; a sum that is used with a
// carry out of bit 23 sets ERR at the end of the request, the reads go on at
// the wrapped addresses. Buffers at 0x20FFxxxx: ending at 0x21000000 (DONE)
// and crossing it (ERR), in the bitmap, the map, within a row, at 1, 4 and 8
// bpp and in vertical layout. A read at 0x2000xxxx counts as wrapped.
// parameter CACHE (iverilog -P tb_ovf.CACHE=0). make ovf.
module tb_ovf;
  parameter CACHE = 1;
  reg clk = 0, rst_n = 0;
  always #5 clk = !clk;
  reg reg_wr = 0, reg_rd = 0; reg [4:2] reg_addr = 0; reg [31:0] reg_wdata = 0; wire [31:0] reg_rdata;
  wire rd_req; wire [31:0] rd_addr; reg rd_ack = 0; reg [31:0] rd_data = 0;
  wire byte_valid; wire [7:0] byte_data; wire irq;
  clut_dma #(.CACHE(CACHE)) dut (.clk(clk), .rst_n(rst_n), .reg_wr(reg_wr), .reg_rd(reg_rd), .reg_addr(reg_addr),
    .reg_wdata(reg_wdata), .reg_rdata(reg_rdata), .irq(irq), .rd_req(rd_req), .rd_addr(rd_addr), .rd_ack(rd_ack),
    .rd_data(rd_data), .rd_err(1'b0), .byte_valid(byte_valid), .byte_data(byte_data), .byte_ready(1'b1));
  function [31:0] memw(input [31:0] a); memw = { a[15:2], 2'b01, ~a[15:2], 2'b10 } ^ 32'h5a3c_96e1; endfunction
  integer wcnt = 0, nreads = 0, nwrap = 0, nbytes = 0, errors = 0;
  reg [7:0] bytes [0:65535]; reg [7:0] refb [0:65535];
  always @(posedge clk) begin
    rd_ack <= 0;
    if (rd_req && !rd_ack) begin
      if (wcnt == 2) begin
        rd_ack <= 1; rd_data <= memw(rd_addr); wcnt <= 0; nreads = nreads + 1;
        if (rd_addr[31:16] == 16'h2000) nwrap = nwrap + 1;
      end else wcnt <= wcnt + 1;
    end
    if (byte_valid) begin bytes[nbytes] = byte_data; nbytes = nbytes + 1; end
  end
  task wr(input [2:0] a, input [31:0] d); begin @(negedge clk); reg_wr = 1; reg_addr = a; reg_wdata = d; @(negedge clk); reg_wr = 0; end endtask
  task rdr(input [2:0] a, output [31:0] d); begin @(negedge clk); reg_rd = 1; reg_addr = a; @(posedge clk); #1 d = reg_rdata; @(negedge clk); reg_rd = 0; end endtask
  reg [31:0] st, fbr;
  // run: ctrl bits 7:1, registers; wrap_ok: wrapped reads expected without
  // ERR; wfb = 0: FB_START not written; expect err; save = 1 keeps the bytes as
  // the reference, cmp = 1 compares with it
  task run(input [80*8-1:0] name, input [7:0] ctrl, input [31:0] fb, input [31:0] map, input [15:0] stride,
           input [11:0] w, input [11:0] h, input wrap_ok, input wfb, input exp_err, input save, input cmp);
    integer i, nb; begin
      nreads = 0; nwrap = 0; nbytes = 0;
      if (wfb) wr(2, fb);
      wr(3, map); wr(6, 0); wr(4, 32'h0800_0000); wr(5, stride); wr(7, { 4'd0, h, 4'd0, w });
      wr(0, { 24'd0, ctrl[7:1], 1'b1 });
      st = 1; while (st[0]) rdr(1, st);
      repeat (4) @(posedge clk);
      rdr(2, fbr);
      nb = (ctrl[2:1] == 2'd0) ? 2 * w * h : (ctrl[2:1] == 2'd1) ? 3 * w * h / 2 : 3 * w * h;
      if (st[2] !== exp_err || st[1] !== !exp_err || nbytes != nb || (exp_err || wrap_ok ? 0 : nwrap != 0)) begin
        errors = errors + 1; $display("error: %0s", name);
      end
      if (save) for (i = 0; i < nbytes; i = i + 1) refb[i] = bytes[i];
      if (cmp) for (i = 0; i < nbytes; i = i + 1) if (bytes[i] !== refb[i]) begin errors = errors + 1; $display("error: %0s: bytes differ from the reference", name); i = nbytes; end
      $display("%0s: ERR %0d DONE %0d bytes %0d (expected %0d) reads %0d wrapped %0d FB_START end %h",
               name, st[2], st[1], nbytes, nb, nreads, nwrap, fbr);
    end endtask
  initial begin
    repeat (3) @(posedge clk); rst_n = 1;
    // 1 bpp, map, RGB565: 64 x 16 px, 8 bytes a row; bitmap 128 bytes, map 8 bytes
    run("1 bpp reference, far from a boundary", 8'h00, 32'h2010_FF80, 32'h2010_FFF8, 8, 64, 16, 0, 1, 0, 1, 0);
    run("1 bpp, bitmap and map end at 0x21000000", 8'h00, 32'h20FF_FF80, 32'h20FF_FFF8, 8, 64, 16, 0, 1, 0, 0, 1);
    run("1 bpp, bitmap crosses at the last row", 8'h00, 32'h20FF_FF88, 32'h2010_FFF8, 8, 64, 16, 0, 1, 1, 0, 0);
    run("again from the wrapped FB_START, not written", 8'h00, 32'h0, 32'h2010_FFF8, 8, 64, 16, 1, 0, 0, 0, 0);
    run("FB_START written again", 8'h00, 32'h2010_FF80, 32'h2010_FFF8, 8, 64, 16, 0, 1, 0, 0, 1);
    run("1 bpp, map crosses at the second tile row", 8'h00, 32'h2010_FF80, 32'h20FF_FFFC, 8, 64, 16, 0, 1, 1, 0, 0);
    run("1 bpp, within the first row", 8'h00, 32'h20FF_FFFC, 32'h2010_FFF8, 8, 64, 1, 0, 1, 1, 0, 0);
    // 8 bpp (depth 3, NO_MAP): 64 px, 64 bytes a row
    run("8 bpp reference", 8'hE0 | 8'h02, 32'h2010_FFC0, 0, 64, 64, 2, 0, 1, 0, 1, 0);
    run("8 bpp, ends at 0x21000000", 8'hE0 | 8'h02, 32'h20FF_FF80, 0, 64, 64, 2, 0, 1, 0, 0, 0);
    run("8 bpp, crosses within a row", 8'hE0 | 8'h02, 32'h20FF_FFE0, 0, 64, 64, 1, 0, 1, 1, 0, 0);
    // 4 bpp RGB444
    run("4 bpp RGB444, crosses at the second row", 8'hA0 | 8'h02, 32'h20FF_FFE8, 0, 32, 64, 2, 0, 1, 1, 0, 0);
    // vertical (u8g2 tiles): 64 x 16 px, 64 bytes a tile row
    run("vertical reference", 8'h10, 32'h2010_FF80, 32'h2010_FFF8, 64, 64, 16, 0, 1, 0, 1, 0);
    run("vertical, ends at 0x21000000", 8'h10, 32'h20FF_FF80, 32'h20FF_FFF8, 64, 64, 16, 0, 1, 0, 0, 1);
    run("vertical, crosses at the second tile row", 8'h10, 32'h20FF_FFA0, 32'h2010_FFF8, 64, 64, 16, 0, 1, 1, 0, 0);
    // NO_MAP at 1 bpp: MAP_START steps past 0x21000000 but is not read: no ERR
    run("1 bpp NO_MAP, unused MAP_START crosses", 8'h20, 32'h2010_FF80, 32'h20FF_FFFC, 8, 64, 16, 0, 1, 0, 0, 0);
    $display("ovf CACHE=%0d: %0d errors", CACHE, errors);
    $finish;
  end
endmodule
