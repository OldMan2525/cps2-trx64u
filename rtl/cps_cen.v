// The clock enables jtcps2_game takes from its wrapper, all from the one 48.000 MHz machine clock (cfg/mem.yaml `clocks:` of cores/cps2):
//   pxl_cen   8 MHz  (clk48 / 6)  the dot clock of the video timing (jtcps1_timing: hdump 0..511 -> 512 x 262, 59.64 Hz)
//   pxl2_cen 16 MHz  (clk48 / 3)  every pxl_cen coincides with one pxl2_cen
//   cen8      8 MHz  (clk48 / 6)  the QSound Z80 (its 250 Hz interrupt is counted from it: the music's tempo)
// The 68000's 16 MHz phases are made inside the game (jtframe_68kdtack_cen, 1/3 of clk48). Derived from cps_cen.v of OldMan2525/cps1-trx64u.
`timescale 1ns / 1ps
module cps_cen (
    input  wire clk,        // clk48
    input  wire rst,        // rst48
    output wire pxl_cen,
    output wire pxl2_cen,
    output wire cen8
);
    reg [2:0] c = 3'd0;
    always @(posedge clk) c <= (rst || c == 3'd5) ? 3'd0 : c + 3'd1;
    assign pxl_cen  = (c == 3'd0);
    assign pxl2_cen = (c == 3'd0) || (c == 3'd3);
    assign cen8     = (c == 3'd1);
endmodule
