// SPDX-License-Identifier: GPL-3.0-or-later
// The machine's EEPROM (93C46, 128 bytes: the test menu's settings and the high scores of some games) for the app: one byte at a time through the game's ioctl port with ioctl_ram high.
// The app writes NV_ADDR (b6:0), NV_DATA and starts with NV_GO (b0 1 = write, 0 = read), then waits for busy to fall. The dump port is the second port of the EEPROM's RAM: reading while the
// game runs disturbs nothing. The app writes only while the machine is held. `blk`: the header replay owns the ioctl port.
`timescale 1ns / 1ps
module cps_nv (
    input  wire       cpu_clk,
    input  wire       go,                   // pulse
    input  wire       wr,
    input  wire [6:0] addr,                 // stand from go until busy falls
    input  wire [7:0] wdata,
    output reg  [7:0] rdata = 8'd0,
    output wire       busy,
    input  wire       clk,                  // clk48
    input  wire       blk,
    output wire       act,                  // this block drives the port
    output reg  [6:0] io_addr = 7'd0,
    output reg  [7:0] io_dout = 8'd0,
    output reg        io_wr = 1'b0,
    input  wire [7:0] io_din
);
    reg rq = 1'b0, wr_q = 1'b0, an = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] rs = 3'b000, as = 3'b000;
    reg [3:0] st = 4'd0;
    reg [7:0] rd = 8'd0;
    assign busy = rq != as[2];
    always @(posedge cpu_clk) begin
        as <= {as[1:0], an};
        if (go && !busy) begin rq <= ~rq; wr_q <= wr; end
        if (as[2] != as[1]) rdata <= rd;
    end
    assign act = st != 4'd0;
    always @(posedge clk) begin
        rs <= {rs[1:0], rq};
        io_wr <= 1'b0;
        if (st == 4'd0) begin
            if (rs[2] != an && !blk) begin st <= 4'd1; io_addr <= addr; io_dout <= wdata; end
        end else begin
            st <= st + 4'd1;
            if (st == 4'd3) io_wr <= wr_q;
            if (st == 4'd10) rd <= io_din;
            if (st == 4'd12) begin an <= rs[2]; st <= 4'd0; end
        end
    end
endmodule
