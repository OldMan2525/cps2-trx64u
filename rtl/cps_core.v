// The CPS-2 core's top, what cores/neogeo/layer2_neogeo.v wraps as `neo_top`: Jose Tejada's jtcps2 machine (jtcps2_game, GPL-3.0-or-later, vendored in cores/cps2/rtl) with its DDR2 bridge, frame writer,
// QSound sample cache and DSP program loader, audio, pads, EEPROM port, register block and header replay, behind the host's layer-2 socket. Derived from rtl/cps_core.v of OldMan2525/cps1-trx64u, which is
// derived from cores/neogeo/trx/neo_top.v + neo_core.v of TRX64U-MultiCore v0.3.6 (Alex/Jondalar): the reset / hold / status plumbing is neo_top's.
//
// Clocks: cps_clk (PLLE2 from cpu_clk) makes clk48 (the machine: 68000 at 16 MHz, Z80 at 8 MHz, video) and clk96 (the QSound DSP16 alone, one step every 3 clocks); one PLL, the crossings are timed. The
// register block and the controls are cpu_clk (the app's bus), the DDR2 sides of cps_mem and cps_pixw are ui_clk, the idle raster and the 60 Hz bit are sys_clk. Everything between two unrelated clocks is a
// toggle with stable data or a level that is static while the machine runs (cps_cfgsync, cps_mem's gray queues).
// Reset: ctrl[0] (reset 1: the machine is held until the app has written the region bases, the EEPROM and the 64 header bytes and clears it), the app's machine reset and sys_rst take cps_clk's rst48 up;
// after it falls the bridge's caches sweep their tags (inval, 1024 clocks: mem_ready), then cps_hdr replays the header (CPS-B configuration, decryption key), then cps_fw copies the DSP's program out of the
// DDR2, and only then rst_game falls (the machine's one reset). Freeze (ctrl[1] or the host's halt) stops the 68000 through dip_pause (HALTn) and mutes the audio; the video, the Z80 and the DSP keep
// running: `halted` says so once the 68000 has had time to stop and the frame writer is quiet.
// Region registers: rom_base is an absolute DDR2 byte address, the *_off are BYTE OFFSETS FROM rom_base.
// Graphics: the game asks for the ROMs' dump order (MAME's cps2 unshuffle: address bit 3 belongs at bit 20); the loader has stored them in natural order, the addresses are turned round here.
`timescale 1ns / 1ps
module cps_core #(
    parameter SHADOW = 1                        // 1: scroll graphics prefetch (cps_scr_shadow); 0: without
) (
    input  wire        sys_clk,                     // the host's C64 clock: only the answers and the idle raster
    input  wire        sys_rst,
    input  wire        cpu_clk,                     // the app's bus and the register block (100 MHz)
    input  wire        mclk,                        // audio
    input  wire        ui_clk,                      // the host's DDR2 user clock
    input  wire        ui_rst,
    input  wire        reset_req,                   // the app's machine reset (sys_clk)
    input  wire        halt_req,                    // the app's pause (sys_clk)
    output wire        halted,                      // sys_clk
    output wire        running,                     // out of reset, sys_clk

    input  wire        dma_req_tgl,                 // the host's window into a machine's ROM space: not used here, answered at once with nothing
    output wire        dma_done_tgl,
    output wire [7:0]  dma_rdata,
    output wire        win_port_use,
    output wire [15:0] win_port_addr,
    output wire        win_port_rom,
    output wire        win_port_we,
    output wire [7:0]  win_port_wdata,
    output wire [3:0]  pix_color,
    output wire [9:0]  pix_x,
    output wire [8:0]  pix_y,

    input  wire [4:0]  c64_joy1,
    input  wire [4:0]  c64_joy2,
    input  wire [63:0] c64_keys,

    output wire signed [23:0] audio_l,
    output wire signed [23:0] audio_r,

    input  wire        cw_we,
    input  wire        cw_re,
    input  wire [16:0] cw_addr,
    input  wire [7:0]  cw_wdata,
    output wire [7:0]  cw_rdata,
    output wire        cw_ack,
    output wire        cw_irq,
    output wire        px_we,
    output wire        px_re,
    input  wire [7:0]  px_rdata,
    input  wire        px_ev_vsync,
    input  wire        px_ev_flip,
    input  wire [31:0] build,
    input  wire [63:0] ddr_cal,
    input  wire        dbg_re,
    input  wire [11:0] dbg_addr,
    output wire [31:0] j_rdata,
    output wire        j_rvalid,

    // the host's general DDR2 port e_* (ui_clk)
    output wire [26:0] e_addr,
    output wire [2:0]  e_cmd,
    output wire        e_en,
    input  wire        e_rdy,
    output wire [127:0] e_wdf_data,
    output wire [15:0] e_wdf_mask,
    output wire        e_wdf_wren,
    input  wire        e_rd_valid,
    // the host's real-time DDR2 port c_* (ui_clk)
    output wire [26:0] c_addr,
    output wire [2:0]  c_cmd,
    output wire        c_en,
    input  wire        c_rdy,
    output wire [127:0] c_wdf_data,
    output wire [15:0] c_wdf_mask,
    output wire        c_wdf_wren,
    input  wire [127:0] c_rd_data,
    input  wire        c_rd_valid,
    // the 60 Hz bit for the A/V port's scan-out (notes/large-core-60hz-menu-recipe.md): the register VMODE through two flip-flops in sys_clk, the same bit the idle raster uses; top.v takes it into cpu_clk
    output wire        av_v60
);
    // ---------------------------------------------------------------- registers (cpu_clk)
    wire [7:0]  ctrl, opt, aud_gain;
    wire [3:0]  gfx_en, dial;
    wire [15:0] app_pad1, app_pad2;
    wire        pad_swap, vmode60;
    wire [31:0] fb_base, fb_stride, rom_base, snd_off, qsnd_off, gfx_off, scr_off, fw_off, vram_base;
    wire [9:0]  x0, y0;
    wire [7:0]  fb_latest, fb_seq;
    wire [15:0] fb_over, seen_cols, seen_lines;
    wire [511:0] st_cnt;
    wire [319:0] probe_q, probe_d;
    wire [447:0] m68_q, m68_d;
    wire        probe_snap, probe_busy, probe_busy1, probe_busy2;
    wire        nv_go, nv_wr, nv_busy, nv_act, nv_iowr;
    wire [6:0]  nv_addr, nv_ioaddr;
    wire [7:0]  nv_wdata, nv_rdata, nv_iodout, io_din;
    wire [15:0] fw_sum;
    wire        fw_done;
    wire        hdr_we;
    wire [5:0]  hdr_waddr, hdr_raddr;
    wire [7:0]  hdr_wdata, hdr_rdata;
    wire        frame_tgl, pw_quiet, hdr_done_tgl, hdr_done, hdr_busy, mem_ready, locked, rst48, rst96, clk48, clk96, rst_game, running48, halted48;

    (* ASYNC_REG = "TRUE" *) reg [1:0] rq_s = 2'b00, hl_s = 2'b00;
    always @(posedge cpu_clk) begin
        rq_s <= {rq_s[0], reset_req | sys_rst};
        hl_s <= {hl_s[0], halt_req};
    end
    wire rst_m = rq_s[1] | ctrl[0];
    reg  hold_q = 1'b0;
    always @(posedge cpu_clk) hold_q <= (hl_s[1] | ctrl[1]) & ~rst_m;       // a reset takes the hold away (the menu's Reset works while frozen)

    // answers from the other clocks, in cpu_clk
    (* ASYNC_REG = "TRUE" *) reg [2:0] fr_s = 3'b000, hd_s = 3'b000;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ru_c = 2'b00, h48_c = 2'b00, hdn_c = 2'b00, hbz_c = 2'b00, lk_c = 2'b00, mr_c = 2'b00, fw_c = 2'b00, pq_c = 2'b00;
    always @(posedge cpu_clk) begin
        fr_s <= {fr_s[1:0], frame_tgl};
        hd_s <= {hd_s[1:0], hdr_done_tgl};
        ru_c <= {ru_c[0], running48};
        h48_c <= {h48_c[0], halted48};
        hdn_c <= {hdn_c[0], hdr_done};
        hbz_c <= {hbz_c[0], hdr_busy};
        lk_c <= {lk_c[0], locked};
        mr_c <= {mr_c[0], mem_ready};
        fw_c <= {fw_c[0], fw_done};
        pq_c <= {pq_c[0], pw_quiet};
    end
    // docs/regs.md STATUS: b0 in reset, b1 held, b2 running, b3 header replayed, b4 header replay busy, b5 PLL locked, b6 DDR2 bridge ready, b7 DSP program loaded
    wire [7:0] status = {fw_c[1], mr_c[1], lk_c[1], hbz_c[1], hdn_c[1], ru_c[1], hold_q & h48_c[1], rst_m | ~ru_c[1]};

    cps_regs regs (
        .clk(cpu_clk), .we(cw_we), .re(cw_re), .addr(cw_addr), .wdata(cw_wdata), .rdata(cw_rdata), .ack(cw_ack), .irq(cw_irq),
        .build(build), .ddr_cal(ddr_cal),
        .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(px_ev_vsync), .ev_flip(px_ev_flip), .ev_frame(fr_s[2] ^ fr_s[1]), .ev_hdr(hd_s[2] ^ hd_s[1]),
        .ctrl(ctrl), .opt(opt), .pad_swap(pad_swap), .vmode60(vmode60), .aud_gain(aud_gain),
        .gfx_en(gfx_en), .dial(dial), .pad1(app_pad1), .pad2(app_pad2),
        .fb_base(fb_base), .fb_stride(fb_stride), .rom_base(rom_base), .snd_off(snd_off), .qsnd_off(qsnd_off), .gfx_off(gfx_off), .scr_off(scr_off), .fw_off(fw_off), .vram_base(vram_base),
        .x0(x0), .y0(y0),
        .status(status), .fb_latest(fb_latest), .fb_seq(fb_seq), .fb_over(fb_over), .seen_cols(seen_cols), .seen_lines(seen_lines), .st_cnt(st_cnt), .probe(probe_q), .probe_busy(probe_busy), .probe_snap(probe_snap),
        .m68(m68_q), .fw_sum(fw_sum),
        .nv_go(nv_go), .nv_wr(nv_wr), .nv_addr(nv_addr), .nv_wdata(nv_wdata), .nv_rdata(nv_rdata), .nv_busy(nv_busy),
        .hdr_we(hdr_we), .hdr_waddr(hdr_waddr), .hdr_wdata(hdr_wdata), .hdr_raddr(hdr_raddr), .hdr_rdata(hdr_rdata)
    );

    // ---------------------------------------------------------------- the machine's clocks and reset
    cps_clk clkgen (.cpu_clk(cpu_clk), .ext_rst(rst_m), .clk48(clk48), .clk96(clk96), .locked(locked), .rst48(rst48), .rst96(rst96));

    // the bridge's tag sweep needs `inval` high for >= 2^SB (512) clocks from its rising edge, and the machine must stay in reset until it is over: rst48 plus 1024 clocks
    reg [10:0] mrc = 11'd0;
    reg        mr = 1'b0;
    always @(posedge clk48) begin
        if (rst48) begin mrc <= 11'd0; mr <= 1'b0; end
        else if (!mr) begin mrc <= mrc + 11'd1; if (mrc == 11'd1023) mr <= 1'b1; end
    end
    assign mem_ready = mr;
    wire rst_req = rst48 | ~mr;                                // the machine is being held (feeds cps_hdr; the replay starts when it falls)

    wire        io_wr, io_header;
    wire [5:0]  io_addr;
    wire [7:0]  io_dout;
    cps_hdr hdr (
        .clk(clk48), .rst_req(rst_req), .rst_game(rst_hdr),
        .cpu_clk(cpu_clk), .we(hdr_we), .waddr(hdr_waddr), .wdata(hdr_wdata), .raddr(hdr_raddr), .rdata(hdr_rdata),
        .ioctl_addr(io_addr), .ioctl_dout(io_dout), .ioctl_wr(io_wr), .header(io_header),
        .busy(hdr_busy), .done(hdr_done), .done_tgl(hdr_done_tgl)
    );
    // the DSP's program, after the header; the machine leaves its reset when both are in
    wire        rst_hdr, fw_cs, fw_ok, prom_we;
    wire [12:0] fw_addr, prom_addr;
    wire [7:0]  fw_data, prom_data;
    cps_fw fw (.clk(clk48), .rst(rst_req), .go(hdr_done & ~rst_hdr), .done(fw_done), .sum(fw_sum), .cs(fw_cs), .addr(fw_addr), .data(fw_data), .ok(fw_ok),
               .prog_addr(prom_addr), .prog_data(prom_data), .prog_we(prom_we));
    reg rst_g = 1'b1;
    always @(posedge clk48) rst_g <= rst_hdr | ~fw_done;
    assign rst_game = rst_g;
    assign running48 = ~rst_game;

    // the EEPROM's bytes for the app, on the ioctl port the header uses during the reset
    cps_nv nv (.cpu_clk(cpu_clk), .go(nv_go), .wr(nv_wr), .addr(nv_addr), .wdata(nv_wdata), .rdata(nv_rdata), .busy(nv_busy),
               .clk(clk48), .blk(hdr_busy), .act(nv_act), .io_addr(nv_ioaddr), .io_dout(nv_iodout), .io_wr(nv_iowr), .io_din(io_din));

    // Freeze: hold_q into clk48; the 68000's HALTn (dip_pause, 1 = run). `halted48` after 256 clocks of hold (a bus cycle of the 68000 is 1 us at the most), clears with the hold
    (* ASYNC_REG = "TRUE" *) reg [1:0] hd48 = 2'b00;
    reg [7:0] hcnt = 8'd0;
    reg       hlt = 1'b0;
    always @(posedge clk48) begin
        hd48 <= {hd48[0], hold_q};
        if (!hd48[1]) begin hcnt <= 8'd0; hlt <= 1'b0; end
        else if (hcnt == 8'd255) hlt <= 1'b1;
        else hcnt <= hcnt + 8'd1;
    end
    assign halted48 = hlt;

    // the clock enables: one machine clock, all from clk48 (cps_cen); the game's own reset restarts them
    wire pxl_cen, pxl2_cen, cen8;
    cps_cen cen (.clk(clk48), .rst(rst_game), .pxl_cen(pxl_cen), .pxl2_cen(pxl2_cen), .cen8(cen8));

    // quasi static cpu_clk settings into clk48 (two samples agree): opt, audio gain, layer enables, dial, window origin
    localparam [43:0] CFG_INIT = {8'h02, 8'h10, 4'hF, 4'h0, 10'd0, 10'd0};
    wire [7:0] opt_m, gain_m;
    wire [3:0] gfxen_m, dial_m;
    wire [9:0] x0_m, y0_m;
    cps_cfgsync #(.W(44), .INIT(CFG_INIT)) cfg (
        .clk(clk48), .d({opt, aud_gain, gfx_en, dial, x0, y0}),
        .q({opt_m, gain_m, gfxen_m, dial_m, x0_m, y0_m})
    );

    // ---------------------------------------------------------------- pads
    wire [9:0] joystick1, joystick2;
    wire [3:0] cab_1p, coin;
    wire       service;
    cps_pad pad (.clk(clk48), .joy1(c64_joy1), .joy2(c64_joy2), .keys(c64_keys), .swap(pad_swap), .app1(app_pad1), .app2(app_pad2),
                 .joystick1(joystick1), .joystick2(joystick2), .cab_1p(cab_1p), .coin(coin), .service(service));

    // ---------------------------------------------------------------- the machine
    wire [7:0]  red, green, blue;
    wire        lhbl, lvbl;
    wire signed [15:0] qs_l, qs_r;
    wire [15:0] ram_data, vram_data, oram_data, main_data;
    wire [7:0]  snd_data, qsnd_data;
    wire [31:0] obj_data, scr_data;
    wire        ram_ok, vram_ok, oram_ok, main_ok, snd_ok, qsnd_ok, obj_ok, scr_ok;
    wire        ram_cs, ram_we, vram_cs, oram_cs, main_cs, snd_cs, qsnd_cs, obj0_cs, obj1_cs, scr_cs;
    wire [20:1] ram_addr;
    wire [15:0] ram_din;
    wire [1:0]  ram_dsn;
    wire [17:1] vram_addr;
    wire [13:1] oram_addr;
    wire [21:1] main_addr;
    wire [18:0] snd_addr;
    wire [22:0] qsnd_addr;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [23:2] obj0_addr, obj1_addr;                       // the game drives both with the same address
    /* verilator lint_on UNUSEDSIGNAL */
    wire [22:2] scr_addr;
    // dump order -> natural order: the game sends {a[20:19], a[17:1], a[18], a[0]} of its {tile, row, half} word address
    wire [20:0] od = obj0_addr[22:2], sd = scr_addr;
    wire [24:2] obj_nat = {obj0_addr[23], obj1_cs, od[20:19], od[1], od[18:2], od[0]};      // 8 MB pieces: obj0 = 0, 2; obj1 = 1, 3
    wire [22:2] scr_nat = {sd[20:19], sd[1], sd[18:2], sd[0]};

    wire [175:0] scr_tap;                        // patches/cps2-trx.patch
    wire [29:0]  cpu_tap;                        // ditto: the 68000's bus, for the probes
    jtcps2_game game (
        .scr_tap(scr_tap), .cpu_tap(cpu_tap),
        .rst(rst_game), .clk(clk48), .rst24(rst_game), .clk24(clk48), .rst48(rst_game), .clk48(clk48), .rst96(rst_game), .clk96(clk96),
        .pxl2_cen(pxl2_cen), .pxl_cen(pxl_cen),
        .red(red), .green(green), .blue(blue), .LHBL(lhbl), .LVBL(lvbl), .HS(), .VS(),
        .cab_1p(cab_1p), .coin(coin),
        .joystick1(joystick1), .joystick2(joystick2), .joystick3(10'h3FF), .joystick4(10'h3FF),
        .dial_x(dial_m[1:0]), .dial_y(dial_m[3:2]),
        .joyana_l1(16'd0), .joyana_l2(16'd0), .joyana_l3(16'd0), .joyana_l4(16'd0),
        .joyana_r1(16'd0), .joyana_r2(16'd0), .joyana_r3(16'd0), .joyana_r4(16'd0),
        .snd_en(6'h3F), .snd_vol(8'd0),
        .status({26'd0, opt_m[0], 5'd0}), .dipsw({31'd0, ~opt_m[1]}),
        .dip_pause(~hd48[1]), .dip_test(~opt_m[2]), .service(service), .tilt(1'b1), .dip_flip(), .dip_fxlevel(2'd3),
        .gfx_en(gfxen_m), .debug_bus(8'd0), .debug_view(),
        .cen8(cen8), .qsnd_l(qs_l), .qsnd_r(qs_r),
        .prog_addr({9'd0, prom_addr}), .prog_data(prom_data), .prog_we(1'b0), .prog_ba(2'd0), .prom_we(prom_we),
        .ioctl_addr(nv_act ? {19'd0, nv_ioaddr} : {20'd0, io_addr}), .header(io_header), .ioctl_wr(nv_act ? nv_iowr : io_wr), .ioctl_din(io_din),
        .ioctl_dout(nv_act ? nv_iodout : io_dout), .ioctl_ram(nv_act), .ioctl_cart(1'b0),
        .ram_data(ram_data), .ram_cs(ram_cs), .ram_addr(ram_addr), .ram_we(ram_we), .ram_din(ram_din), .ram_dsn(ram_dsn), .ram_ok(ram_ok),
        .vram_data(vram_data), .vram_cs(vram_cs), .vram_addr(vram_addr), .vram_ok(vram_ok),
        .oram_data(oram_data), .oram_cs(oram_cs), .oram_addr(oram_addr), .oram_ok(oram_ok),
        .main_data(main_data), .main_cs(main_cs), .main_addr(main_addr), .main_ok(main_ok),
        .snd_data(snd_data), .snd_cs(snd_cs), .snd_addr(snd_addr), .snd_ok(snd_ok),
        .qsnd_data(qsnd_data), .qsnd_cs(qsnd_cs), .qsnd_addr(qsnd_addr), .qsnd_ok(qsnd_ok),
        .obj0_data(obj_data), .obj0_cs(obj0_cs), .obj0_addr(obj0_addr), .obj0_ok(obj_ok & obj0_cs),
        .obj1_data(obj_data), .obj1_cs(obj1_cs), .obj1_addr(obj1_addr), .obj1_ok(obj_ok & obj1_cs),
        .scr_data(scr_data), .scr_cs(scr_cs), .scr_addr(scr_addr), .scr_ok(scr_ok)
    );

    // ---------------------------------------------------------------- picture (frame buffer through e_*)
    wire        pw_en, pw_rdy;
    wire [26:0] pw_addr;
    wire [127:0] pw_data;
    cps_pixw pixw (
        .sys_clk(clk48), .sys_rst(rst48), .dotst(pxl_cen), .red(red), .green(green), .blue(blue), .lhbl(lhbl), .lvbl(lvbl), .x0(x0_m), .y0(y0_m),
        .quiet(pw_quiet), .frame_tgl(frame_tgl), .latest(fb_latest), .seq(fb_seq), .overruns(fb_over), .seen_cols(seen_cols[9:0]), .seen_lines(seen_lines[9:0]),
        .fb_base(fb_base), .fb_stride(fb_stride),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .pw_en(pw_en), .pw_addr(pw_addr), .pw_data(pw_data), .pw_rdy(pw_rdy)
    );
    assign seen_cols[15:10] = 6'd0;
    assign seen_lines[15:10] = 6'd0;

    // ---------------------------------------------------------------- sound
    cps_audio aud (.clk(clk48), .qs_l(qs_l), .qs_r(qs_r), .gain(gain_m), .mute(hd48[1] | rst_game), .mclk(mclk), .audio_l(audio_l), .audio_r(audio_r));

    // ---------------------------------------------------------------- memory: the machine's buses to the DDR2
    wire [9*32-1:0] st_hit, st_miss, st_wait;
    wire [9*16-1:0] st_wmax;
    wire [31:0] st_wr_posted, st_wr_stall, st_c_cmds, st_e_cmds;
    wire [7:0]  st_c_lat_max;
    // scroll graphics prefetch: runs ahead of the scroll engine's addresses and fills the scr cache
    wire        spf_v, spf_ack;
    wire [18:0] spf_line;
    generate if (SHADOW != 0) begin : g_shadow
        cps_scr_shadow shadow (.clk(clk48), .rst(rst_game), .tap(scr_tap), .pf_v(spf_v), .pf_line(spf_line), .pf_ack(spf_ack));
    end else begin : g_no_shadow
        assign spf_v = 1'b0;
        assign spf_line = 19'd0;
    end endgenerate

    cps_probe #(.N(10)) probes (.clk(cpu_clk), .snap(probe_snap), .d(probe_d), .q(probe_q), .busy(probe_busy1));
    cps_m68probe m68p (.clk(clk48), .rst(rst_game), .tap(cpu_tap), .halt(hd48[1]), .main_cs(main_cs), .main_ok(main_ok), .ram_cs(ram_cs), .ram_ok(ram_ok), .ram_we(ram_we),
                       .vram_cs(vram_cs), .vram_ok(vram_ok), .ram_addr(ram_addr), .ram_data(ram_data), .q(m68_d[351:0]));
    // the sound's words: 11 {left, right}, 12 {sample bytes the DSP read, its longest wait (clk96)}, 13 {Z80 program reads, DSP output samples}
    reg [15:0] pq_n = 16'd0, pq_w = 16'd0, pq_max = 16'd0, pz_n = 16'd0, pd_n = 16'd0;
    reg        pq_d = 1'b0;
    reg [18:0] pz_a = 19'd0;
    reg [31:0] pd_v = 32'd0;
    always @(posedge clk96) begin
        pq_d <= qsnd_cs;
        if (rst_game) begin pq_n <= 16'd0; pq_w <= 16'd0; pq_max <= 16'd0; end
        else begin
            if (qsnd_cs && !pq_d) pq_n <= pq_n + 16'd1;
            pq_w <= (qsnd_cs && !qsnd_ok) ? pq_w + 16'd1 : 16'd0;
            if (pq_w > pq_max) pq_max <= pq_w;
        end
    end
    always @(posedge clk48) begin
        if (rst_game) begin pz_n <= 16'd0; pd_n <= 16'd0; end
        else begin
            if (snd_cs && snd_ok) begin pz_a <= snd_addr; if (pz_a != snd_addr) pz_n <= pz_n + 16'd1; end
            pd_v <= {qs_l, qs_r}; if (pd_v != {qs_l, qs_r}) pd_n <= pd_n + 16'd1;
        end
    end
    assign m68_d[447:352] = {pz_n, pd_n, pq_n, pq_max, qs_l, qs_r};
    cps_probe #(.N(14)) probes68 (.clk(cpu_clk), .snap(probe_snap), .d(m68_d), .q(m68_q), .busy(probe_busy2));
    assign probe_busy = probe_busy1 | probe_busy2;

    cps_mem #(.SHADOW(SHADOW)) mem (
        .pr(probe_d),
        .spf_v(spf_v), .spf_line(spf_line), .spf_ack(spf_ack),
        .clk(clk48), .clk96(clk96), .ui_clk(ui_clk), .ui_rst(ui_rst), .inval(rst_req),
        .rom_base(rom_base), .snd_off(snd_off), .qsnd_off(qsnd_off), .gfx_off(gfx_off), .scr_off(scr_off), .fw_off(fw_off), .vram_base(vram_base),
        .ram_cs(ram_cs), .ram_addr(ram_addr), .ram_we(ram_we), .ram_din(ram_din), .ram_dsn(ram_dsn), .ram_data(ram_data), .ram_ok(ram_ok),
        .vram_cs(vram_cs), .vram_addr(vram_addr), .vram_data(vram_data), .vram_ok(vram_ok),
        .main_cs(main_cs), .main_addr(main_addr), .main_data(main_data), .main_ok(main_ok),
        .snd_cs(snd_cs), .snd_addr(snd_addr), .snd_data(snd_data), .snd_ok(snd_ok),
        .qsnd_cs(qsnd_cs), .qsnd_addr(qsnd_addr), .qsnd_data(qsnd_data), .qsnd_ok(qsnd_ok),
        .fw_cs(fw_cs), .fw_addr(fw_addr), .fw_data(fw_data), .fw_ok(fw_ok),
        .oram_cs(oram_cs), .oram_addr(oram_addr), .oram_data(oram_data), .oram_ok(oram_ok),
        .obj_cs(obj0_cs | obj1_cs), .obj_addr(obj_nat), .obj_data(obj_data), .obj_ok(obj_ok),
        .scr_cs(scr_cs), .scr_addr(scr_nat), .scr_data(scr_data), .scr_ok(scr_ok),
        .pw_en(pw_en), .pw_addr(pw_addr), .pw_data(pw_data), .pw_rdy(pw_rdy),
        .c_addr_o(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask), .c_wdf_wren(c_wdf_wren),
        .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren), .e_rd_valid(e_rd_valid),
        .st_hit(st_hit), .st_miss(st_miss), .st_wait(st_wait), .st_wmax(st_wmax),
        .st_wr_posted(st_wr_posted), .st_wr_stall(st_wr_stall), .st_c_cmds(st_c_cmds), .st_e_cmds(st_e_cmds), .st_c_lat_max(st_c_lat_max)
    );
    // ST_CNT 0x150 + 4 i (bring-up counters; the cache counters read 0 unless cps_mem is built with STATS = 1; they cross clocks unsynchronised, as neo's st_* do):
    //  0 c_ commands, 1 e_ commands, 2 longest c_ read (ui clocks), 3 VRAM writes posted, 4 clocks a VRAM write waited,
    //  5/6/7 scr hit / miss / wait clocks, 8/9 obj hit / miss, 10/11 vram hit / miss, 12/13 main hit / miss, 14/15 ram-VRAM line hit / miss
    assign st_cnt = {st_miss[8*32 +: 32], st_hit[8*32 +: 32], st_miss[3*32 +: 32], st_hit[3*32 +: 32], st_miss[2*32 +: 32], st_hit[2*32 +: 32],
                     st_miss[1*32 +: 32], st_hit[1*32 +: 32], st_wait[0 +: 32], st_miss[0 +: 32], st_hit[0 +: 32],
                     st_wr_stall, st_wr_posted, 24'd0, st_c_lat_max, st_e_cmds, st_c_cmds};

    // ---------------------------------------------------------------- the answers back in sys_clk
    (* ASYNC_REG = "TRUE" *) reg [1:0] ho_s = 2'b00, ru_s = 2'b00;
    always @(posedge sys_clk) begin
        ho_s <= {ho_s[0], hold_q & h48_c[1] & pq_c[1]};
        ru_s <= {ru_s[0], ru_c[1] & ~rst_m};
    end
    assign halted = ho_s[1];
    assign running = ru_s[1];

    // the host's window into a machine's ROM space is not used: a request is answered at once with nothing
    reg dn_q = 1'b0;
    always @(posedge cpu_clk) dn_q <= dma_req_tgl;
    assign dma_done_tgl = dn_q;
    assign dma_rdata = 8'd0;
    assign win_port_use = 1'b0;
    assign win_port_addr = 16'd0;
    assign win_port_rom = 1'b0;
    assign win_port_we = 1'b0;
    assign win_port_wdata = 8'd0;

    // ---------------------------------------------------------------- the idle raster and the A/V port's 60 Hz bit (the recipe's gateware half): not tied to the machine, never stops
    wire av_hs_u, av_vs_u;
    cps_raster raster (.sys_clk(sys_clk), .vmode60(vmode60), .pix_x(pix_x), .pix_y(pix_y), .av_hs(av_hs_u), .av_vs(av_vs_u), .av_v60(av_v60));
    assign pix_color = 4'd0;

    // ---------------------------------------------------------------- JTAG proof of life (trxdbg "trx 0 ..."), words:
    //  0 "CPS2"  1 status  2 {fb_latest, fb_seq}  3 {c_lat_max}  4 c_ commands  5 e_ commands  6 VRAM writes posted
    reg [31:0] jd;
    always @* begin
        case (dbg_addr[3:0])
            4'h0: jd = 32'h32535043;
            4'h1: jd = {24'd0, status};
            4'h2: jd = {16'd0, fb_latest, fb_seq};
            4'h3: jd = {24'd0, st_c_lat_max};
            4'h4: jd = st_c_cmds;
            4'h5: jd = st_e_cmds;
            4'h6: jd = st_wr_posted;
            default: jd = 32'd0;
        endcase
    end
    assign j_rdata = jd;
    assign j_rvalid = 1'b1;
endmodule
