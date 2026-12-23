// SPDX-License-Identifier: GPL-3.0-or-later
// The QSound DSP's program: the DSP16A has 8 KB of mask ROM (dl-1425.bin of the user's qsound.zip, the "firmware" region of the .rom). After the header replay and before the machine leaves its
// reset, this block copies the region out of the DDR2 (cps_mem's fw bus) into the DSP's program RAM through the game's prom port. `sum` is the 16 bit sum of the bytes: the app compares it with the
// file's, so a DSP that runs something else is seen at the start and not as silence. `go` is a level (the header is in), `done` stays until the next reset.
`timescale 1ns / 1ps
module cps_fw (
    input  wire        clk,
    input  wire        rst,                 // the machine is being held
    input  wire        go,
    output reg         done = 1'b0,
    output reg  [15:0] sum = 16'd0,
    output wire        cs,
    output reg  [12:0] addr = 13'd0,
    input  wire [7:0]  data,
    input  wire        ok,
    output reg  [12:0] prog_addr = 13'd0,
    output reg  [7:0]  prog_data = 8'd0,
    output reg         prog_we = 1'b0
);
    reg [1:0] ph = 2'd0;                    // 0 read, 1 write, 2 write strobe off (address and data stand around the strobe)
    assign cs = go && !done && !rst && ph == 2'd0;
    always @(posedge clk) begin
        prog_we <= 1'b0;
        if (rst) begin
            done <= 1'b0; sum <= 16'd0; addr <= 13'd0; ph <= 2'd0;
        end else if (go && !done) case (ph)
            2'd0: if (ok) begin prog_addr <= addr; prog_data <= data; ph <= 2'd1; end
            2'd1: begin prog_we <= 1'b1; sum <= sum + {8'd0, prog_data}; ph <= 2'd2; end
            2'd2: ph <= 2'd3;
            default: begin
                ph <= 2'd0; addr <= addr + 13'd1;
                if (addr == 13'h1FFF) done <= 1'b1;
            end
        endcase
    end
endmodule
