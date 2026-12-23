// Mode A (IDEAL): jtcps2_game alone; the clock enables of cps_cen; every memory bus is answered by the C++ harness (ideal.cc) as
// jtframe's SDRAM layout would hold the .rom. The wiring of the game is cps_core's (rtl/cps_core.v) with the same settings.
`timescale 1ns / 1ps
module simi_top (
    input  wire        clk,            // 48 MHz
    input  wire        clk96,          // both edges of clk are edges of clk96
    input  wire        rst,            // machine reset, driven by the harness
    input  wire [25:0] ioctl_addr,
    input  wire [7:0]  ioctl_dout,
    input  wire        ioctl_wr,
    input  wire        header,
    input  wire [12:0] prom_addr,
    input  wire [7:0]  prom_data,
    input  wire        prom_we,
    input  wire [15:0] i_ram_data, i_vram_data, i_main_data, i_oram_data,
    input  wire [7:0]  i_snd_data, i_qsnd_data,
    input  wire [31:0] i_obj_data, i_scr_data,
    input  wire        i_ram_ok, i_vram_ok, i_main_ok, i_snd_ok, i_qsnd_ok, i_oram_ok, i_obj_ok, i_scr_ok,
    `include "probe_ports.vh"
);
    wire pxl_cen, pxl2_cen, cen8;
    cps_cen cen (.clk(clk), .rst(rst), .pxl_cen(pxl_cen), .pxl2_cen(pxl2_cen), .cen8(cen8));

    jtcps2_game game (
        .rst(rst), .clk(clk), .rst24(rst), .clk24(clk), .rst48(rst), .clk48(clk), .rst96(rst), .clk96(clk96),
        .pxl2_cen(pxl2_cen), .pxl_cen(pxl_cen),
        .red(), .green(), .blue(), .LHBL(), .LVBL(), .HS(), .VS(),
        .cab_1p(4'hF), .coin(4'hF), .joystick1(10'h3FF), .joystick2(10'h3FF), .joystick3(10'h3FF), .joystick4(10'h3FF),
        .dial_x(2'd0), .dial_y(2'd0),
        .joyana_l1(16'd0), .joyana_l2(16'd0), .joyana_l3(16'd0), .joyana_l4(16'd0),
        .joyana_r1(16'd0), .joyana_r2(16'd0), .joyana_r3(16'd0), .joyana_r4(16'd0),
        .snd_en(6'h3F), .snd_vol(8'd0),
        .status(32'd0), .dipsw(32'd1),
        .dip_pause(1'b1), .dip_test(1'b1), .service(1'b1), .tilt(1'b1), .dip_flip(), .dip_fxlevel(2'd3),
        .gfx_en(4'hF), .debug_bus(8'd0), .debug_view(),
        .cen8(cen8), .qsnd_l(), .qsnd_r(), .scr_tap(), .cpu_tap(),
        .prog_addr({9'd0, prom_addr}), .prog_data(prom_data), .prog_we(1'b0), .prog_ba(2'd0),
        .ioctl_addr(ioctl_addr), .prom_we(prom_we), .header(header), .ioctl_wr(ioctl_wr), .ioctl_din(), .ioctl_dout(ioctl_dout), .ioctl_ram(1'b0), .ioctl_cart(1'b0),
        .ram_data(i_ram_data), .ram_cs(), .ram_addr(), .ram_we(), .ram_din(), .ram_dsn(), .ram_ok(i_ram_ok),
        .vram_data(i_vram_data), .vram_cs(), .vram_addr(), .vram_ok(i_vram_ok),
        .main_data(i_main_data), .main_cs(), .main_addr(), .main_ok(i_main_ok),
        .snd_data(i_snd_data), .snd_cs(), .snd_addr(), .snd_ok(i_snd_ok),
        .qsnd_data(i_qsnd_data), .qsnd_cs(), .qsnd_addr(), .qsnd_ok(i_qsnd_ok),
        .oram_data(i_oram_data), .oram_cs(), .oram_addr(), .oram_ok(i_oram_ok),
        .obj0_data(i_obj_data), .obj0_cs(), .obj0_addr(), .obj0_ok(i_obj_ok), .obj1_data(i_obj_data), .obj1_cs(), .obj1_addr(), .obj1_ok(i_obj_ok),
        .scr_data(i_scr_data), .scr_cs(), .scr_addr(), .scr_ok(i_scr_ok)
    );
`define G game
`define GCLK clk
`include "probe.vh"
endmodule
