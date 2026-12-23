// The register block the app sees at its core window (cw_*, cpu_clk, the bytes at 0x101A0000), derived from cps_regs.v of OldMan2525/cps1-trx64u, which follows neo_regs.v of TRX64U-MultiCore v0.3.6
// (Alex/Jondalar): ack = registered re | we, read data registered, page 6 forwarded to the host's pixel layer, IRQ cause W1C, PAD words low byte first. The register table is docs/regs.md (the ONE table, made
// by tools/gen_regs.py, as are app/cps2_regs.h and app/gateware.toml). Everything not in it reads 0 and is acknowledged.
`timescale 1ns / 1ps
module cps_regs (
    input  wire         clk,                        // cpu_clk
    input  wire         we,
    input  wire         re,
    input  wire [16:0]  addr,
    input  wire [7:0]   wdata,
    output wire [7:0]   rdata,
    output wire         ack,
    output wire         irq,
    input  wire [31:0]  build,
    input  wire [63:0]  ddr_cal,
    output wire         px_we,
    output wire         px_re,
    input  wire [7:0]   px_rdata,
    input  wire         ev_vsync,
    input  wire         ev_flip,
    input  wire         ev_frame,
    input  wire         ev_hdr,
    output wire [7:0]   ctrl,
    output wire [7:0]   opt,
    output wire         pad_swap,
    output wire         vmode60,
    output wire [7:0]   aud_gain,
    output wire [3:0]   gfx_en,
    output wire [3:0]   dial,
    output wire [15:0]  pad1,
    output wire [15:0]  pad2,
    output wire [31:0]  fb_base,
    output wire [31:0]  fb_stride,
    output wire [31:0]  rom_base,
    output wire [31:0]  snd_off,
    output wire [31:0]  qsnd_off,
    output wire [31:0]  gfx_off,
    output wire [31:0]  scr_off,
    output wire [31:0]  fw_off,
    output wire [31:0]  vram_base,
    output wire [9:0]   x0,
    output wire [9:0]   y0,
    input  wire [7:0]   status,
    input  wire [7:0]   fb_latest,
    input  wire [7:0]   fb_seq,
    input  wire [15:0]  fb_over,
    input  wire [15:0]  seen_cols,
    input  wire [15:0]  seen_lines,
    input  wire [511:0] st_cnt,
    input  wire [319:0] probe,                      // cps_probe's snapshot of cps_mem's probes
    input  wire         probe_busy,
    output wire         probe_snap,                 // a write of PR_SNAP
    input  wire [447:0] m68,                        // cps_probe's snapshot of cps_m68probe + the sound words
    input  wire [15:0]  fw_sum,
    // the EEPROM (cps_nv)
    output wire         nv_go,                      // pulse; nv_addr / nv_wdata stand
    output wire         nv_wr,
    output wire [6:0]   nv_addr,
    output wire [7:0]   nv_wdata,
    input  wire [7:0]   nv_rdata,
    input  wire         nv_busy,
    // the header window (cps_hdr)
    output wire         hdr_we,
    output wire [5:0]   hdr_waddr,
    output wire [7:0]   hdr_wdata,
    output wire [5:0]   hdr_raddr,
    input  wire [7:0]   hdr_rdata
);
    // >>> generated from app/gateware.toml (tools/gen_regs.py): do not edit
    localparam [11:0] R_IDENT_ID = 12'h000;
    localparam [11:0] R_IDENT_CAPS = 12'h004;
    localparam [11:0] R_IDENT_CAPS2 = 12'h005;
    localparam [11:0] R_IDENT_CONTRACT = 12'h006;
    localparam [11:0] R_IDENT_BUILD = 12'h008;
    localparam [11:0] R_CPS_IRQ_IRQ_EN = 12'h010;
    localparam [11:0] R_CPS_IRQ_IRQ_CAUSE = 12'h014;
    localparam [11:0] R_CPS_DDR_CAL_DDR_CAL0 = 12'h020;
    localparam [11:0] R_CPS_DDR_CAL_DDR_CAL1 = 12'h024;
    localparam [11:0] R_CPS_MACHINE_CTRL = 12'h0A0;
    localparam [11:0] R_CPS_MACHINE_OPT = 12'h0A1;
    localparam [11:0] R_CPS_MACHINE_PADCFG = 12'h0A2;
    localparam [11:0] R_CPS_MACHINE_VMODE = 12'h0A3;
    localparam [11:0] R_CPS_MACHINE_STATUS = 12'h0A4;
    localparam [11:0] R_CPS_MACHINE_AUD_GAIN = 12'h0AC;
    localparam [11:0] R_CPS_MACHINE_GFX_EN = 12'h0AE;
    localparam [11:0] R_CPS_FW_FW_SUM = 12'h0B0;
    localparam [11:0] R_CPS_NV_NV_ADDR = 12'h0B4;
    localparam [11:0] R_CPS_NV_NV_DATA = 12'h0B5;
    localparam [11:0] R_CPS_NV_NV_GO = 12'h0B6;
    localparam [11:0] R_CPS_VIDEO_FB_LATEST = 12'h0C0;
    localparam [11:0] R_CPS_VIDEO_FRAME_SEQ = 12'h0C1;
    localparam [11:0] R_CPS_VIDEO_FB_OVERRUNS = 12'h0C2;
    localparam [11:0] R_CPS_VIDEO_FB_BASE = 12'h0C4;
    localparam [11:0] R_CPS_VIDEO_FB_STRIDE = 12'h0C8;
    localparam [11:0] R_CPS_VIDEO_SEEN_COLS = 12'h0CC;
    localparam [11:0] R_CPS_VIDEO_SEEN_LINES = 12'h0CE;
    localparam [11:0] R_CPS_MEM_ROM_BASE = 12'h0D0;
    localparam [11:0] R_CPS_MEM_SND_OFF = 12'h0D4;
    localparam [11:0] R_CPS_MEM_QSND_OFF = 12'h0D8;
    localparam [11:0] R_CPS_MEM_GFX_OFF = 12'h0DC;
    localparam [11:0] R_CPS_MEM_VRAM_BASE = 12'h0E0;
    localparam [11:0] R_CPS_MEM2_SCR_OFF = 12'h0E8;
    localparam [11:0] R_CPS_MEM2_FW_OFF = 12'h0EC;
    localparam [11:0] R_CPS_WIN_X0 = 12'h0E4;
    localparam [11:0] R_CPS_WIN_Y0 = 12'h0E6;
    localparam [11:0] R_CPS_DIAL_DIAL = 12'h0F0;
    localparam [11:0] R_CPS_PAD_PAD1 = 12'h0F4;
    localparam [11:0] R_CPS_PAD_PAD2 = 12'h0F6;
    localparam [11:0] R_CPS_PROBE_PR = 12'h100;
    localparam [11:0] R_CPS_PROBE_PR_SNAP = 12'h130;
    localparam [11:0] R_CPS_M68_M68 = 12'h2A0;
    localparam [11:0] R_CPS_ST_ST_CNT = 12'h150;
    localparam [11:0] R_CPS_HDR_HDR = 12'h200;
    // <<< generated
    reg [7:0]  ctrl_r = 8'h01, opt_r = 8'h00, gain_r = 8'h10, nva_r = 8'd0, nvd_r = 8'd0;
    reg        swap_r = 1'b0, v60_r = 1'b1;
    reg [3:0]  gfx_r = 4'hF, dial_r = 4'd0;
    reg [15:0] pad1_r = 16'd0, pad2_r = 16'd0;
    reg [7:0]  pad1_lo = 8'd0, pad2_lo = 8'd0;
    reg [31:0] base_r = 32'h01100000, stride_r = 32'h00040000, rom_r = 32'd0, snd_r = 32'd0, qsnd_o_r = 32'd0, scr_o_r = 32'd0, fw_o_r = 32'd0, gfx_o_r = 32'd0, vram_r = 32'd0;
    reg [9:0]  x0_r = 10'd0, y0_r = 10'd0;
    reg [7:0]  irq_en = 8'd0, cause = 8'd0;
    reg [7:0]  q = 8'd0;
    reg        q_p6 = 1'b0, ack_r = 1'b0;
    wire       win  = addr[16];
    wire [3:0] page = addr[15:12];
    wire [11:0] off = addr[11:0];
    wire       pg0  = !win && page == 4'h0;
    wire [7:0] ev = {ev_flip, ev_vsync, ev_frame, ev_hdr, 4'b0000};

    assign px_we = we & ~win & (page == 4'h6);
    assign px_re = re & ~win & (page == 4'h6);
    assign ctrl = ctrl_r;       assign opt = opt_r;       assign pad_swap = swap_r;   assign vmode60 = v60_r;
    assign aud_gain = gain_r;   assign gfx_en = gfx_r;    assign dial = dial_r;
    assign pad1 = pad1_r;       assign pad2 = pad2_r;
    assign fb_base = base_r;    assign fb_stride = stride_r;
    assign rom_base = rom_r;    assign snd_off = snd_r;   assign qsnd_off = qsnd_o_r; assign scr_off = scr_o_r;  assign fw_off = fw_o_r;   assign gfx_off = gfx_o_r;   assign vram_base = vram_r;
    assign x0 = x0_r;           assign y0 = y0_r;
    assign ack = ack_r;
    assign irq = |(irq_en & cause);
    assign rdata = q_p6 ? px_rdata : q;
    assign probe_snap = we & pg0 & (off == R_CPS_PROBE_PR_SNAP);
    assign nv_go = we & pg0 & (off == R_CPS_NV_NV_GO);
    assign nv_wr = wdata[0];
    assign nv_addr = nva_r[6:0];
    assign nv_wdata = nvd_r;
    // the header window
    assign hdr_we    = we & pg0 & (off >= R_CPS_HDR_HDR && off < R_CPS_HDR_HDR + 12'd64);
    assign hdr_waddr = off[5:0];
    assign hdr_wdata = wdata;
    assign hdr_raddr = off[5:0];
    wire [31:0] id = 32'h32535043;                  // "CPS2", byte 0 first

    always @(posedge clk) begin
        cause <= cause | ev;
        ack_r <= 1'b0;
        if (re | we) ack_r <= 1'b1;
        q_p6 <= 1'b0;
        if (re && !win && page == 4'h6) q_p6 <= 1'b1;

        if (we && pg0) begin
            case (off)
                R_CPS_IRQ_IRQ_EN: irq_en <= wdata;
                R_CPS_IRQ_IRQ_CAUSE: cause <= (cause & ~wdata) | ev;
                R_CPS_MACHINE_CTRL: ctrl_r <= wdata;
                R_CPS_MACHINE_OPT: opt_r <= wdata;
                R_CPS_MACHINE_PADCFG: swap_r <= wdata[0];
                R_CPS_MACHINE_VMODE: v60_r <= wdata[0];
                R_CPS_MACHINE_AUD_GAIN: gain_r <= wdata;
                R_CPS_NV_NV_ADDR: nva_r <= wdata;
                R_CPS_NV_NV_DATA: nvd_r <= wdata;
                R_CPS_MACHINE_GFX_EN: gfx_r <= wdata[3:0];
                R_CPS_DIAL_DIAL: dial_r <= wdata[3:0];
                R_CPS_PAD_PAD1: pad1_lo <= wdata;
                R_CPS_PAD_PAD1 + 12'd1: pad1_r <= {wdata, pad1_lo};
                R_CPS_PAD_PAD2: pad2_lo <= wdata;
                R_CPS_PAD_PAD2 + 12'd1: pad2_r <= {wdata, pad2_lo};
                R_CPS_VIDEO_FB_BASE: base_r[7:0] <= wdata;   R_CPS_VIDEO_FB_BASE + 12'd1: base_r[15:8] <= wdata;   R_CPS_VIDEO_FB_BASE + 12'd2: base_r[23:16] <= wdata;   R_CPS_VIDEO_FB_BASE + 12'd3: base_r[31:24] <= wdata;
                R_CPS_VIDEO_FB_STRIDE: stride_r[7:0] <= wdata;   R_CPS_VIDEO_FB_STRIDE + 12'd1: stride_r[15:8] <= wdata;   R_CPS_VIDEO_FB_STRIDE + 12'd2: stride_r[23:16] <= wdata;   R_CPS_VIDEO_FB_STRIDE + 12'd3: stride_r[31:24] <= wdata;
                R_CPS_MEM_ROM_BASE: rom_r[7:0] <= wdata;   R_CPS_MEM_ROM_BASE + 12'd1: rom_r[15:8] <= wdata;   R_CPS_MEM_ROM_BASE + 12'd2: rom_r[23:16] <= wdata;   R_CPS_MEM_ROM_BASE + 12'd3: rom_r[31:24] <= wdata;
                R_CPS_MEM_SND_OFF: snd_r[7:0] <= wdata;   R_CPS_MEM_SND_OFF + 12'd1: snd_r[15:8] <= wdata;   R_CPS_MEM_SND_OFF + 12'd2: snd_r[23:16] <= wdata;   R_CPS_MEM_SND_OFF + 12'd3: snd_r[31:24] <= wdata;
                R_CPS_MEM_QSND_OFF: qsnd_o_r[7:0] <= wdata;   R_CPS_MEM_QSND_OFF + 12'd1: qsnd_o_r[15:8] <= wdata;   R_CPS_MEM_QSND_OFF + 12'd2: qsnd_o_r[23:16] <= wdata;   R_CPS_MEM_QSND_OFF + 12'd3: qsnd_o_r[31:24] <= wdata;
                R_CPS_MEM_GFX_OFF: gfx_o_r[7:0] <= wdata;   R_CPS_MEM_GFX_OFF + 12'd1: gfx_o_r[15:8] <= wdata;   R_CPS_MEM_GFX_OFF + 12'd2: gfx_o_r[23:16] <= wdata;   R_CPS_MEM_GFX_OFF + 12'd3: gfx_o_r[31:24] <= wdata;
                R_CPS_MEM_VRAM_BASE: vram_r[7:0] <= wdata;   R_CPS_MEM_VRAM_BASE + 12'd1: vram_r[15:8] <= wdata;   R_CPS_MEM_VRAM_BASE + 12'd2: vram_r[23:16] <= wdata;   R_CPS_MEM_VRAM_BASE + 12'd3: vram_r[31:24] <= wdata;
                R_CPS_MEM2_SCR_OFF: scr_o_r[7:0] <= wdata;   R_CPS_MEM2_SCR_OFF + 12'd1: scr_o_r[15:8] <= wdata;   R_CPS_MEM2_SCR_OFF + 12'd2: scr_o_r[23:16] <= wdata;   R_CPS_MEM2_SCR_OFF + 12'd3: scr_o_r[31:24] <= wdata;
                R_CPS_MEM2_FW_OFF: fw_o_r[7:0] <= wdata;   R_CPS_MEM2_FW_OFF + 12'd1: fw_o_r[15:8] <= wdata;   R_CPS_MEM2_FW_OFF + 12'd2: fw_o_r[23:16] <= wdata;   R_CPS_MEM2_FW_OFF + 12'd3: fw_o_r[31:24] <= wdata;
                R_CPS_WIN_X0: x0_r[7:0] <= wdata;
                R_CPS_WIN_X0 + 12'd1: x0_r[9:8] <= wdata[1:0];
                R_CPS_WIN_Y0: y0_r[7:0] <= wdata;
                R_CPS_WIN_Y0 + 12'd1: y0_r[9:8] <= wdata[1:0];
                default: ;
            endcase
        end

        q <= 8'h00;
        if (pg0) begin
            case (off)
                R_IDENT_ID: q <= id[7:0];
                R_IDENT_ID + 12'd1: q <= id[15:8];
                R_IDENT_ID + 12'd2: q <= id[23:16];
                R_IDENT_ID + 12'd3: q <= id[31:24];
                R_IDENT_CAPS: q <= 8'hC0;
                R_IDENT_CAPS2: q <= 8'h02;
                R_IDENT_CONTRACT: q <= 8'h02;
                R_IDENT_BUILD: q <= build[7:0];
                R_IDENT_BUILD + 12'd1: q <= build[15:8];
                R_IDENT_BUILD + 12'd2: q <= build[23:16];
                R_IDENT_BUILD + 12'd3: q <= build[31:24];
                R_CPS_IRQ_IRQ_EN: q <= irq_en;
                R_CPS_IRQ_IRQ_CAUSE: q <= cause;
                R_CPS_DDR_CAL_DDR_CAL0: q <= ddr_cal[7:0];
                R_CPS_DDR_CAL_DDR_CAL0 + 12'd1: q <= ddr_cal[15:8];
                R_CPS_DDR_CAL_DDR_CAL0 + 12'd2: q <= ddr_cal[23:16];
                R_CPS_DDR_CAL_DDR_CAL0 + 12'd3: q <= ddr_cal[31:24];
                R_CPS_DDR_CAL_DDR_CAL1: q <= ddr_cal[39:32];
                R_CPS_DDR_CAL_DDR_CAL1 + 12'd1: q <= ddr_cal[47:40];
                R_CPS_DDR_CAL_DDR_CAL1 + 12'd2: q <= ddr_cal[55:48];
                R_CPS_DDR_CAL_DDR_CAL1 + 12'd3: q <= ddr_cal[63:56];
                R_CPS_MACHINE_CTRL: q <= ctrl_r;
                R_CPS_MACHINE_OPT: q <= opt_r;
                R_CPS_MACHINE_PADCFG: q <= {7'd0, swap_r};
                R_CPS_MACHINE_VMODE: q <= {7'd0, v60_r};
                R_CPS_MACHINE_STATUS: q <= status;
                R_CPS_MACHINE_AUD_GAIN: q <= gain_r;
                R_CPS_FW_FW_SUM: q <= fw_sum[7:0];   R_CPS_FW_FW_SUM + 12'd1: q <= fw_sum[15:8];
                R_CPS_NV_NV_ADDR: q <= nva_r;
                R_CPS_NV_NV_DATA: q <= nv_rdata;
                R_CPS_NV_NV_GO: q <= {7'd0, nv_busy};
                R_CPS_MACHINE_GFX_EN: q <= {4'd0, gfx_r};
                R_CPS_DIAL_DIAL: q <= {4'd0, dial_r};
                R_CPS_PAD_PAD1: q <= pad1_r[7:0];
                R_CPS_PAD_PAD1 + 12'd1: q <= pad1_r[15:8];
                R_CPS_PAD_PAD2: q <= pad2_r[7:0];
                R_CPS_PAD_PAD2 + 12'd1: q <= pad2_r[15:8];
                R_CPS_VIDEO_FB_LATEST: q <= fb_latest;
                R_CPS_VIDEO_FRAME_SEQ: q <= fb_seq;
                R_CPS_VIDEO_FB_OVERRUNS: q <= fb_over[7:0];
                R_CPS_VIDEO_FB_OVERRUNS + 12'd1: q <= fb_over[15:8];
                R_CPS_VIDEO_FB_BASE: q <= base_r[7:0];   R_CPS_VIDEO_FB_BASE + 12'd1: q <= base_r[15:8];   R_CPS_VIDEO_FB_BASE + 12'd2: q <= base_r[23:16];   R_CPS_VIDEO_FB_BASE + 12'd3: q <= base_r[31:24];
                R_CPS_VIDEO_FB_STRIDE: q <= stride_r[7:0];   R_CPS_VIDEO_FB_STRIDE + 12'd1: q <= stride_r[15:8];   R_CPS_VIDEO_FB_STRIDE + 12'd2: q <= stride_r[23:16];   R_CPS_VIDEO_FB_STRIDE + 12'd3: q <= stride_r[31:24];
                R_CPS_VIDEO_SEEN_COLS: q <= seen_cols[7:0];   R_CPS_VIDEO_SEEN_COLS + 12'd1: q <= seen_cols[15:8];
                R_CPS_VIDEO_SEEN_LINES: q <= seen_lines[7:0]; R_CPS_VIDEO_SEEN_LINES + 12'd1: q <= seen_lines[15:8];
                R_CPS_MEM_ROM_BASE: q <= rom_r[7:0];   R_CPS_MEM_ROM_BASE + 12'd1: q <= rom_r[15:8];   R_CPS_MEM_ROM_BASE + 12'd2: q <= rom_r[23:16];   R_CPS_MEM_ROM_BASE + 12'd3: q <= rom_r[31:24];
                R_CPS_MEM_SND_OFF: q <= snd_r[7:0];   R_CPS_MEM_SND_OFF + 12'd1: q <= snd_r[15:8];   R_CPS_MEM_SND_OFF + 12'd2: q <= snd_r[23:16];   R_CPS_MEM_SND_OFF + 12'd3: q <= snd_r[31:24];
                R_CPS_MEM_QSND_OFF: q <= qsnd_o_r[7:0];   R_CPS_MEM_QSND_OFF + 12'd1: q <= qsnd_o_r[15:8];   R_CPS_MEM_QSND_OFF + 12'd2: q <= qsnd_o_r[23:16];   R_CPS_MEM_QSND_OFF + 12'd3: q <= qsnd_o_r[31:24];
                R_CPS_MEM_GFX_OFF: q <= gfx_o_r[7:0];   R_CPS_MEM_GFX_OFF + 12'd1: q <= gfx_o_r[15:8];   R_CPS_MEM_GFX_OFF + 12'd2: q <= gfx_o_r[23:16];   R_CPS_MEM_GFX_OFF + 12'd3: q <= gfx_o_r[31:24];
                R_CPS_MEM_VRAM_BASE: q <= vram_r[7:0];   R_CPS_MEM_VRAM_BASE + 12'd1: q <= vram_r[15:8];   R_CPS_MEM_VRAM_BASE + 12'd2: q <= vram_r[23:16];   R_CPS_MEM_VRAM_BASE + 12'd3: q <= vram_r[31:24];
                R_CPS_MEM2_SCR_OFF: q <= scr_o_r[7:0];   R_CPS_MEM2_SCR_OFF + 12'd1: q <= scr_o_r[15:8];   R_CPS_MEM2_SCR_OFF + 12'd2: q <= scr_o_r[23:16];   R_CPS_MEM2_SCR_OFF + 12'd3: q <= scr_o_r[31:24];
                R_CPS_MEM2_FW_OFF: q <= fw_o_r[7:0];   R_CPS_MEM2_FW_OFF + 12'd1: q <= fw_o_r[15:8];   R_CPS_MEM2_FW_OFF + 12'd2: q <= fw_o_r[23:16];   R_CPS_MEM2_FW_OFF + 12'd3: q <= fw_o_r[31:24];
                R_CPS_WIN_X0: q <= x0_r[7:0];   R_CPS_WIN_X0 + 12'd1: q <= {6'd0, x0_r[9:8]};
                R_CPS_WIN_Y0: q <= y0_r[7:0];   R_CPS_WIN_Y0 + 12'd1: q <= {6'd0, y0_r[9:8]};
                R_CPS_PROBE_PR_SNAP: q <= {7'd0, probe_busy};
                default: if (off >= R_CPS_PROBE_PR && off < R_CPS_PROBE_PR + 12'd40) q <= probe[{off[5:0], 3'b000} +: 8];
                         else if (off >= R_CPS_M68_M68 && off < R_CPS_M68_M68 + 12'd56) q <= m68[{off[5:0] - R_CPS_M68_M68[5:0], 3'b000} +: 8];
                         else if (off >= R_CPS_ST_ST_CNT && off < R_CPS_ST_ST_CNT + 12'd64) q <= st_cnt[8 * (off - R_CPS_ST_ST_CNT) +: 8];
                         else if (off >= R_CPS_HDR_HDR && off < R_CPS_HDR_HDR + 12'd64) q <= hdr_rdata;
            endcase
        end
    end
endmodule
