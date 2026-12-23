// Mode B: cps_core behind a model of the host's two DDR2 ports (the behaviour of cores/neogeo/sim/neo_ddr2.v: c_ wins, ready
// down a quarter of the clocks, reads answered in order latmin .. latmin+latrnd ui clocks later). The harness does what
// app/lib/cps2load.cc + cps2.cc do: hold, payload to DDR2 0x01200000 (graphics in natural order), region registers, 64 header bytes, release.
#include <memory>
#include <deque>
#include "Vsimb_top.h"
#include "sim.h"

static const u32 DDR_BASE = 0x01000000, DDR_BYTES = 0x04000000, W_ROM = 0x00200000, W_FB = 0x00100000, FB_STRIDE = 0x00040000, W_VRAM = 0x00000000;   // = app/lib/cps2load.h
enum { R_CTRL = 0x0A0, R_FW_SUM = 0x0B0, R_NV_ADDR = 0x0B4, R_NV_DATA, R_NV_GO, R_ROM_BASE = 0x0D0, R_SND_OFF = 0x0D4, R_QSND_OFF = 0x0D8, R_GFX_OFF = 0x0DC, R_VRAM_BASE = 0x0E0, R_SCR_OFF = 0x0E8, R_FW_OFF = 0x0EC, R_HDR = 0x200 };

struct Ddr {
    std::vector<u8> m;
    struct Rd { u8 d[16]; u64 due; bool c; };
    std::deque<Rd> q;
    u64 c_reads = 0;
    u64 cyc = 0, last_due = 0, reads = 0, writes = 0, oob = 0; u32 seed = 1; bool e_rdy_r = false;
    int rnd(int n) { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed % n; }
    void cmd(u32 word_addr, int c, const u32 *wd, u32 mask, bool is_c, const Opt &o) {
        u32 ba = word_addr << 1;
        if (ba < DDR_BASE || ba - DDR_BASE + 16 > DDR_BYTES) { if (oob++ < 10) printf("DDR2: address %08X outside the window\n", ba); ba = DDR_BASE; }
        u8 *p = &m[(ba - DDR_BASE) & ~15u];
        if (c == 1) {
            Rd r; memcpy(r.d, p, 16); u64 due = cyc + o.latmin + rnd(o.latrnd + 1); if (due <= last_due) due = last_due + 1;
            last_due = r.due = due; r.c = is_c; q.push_back(r); reads++; if (is_c) c_reads++;
        } else if (c == 0) {
            for (int k = 0; k < 16; k++) if (!(mask >> k & 1)) p[k] = wd[k / 4] >> (8 * (k & 3));
            writes++;
        }
    }
};

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Opt o; o.parse(argc, argv);
    Rom rom; rom.load(o.rom);
    if (rom.len > 0x02D00000) FATAL("payload larger than the app's 45 MB");
    auto top = std::make_unique<Vsimb_top>(); Vsimb_top *t = top.get();
    static Monitor<Vsimb_top> m; m.init(t, &rom, &o);
    Ddr d; d.m.assign(DDR_BYTES, 0);
    if (o.dirty) for (u32 i = 0; i < DDR_BYTES; i++) d.m[i] = (u8)d.rnd(256);      // the board's DDR2 holds leftovers
    memcpy(&d.m[W_ROM], rom.pay, rom.len);
    if (rom.gfx_len & 0x1FFFFF) FATAL("the graphics are not a multiple of 2 MB");
    Rom::natural(rom.pay + rom.gfxo, &d.m[W_ROM + rom.gfxo], rom.gfx_len);
    memcpy(m.ram.data(), &d.m[W_VRAM], 0x40000);                                   // the checker's RAM starts as the DDR2 does
    memcpy(m.ram.data() + 0x100000, &d.m[W_VRAM + 0x40000], 0x4000);
    std::vector<u16> fb(384 * 224);
    m.vram_mem = &d.m[W_VRAM];

    u64 t_clk = 0, t_ui = 0;            // time of the next edge, ps
    const u64 HC = 5208, HU = 6667;
    int ck = 0, uk = 0;
    bool mon = false;
    auto ready = [&]() { u8 r = d.e_rdy_r && !t->c_en; if (t->e_rdy != r) { t->e_rdy = r; t->eval(); } };
    auto frame_if_done = [&]() {
        if (!m.video()) return;
        u8 l = t->o_fb_latest;
        if (l & 0x80) {
            u32 base = W_FB + (l & 3) * FB_STRIDE;
            memcpy(fb.data(), &d.m[base], fb.size() * 2);
        } else memset(fb.data(), 0, fb.size() * 2);
        m.frame_done(fb.data());
    };
    // run until the next rising edge of the 48 MHz clock has happened
    auto cycle = [&]() {
        for (;;) {
            if (t_ui <= t_clk) {
                t_ui += HU;
                uk ^= 1;
                if (uk) {                                                       // DDR2 model at the rising edge: take commands as they stand before it
                    d.cyc++;
                    bool ct = t->c_en && t->c_rdy, et = t->e_en && t->e_rdy;
                    if (ct) d.cmd(t->c_addr, t->c_cmd, t->c_wdf_data.data(), t->c_wdf_mask, true, o);
                    if (et) d.cmd(t->e_addr, t->e_cmd, t->e_wdf_data.data(), t->e_wdf_mask, false, o);
                    t->ui_clk = 1; t->eval();
                    t->c_rdy = d.rnd(4) != 0; d.e_rdy_r = d.rnd(4) != 0;
                    t->c_rd_valid = 0; t->e_rd_valid = 0;
                    if (!d.q.empty() && d.cyc >= d.q.front().due) {
                        const Ddr::Rd &r = d.q.front();
                        for (int k = 0; k < 4; k++) t->rd_data[k] = Rom::le32(std::vector<u8>(r.d, r.d + 16), 4 * k);
                        if (r.c) t->c_rd_valid = 1; else t->e_rd_valid = 1;
                        d.q.pop_front();
                    }
                    t->eval(); ready();
                } else { t->ui_clk = 0; t->eval(); ready(); }
            } else {
                t_clk += HC;
                const int ph = ck; ck = (ck + 1) & 3;                           // 0: both clocks rise, 1: clk96 falls, 2: clk falls and clk96 rises, 3: clk96 falls
                if (ph == 0) {
                    if (mon) { m.step(); m.buses(); m.dsp(); frame_if_done(); }
                    t->clk = 1; t->clk96 = 1; t->eval(); ready();
                    return;
                }
                if (ph == 2) { if (mon) m.dsp(); t->clk = 0; t->clk96 = 1; } else t->clk96 = 0;
                t->eval(); ready();
            }
        }
    };
    auto wr = [&](u32 reg, u8 v) { t->cw_we = 1; t->cw_addr = reg; t->cw_wdata = v; cycle(); t->cw_we = 0; cycle(); };
    auto rd = [&](u32 reg) { t->cw_re = 1; t->cw_addr = reg; cycle(); t->cw_re = 0; cycle(); return (u8)t->cw_rdata; };
    auto wr32 = [&](u32 reg, u32 v) { for (int i = 0; i < 4; i++) wr(reg + i, v >> (8 * i)); };

    auto rd32 = [&](u32 reg) { u32 v = 0; for (int i = 0; i < 4; i++) v |= (u32)rd(reg + i) << (8 * i); return v; };
    // the EEPROM's 128 bytes through cps_nv
    auto nv = [&](int a, int w) { wr(R_NV_ADDR, a); if (w >= 0) wr(R_NV_DATA, w); wr(R_NV_GO, w >= 0); for (int i = 0; rd(R_NV_GO) & 1; i++) if (i > 100) FATAL("EEPROM port: busy does not end"); return rd(R_NV_DATA); };
    auto nv_check = [&](const char *when, bool write) {
        if (write) for (int i = 0; i < 128; i++) nv(i, (i * 37 + 11) & 255);
        for (int i = 0; i < 128; i++) if (nv(i, -1) != ((i * 37 + 11) & 255)) FATAL("EEPROM port (%s): byte %d wrong", when, i);
        printf("EEPROM port (%s): 128 bytes ok\n", when);
    };

    t->ui_rst = 1; for (int i = 0; i < 20; i++) cycle(); t->ui_rst = 0;
    wr(R_CTRL, 1);
    wr32(R_VRAM_BASE, DDR_BASE + W_VRAM);
    wr32(R_ROM_BASE, DDR_BASE + W_ROM);
    wr32(R_SND_OFF, rom.snd); wr32(R_QSND_OFF, rom.qsnd); wr32(R_GFX_OFF, rom.gfxo); wr32(R_SCR_OFF, rom.gfxo + Rom::PIECE); wr32(R_FW_OFF, rom.fwo);
    for (int i = 0; i < 64; i++) wr(R_HDR + i, rom.hdr[i]);
    for (int i = 0; i < 64; i++) if (rd(R_HDR + i) != rom.hdr[i]) FATAL("header byte %d did not reach the core", i);
    for (int i = 0; i < 100; i++) cycle();
    nv_check("held", true);
    wr(R_CTRL, 0);
    for (int i = 0; i < 100; i++) cycle();
    for (u64 i = 0; t->o_rst_game; i++) { cycle(); if (i > 400000) FATAL("the machine never left reset"); }
    { u16 sum = 0; for (u8 b : rom.fw) sum += b; const u16 got = rd(R_FW_SUM) | rd(R_FW_SUM + 1) << 8; if (got != sum) FATAL("DSP program sum %04X, the file's is %04X", got, sum); printf("DSP program loaded, sum %04X\n", got); }
    mon = true;
    while (m.frame < o.frames) cycle();
    m.finish();
    {
        wr(0x130, 1);
        for (int i = 0; i < 1000 && (rd(0x130) & 1); i++) cycle();
        static const char *const n[14] = { "fetch", "data", "bus now", "idle", "vrd asked", "vrd answered", "vrd address", "vrd data", "buses", "fetches", "int acks", "qsound l/r", "dsp reads/wait", "z80 reads/samples" };
        printf("probes:"); for (int i = 0; i < 14; i++) printf(" %s %08X%s", n[i], rd32(0x2A0 + 4 * i), i < 13 ? "," : "\n");
        if (!rd32(0x2A0 + 36)) FATAL("the 68000 probes saw no instruction fetch");
        mon = false;
        nv_check("running", false);
    }
    printf("DDR2: %llu reads, %llu writes, %llu outside the window; frame buffer overruns %u\n", (unsigned long long)d.reads, (unsigned long long)d.writes, (unsigned long long)d.oob, (unsigned)t->o_fb_over);
    printf("c_ port: %llu reads, %.0f per video line\n", (unsigned long long)d.c_reads, (double)d.c_reads / (262.0 * o.frames));
    t->final();
    return 0;
}
