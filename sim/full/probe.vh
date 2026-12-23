// what both sim tops show the C++ harness, taken by hierarchical name from jtcps2_game (`G), plus the video timing alignment.
// `G = the jtcps2_game instance, `GCLK = clk48. Included inside the module body.
assign o_rst_game = `G.rst;
assign o_pxl_cen  = `G.pxl_cen;
assign o_red = `G.red;  assign o_green = `G.green;  assign o_blue = `G.blue;
assign o_lhbl = `G.LHBL; assign o_lvbl = `G.LVBL;
assign o_ram_cs = `G.ram_cs;     assign o_ram_we = `G.ram_we;    assign o_ram_addr = `G.ram_addr;  assign o_ram_din = `G.ram_din;
assign o_ram_dsn = `G.ram_dsn;   assign o_ram_ok = `G.ram_ok;    assign o_ram_data = `G.ram_data;
assign o_vram_cs = `G.vram_cs;   assign o_vram_addr = `G.vram_addr; assign o_vram_ok = `G.vram_ok; assign o_vram_data = `G.vram_data;
assign o_main_cs = `G.main_cs;   assign o_main_addr = `G.main_addr; assign o_main_ok = `G.main_ok; assign o_main_data = `G.main_data;
assign o_snd_cs = `G.snd_cs;     assign o_snd_addr = `G.snd_addr;   assign o_snd_ok = `G.snd_ok;   assign o_snd_data = `G.snd_data;
assign o_qsnd_cs = `G.qsnd_cs;   assign o_qsnd_addr = `G.qsnd_addr; assign o_qsnd_ok = `G.qsnd_ok; assign o_qsnd_data = `G.qsnd_data;
assign o_oram_cs = `G.oram_cs;   assign o_oram_addr = `G.oram_addr; assign o_oram_ok = `G.oram_ok; assign o_oram_data = `G.oram_data;
assign o_obj_cs = `G.rom0_cs;    assign o_obj_addr = {`G.rom0_bank, `G.obj_addr}; assign o_obj_ok = `G.rom0_ok; assign o_obj_data = `G.rom0_data;
assign o_dsp_ph1 = `G.u_sound.u_dsp16.ph1;
assign o_dsp_base = `G.u_sound.base_sample;
assign o_smp = `G.u_sound.u_dspcen.cnt == 14'd8;          // once per 24 kHz period
assign o_qs_l = `G.qsnd_l;       assign o_qs_r = `G.qsnd_r;
assign o_op = `G.u_main.FC[1:0] == 2'b10 && !`G.u_main.ASn && `G.u_main.rom_cs; assign o_dtackn = `G.u_main.DTACKn;
assign o_cpu_din = `G.u_main.cpu_din; assign o_cpu_a = {`G.u_main.A, 1'b0};
assign o_scr_cs = `G.scr_cs;     assign o_scr_addr = `G.scr_addr;   assign o_scr_ok = `G.scr_ok;   assign o_scr_data = `G.scr_data;
// CPU writes to CPS-A (ppu1) / CPS-B (ppu2) and the registers as jtcps1_mmr holds them
assign o_ppu1_cs = `G.u_video.u_mmr.ppu1_cs;  assign o_ppu2_cs = `G.u_video.u_mmr.ppu2_cs;
assign o_reg_addr = `G.u_video.u_mmr.addr;    assign o_reg_dsn = `G.u_video.u_mmr.dsn;    assign o_reg_data = `G.u_video.u_mmr.cpu_dout;
assign o_game = `G.u_video.u_mmr.game;        assign o_layer_ctrl = `G.u_video.u_mmr.layer_ctrl;
assign o_bank_offset = `G.u_video.u_mmr.bank_offset; assign o_bank_mask = `G.u_video.u_mmr.bank_mask;
assign o_pal_base = `G.u_video.u_mmr.pal_base; assign o_obj_base = `G.u_video.u_mmr.vram_obj_base;
assign o_vram1 = `G.u_video.u_mmr.vram1_base;  assign o_vram2 = `G.u_video.u_mmr.vram2_base;  assign o_vram3 = `G.u_video.u_mmr.vram3_base;
assign o_ppu_ctrl = `G.u_video.u_mmr.ppu_ctrl; assign o_pal_page_en = `G.u_video.u_mmr.pal_page_en;
assign o_masks = { `G.u_video.u_mmr.layer_mask3, `G.u_video.u_mmr.layer_mask2, `G.u_video.u_mmr.layer_mask1, `G.u_video.u_mmr.layer_mask0 };
assign o_pal_wr = `G.u_video.u_dma.pal_wr;
// a tile row load cut (patches/cps2-trx.patch, wire trx_cut)
assign o_dma_cut = `G.u_video.u_dma.trx_cut;   // TRX wire in the patch: with JTCPS1_DMA_EARLY a row unfinished when it starts, else the upstream cut
// the scroll engine (three layers into line buffers): still busy when the line buffer is chosen = that line is not shown
assign o_scr_busy = `G.u_video.u_scroll.busy;  assign o_scr_hb = !(`G.pxl_cen && `G.u_video.hdump == 9'd60);   // low for the clock in which the buffer to show is chosen (JTCPS1_SCR_LATE): the engine has to be done
  assign o_scr_layer = `G.u_video.u_scroll.st;
// the sprite engine still walking its table or drawing when the next line starts
assign o_obj_busy = !`G.u_video.u_obj.u_scan.done || !`G.u_video.u_obj.dr_idle;   assign o_obj_tile = `G.u_video.u_obj.u_draw.start && `G.u_video.u_obj.u_draw.idle;   assign o_obj_start = `G.u_video.u_obj.u_scan.start;
// The video timing has no reset (and runs at full clock while the reset holds pxl_cen): clear it while the machine is held, so
// that both modes release it in the same state and frame n means the same frame in both.
always @(negedge `GCLK) if (`G.rst) begin
    `G.u_video.u_timing.hdump <= 0;    `G.u_video.u_timing.vdump <= 0;
    `G.u_video.u_timing.vrender <= 0;  `G.u_video.u_timing.vrender1 <= 0;
    `G.u_video.u_timing.shVB <= 0;     `G.u_video.u_timing.HB <= 0;     `G.u_video.u_timing.VB <= 0;
end
