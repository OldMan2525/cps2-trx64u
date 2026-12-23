// S12 mode B (OURS): the whole core top (rtl/cps_core.v: registers, header replay, DDR2 bridge, frame writer) on one clock for
// app bus / machine (cps_clk_sim.v), the DDR2 clock separate. The harness (ours.cc) plays the application and the DDR2.
`timescale 1ns / 1ps
module simb_top #(
    parameter SHADOW = 1
) (
    input  wire         clk,
    input  wire         clk96,          // edge aligned to clk (cps_clk_sim.v takes it from here)
    input  wire         ui_clk,
    input  wire         ui_rst,
    input  wire         cw_we,
    input  wire         cw_re,
    input  wire [16:0]  cw_addr,
    input  wire [7:0]   cw_wdata,
    output wire [7:0]   cw_rdata,
    output wire [26:0]  e_addr,
    output wire [2:0]   e_cmd,
    output wire         e_en,
    input  wire         e_rdy,
    output wire [127:0] e_wdf_data,
    output wire [15:0]  e_wdf_mask,
    output wire         e_wdf_wren,
    input  wire         e_rd_valid,
    output wire [26:0]  c_addr,
    output wire [2:0]   c_cmd,
    output wire         c_en,
    input  wire         c_rdy,
    output wire [127:0] c_wdf_data,
    output wire [15:0]  c_wdf_mask,
    output wire         c_wdf_wren,
    input  wire [127:0] rd_data,
    input  wire         c_rd_valid,
    output wire [7:0]   o_fb_latest,
    output wire [15:0]  o_fb_over,
    `include "probe_ports.vh"
);
    cps_core #(.SHADOW(SHADOW)) dut (
        .sys_clk(clk), .sys_rst(1'b0), .cpu_clk(clk), .mclk(clk), .ui_clk(ui_clk), .ui_rst(ui_rst), .reset_req(1'b0), .halt_req(1'b0), .halted(), .running(),
        .dma_req_tgl(1'b0), .dma_done_tgl(), .dma_rdata(), .win_port_use(), .win_port_addr(), .win_port_rom(), .win_port_we(), .win_port_wdata(),
        .pix_color(), .pix_x(), .pix_y(),
        .c64_joy1(5'd0), .c64_joy2(5'd0), .c64_keys(64'd0), .audio_l(), .audio_r(),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(), .cw_irq(),
        .px_we(), .px_re(), .px_rdata(8'd0), .px_ev_vsync(1'b0), .px_ev_flip(1'b0), .build(32'd0), .ddr_cal(64'd0),
        .dbg_re(1'b0), .dbg_addr(12'd0), .j_rdata(), .j_rvalid(),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren), .e_rd_valid(e_rd_valid),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask), .c_wdf_wren(c_wdf_wren),
        .c_rd_data(rd_data), .c_rd_valid(c_rd_valid),
        .av_v60()
    );
    assign o_fb_latest = dut.fb_latest;
    assign o_fb_over = dut.fb_over;
`define G dut.game
`define GCLK clk
`include "probe.vh"
endmodule
