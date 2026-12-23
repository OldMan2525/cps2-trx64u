// S12: stand-in for rtl/cps_clk.v in the full-machine sim: clk48 IS the given clock (the harness drives cpu_clk at 48 MHz), the
// reset synchroniser is cps_clk's.
`timescale 1ns / 1ps
module cps_clk (
    input  wire cpu_clk,
    input  wire ext_rst,
    output wire clk48,
    output wire clk96,
    output wire locked,
    output wire rst48,
    output wire rst96
);
    assign clk48 = cpu_clk;
    assign clk96 = simb_top.clk96;      // the harness's, edge aligned to clk48
    assign locked = 1'b1;
    reg [1:0] s = 2'b11;
    reg [4:0] h = 5'd0;
    reg       r = 1'b1;
    always @(posedge cpu_clk) begin
        if (ext_rst) begin s <= 2'b11; h <= 5'd0; r <= 1'b1; end
        else begin
            s <= {s[0], 1'b0};
            if (!s[1]) begin
                if (h == 5'd31) r <= 1'b0; else h <= h + 5'd1;
            end
        end
    end
    assign rst48 = r;
    assign rst96 = r;
endmodule
