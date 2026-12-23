// SPDX-License-Identifier: GPL-3.0-or-later
// A small direct mapped read cache in distributed RAM for one 8 bit bus of the machine: 2^IB lines of 16 bytes (the ports of cps_line / cps_cache of the CPS-1 core).
// The QSound Z80 runs at 8 MHz from its program ROM: the CPS-1's single line would stall it at every jump. The look-up is combinational (hit = same clock), one fill is pending at a time.
// inval clears the valid bits by a sweep: hold it for 2^IB clocks at least (cps_core holds 1024).
`timescale 1ns / 1ps
module cps_lutc #(
    parameter AW = 19,
    parameter IB = 6,
    parameter SL = 2
) (
    input  wire          clk,
    input  wire          inval,
    input  wire          cs,
    input  wire [AW-1:0] addr,
    output wire [7:0]    dout,
    output wire          ok,
    output wire          rq_v,
    output wire          rq_dem,
    output wire [AW-5:0] rq_line,
    output wire [SL-1:0] rq_slot,
    input  wire          rq_ack,
    input  wire          op_v,
    input  wire [AW-5:0] op_line,
    input  wire [127:0]  op_data
);
    localparam LW = AW - 4;
    localparam TW = LW - IB;
    (* ram_style = "distributed" *) reg [TW:0]  tm [0:(1<<IB)-1];
    (* ram_style = "distributed" *) reg [127:0] dm [0:(1<<IB)-1];
    integer i;
    // synthesis translate_off
    initial for (i = 0; i < (1 << IB); i = i + 1) tm[i] = {(TW+1){1'b0}};
    // synthesis translate_on
    reg [IB-1:0] swp = {IB{1'b0}};
    reg          pend = 1'b0;
    reg [LW-1:0] pl = {LW{1'b0}};
    wire [LW-1:0] line = addr[AW-1:4];
    wire [TW:0]   t = tm[line[IB-1:0]];
    wire [127:0]  d = dm[line[IB-1:0]];
    wire hit = t[TW] && t[TW-1:0] == line[LW-1:IB] && !inval;
    assign ok = cs && hit;
    assign dout = d[{addr[3:0], 3'b000} +: 8];
    assign rq_v = cs && !hit && !pend && !inval;
    assign rq_dem = 1'b1;
    assign rq_line = line;
    assign rq_slot = {SL{1'b0}};
    wire fill = op_v && pend && pl == op_line && !inval;
    wire [IB-1:0] wa = inval ? swp : op_line[IB-1:0];
    always @(posedge clk) begin
        swp <= swp + 1'b1;
        if (inval || fill) tm[wa] <= inval ? {(TW+1){1'b0}} : {1'b1, op_line[LW-1:IB]};
        if (fill) dm[wa] <= op_data;
        if (inval) pend <= 1'b0;
        else if (rq_v && rq_ack) begin pend <= 1'b1; pl <= line; end
        else if (fill) pend <= 1'b0;
    end
endmodule
