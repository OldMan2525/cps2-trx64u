// Shared part of the two full-machine harnesses: the .rom, the reference image (jtframe's SDRAM layout), the bus checker, the
// trace, the frame capture. Output goes to a directory outside the repository (frames of a real game never enter it).
#pragma once
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <string>
#include <vector>
#include <map>
#include "verilated.h"

typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
#define FATAL(...) do { printf("FATAL: "); printf(__VA_ARGS__); printf("\n"); exit(1); } while (0)

struct Opt {
    const char *rom = 0; std::string out; int frames = 60, ppm = 10, lat = 3, latmin = 22, latrnd = 30, dirty = 0, vram_at = -1;
    void parse(int argc, char **argv) {
        for (int i = 1; i < argc; i++) {
            std::string a = argv[i];
            auto next = [&]() { if (i + 1 >= argc) FATAL("%s needs a value", a.c_str()); return argv[++i]; };
            if (a == "--rom") rom = next(); else if (a == "--out") out = next(); else if (a == "--frames") frames = atoi(next());
            else if (a == "--ppm") ppm = atoi(next()); else if (a == "--lat") lat = atoi(next()); else if (a == "--latmin") latmin = atoi(next());
            else if (a == "--latrnd") latrnd = atoi(next()); else if (a == "--dirty") dirty = 1; else if (a == "--vram-at") vram_at = atoi(next());
            else if (a[0] != '+') FATAL("unknown option %s", a.c_str());
        }
        if (!rom || out.empty()) FATAL("usage: --rom FILE --out DIR [--frames N] [--ppm N]");
    }
};

// ---- the .rom: 64 header bytes, then maincpu | audiocpu | qsound | gfx (dump order) | firmware (jtcps2's MRA, header entries 0-3 = the starts of the last four in KB)
struct Rom {
    std::vector<u8> file, main, sndr, qs, gfx, fw, ram0;
    u8 hdr[64];
    const u8 *pay; u32 len, snd, qsnd, gfxo, fwo;
    static const u32 PIECE = 0x800000;
    void load(const char *path) {
        FILE *f = fopen(path, "rb"); if (!f) FATAL("cannot open %s", path);
        fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
        if (n < 64 + 4096) FATAL("%s is too small", path);
        file.resize(n); if (fread(file.data(), 1, n, f) != (size_t)n) FATAL("read error"); fclose(f);
        memcpy(hdr, file.data(), 64); pay = file.data() + 64; len = n - 64;
        auto e = [&](int k) { return (u32)(hdr[2 * k] | hdr[2 * k + 1] << 8) << 10; };
        snd = e(0); qsnd = e(1); gfxo = e(2); fwo = e(3);
        if (!snd || snd > qsnd || qsnd > gfxo || gfxo >= fwo || fwo + 0x2000 > len) FATAL("header regions do not fit: snd %X qsound %X gfx %X firmware %X payload %X", snd, qsnd, gfxo, fwo, len);
        auto part = [&](std::vector<u8> &v, u32 a, u32 b, u32 size) { v.assign(size, 0); if (b - a > size) FATAL("region too large"); memcpy(v.data(), pay + a, b - a); };
        part(main, 0, snd, 0x400000); part(sndr, snd, qsnd, 0x80000); part(qs, qsnd, gfxo, 0x800000); part(gfx, gfxo, fwo, 0x2000000); part(fw, fwo, fwo + 0x2000, 0x2000);
        gfx_len = fwo - gfxo;
        printf("rom: main %u KB, Z80 %u KB, QSound %u KB, gfx %u KB; key", snd >> 10, (qsnd - snd) >> 10, (gfxo - qsnd) >> 10, gfx_len >> 10);
        for (int i = 44; i < 64; i++) printf(" %02X", hdr[i]);
        printf("\n");
    }
    u32 gfx_len = 0;
    // MAME's cps2 unshuffle, what the app's loader does: in every 2 MB the first 8 bytes of each 16 go to the lower MB, the others to the upper one
    static void natural(const u8 *dump, u8 *nat, u32 len) {
        for (u32 b = 0; b < len; b += 0x200000)
            for (u32 k = 0; k < 0x20000; k++) { memcpy(nat + b + 8 * k, dump + b + 16 * k, 8); memcpy(nat + b + 0x100000 + 8 * k, dump + b + 16 * k + 8, 8); }
    }
    static u16 le16(const std::vector<u8> &m, u32 a) { return m[a] | m[a + 1] << 8; }
    static u32 le32(const std::vector<u8> &m, u32 a) { return m[a] | m[a + 1] << 8 | m[a + 2] << 16 | (u32)m[a + 3] << 24; }
};

// ---- SHA-256 of a buffer, hex
static inline std::string sha256(const u8 *d, size_t n) {
    static const u32 K[64] = {
        0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
        0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
        0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
        0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
    u32 h[8] = {0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
    std::vector<u8> m(d, d + n); m.push_back(0x80); while (m.size() % 64 != 56) m.push_back(0);
    for (int i = 7; i >= 0; i--) m.push_back((u8)(((u64)n * 8) >> (8 * i)));
    auto ror = [](u32 x, int s) { return (x >> s) | (x << (32 - s)); };
    for (size_t o = 0; o < m.size(); o += 64) {
        u32 w[64]; for (int i = 0; i < 16; i++) w[i] = (u32)m[o+4*i] << 24 | m[o+4*i+1] << 16 | m[o+4*i+2] << 8 | m[o+4*i+3];
        for (int i = 16; i < 64; i++) w[i] = w[i-16] + (ror(w[i-15],7) ^ ror(w[i-15],18) ^ (w[i-15] >> 3)) + w[i-7] + (ror(w[i-2],17) ^ ror(w[i-2],19) ^ (w[i-2] >> 10));
        u32 v[8]; memcpy(v, h, sizeof(v));
        for (int i = 0; i < 64; i++) {
            u32 t1 = v[7] + (ror(v[4],6) ^ ror(v[4],11) ^ ror(v[4],25)) + ((v[4] & v[5]) ^ (~v[4] & v[6])) + K[i] + w[i];
            u32 t2 = (ror(v[0],2) ^ ror(v[0],13) ^ ror(v[0],22)) + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
            for (int k = 7; k > 0; k--) v[k] = v[k-1];
            v[4] += t1; v[0] = t1 + t2;
        }
        for (int i = 0; i < 8; i++) h[i] += v[i];
    }
    char s[65]; for (int i = 0; i < 8; i++) snprintf(s + 8 * i, 9, "%08x", h[i]);
    return s;
}

static inline void write_file(const std::string &p, const u8 *d, size_t n, const char *head = 0) {
    FILE *f = fopen(p.c_str(), "wb"); if (!f) FATAL("cannot write %s", p.c_str());
    if (head) fputs(head, f); fwrite(d, 1, n, f); fclose(f);
}

enum { B_RAM, B_VRAM, B_MAIN, B_SND, B_ORAM, B_OBJ, B_SCR, NBUS };
static const char *const bus_name[NBUS] = {"ram", "vram", "main", "snd", "oram", "obj", "scr"};

// ---- everything that watches the probe ports; step() is called with the values before a rising edge of clk48
template <class T> struct Monitor {
    T *t; const Rom *rom; const Opt *o;
    const u8 *vram_mem = 0;                                // the 256 KB of video RAM in the harness's memory model (--vram-at)
    std::vector<u8> ram;                                   // shadow of RAM + VRAM (the 2 MB window of bank0 at 4 MB)
    FILE *trace, *hashes;
    // video
    static const int W = 384, H = 224;
    u8 img[W * H * 3]; int x = 0, y = -1; bool in_frame = false, have = false, lh = false, lv = false;
    int frame = 0, max_w = 0, max_h = 0;
    // counters
    u64 cyc = 0, bad[NBUS] = {0}, checked[NBUS] = {0}, acc[NBUS] = {0}, last_frame_cyc = 0;
    u32 prev_addr[NBUS]; bool prev_cs[NBUS] = {0}; int listed[NBUS] = {0}, bad_listed[NBUS] = {0};
    u32 f_vw = 0, f_ww = 0, f_pal = 0, f_acc[NBUS] = {0};
    bool p_wr = false, p_pal = false; u64 p_reg = ~0ull; int reg_listed = 0; std::map<int, u16> regs;
    time_t t0;
    // wait: clocks from a new request to its first ok; lost: the request was replaced before ok came
    u64 wsum[NBUS] = {0}, wn[NBUS] = {0}, wmax[NBUS] = {0}, lost[NBUS] = {0}, t_req[NBUS] = {0}; bool open_[NBUS] = {0};
    bool p_hb = true; u32 f_cut = 0; u64 cut[3] = {0}, lines = 0;
    bool p_sb = false; u64 sb_t = 0, sb_sum = 0, sb_n = 0, sb_max = 0;
    bool p_dc = false; u64 dma_cut = 0;
    bool p_os = false; u64 obj_late = 0, obj_lines = 0, whit[NBUS] = {0};
    // the sound: every sample byte the DSP takes against the ROM; with the synthetic .rom also the samples that come out (one consecutive byte per 24 kHz period and side)
    u64 q_reads = 0, q_bad = 0, q_wait = 0, q_wmax = 0, q_w = 0, s_n = 0, s_bad = 0, s_nz = 0; bool p_smp = false; int s_k[2] = {-1, -1}; bool synth = false;
    void dsp() {                                           // before every rising edge of clk96
        if (t->o_rst_game) return;
        if (t->o_qsnd_cs && !t->o_qsnd_ok) { q_wait++; if (++q_w > q_wmax) q_wmax = q_w; } else q_w = 0;
        if (t->o_qsnd_cs && t->o_dsp_ph1) {
            q_reads++;
            if (!t->o_qsnd_ok || (t->o_qsnd_data != rom->qs[t->o_qsnd_addr] && t->o_qsnd_addr < rom->gfxo - rom->qsnd)) { if (q_bad++ < 5) fprintf(trace, "BADDATA qsnd addr %06X got %02X expected %02X ok %d\n", (unsigned)t->o_qsnd_addr, t->o_qsnd_data, rom->qs[t->o_qsnd_addr], (int)t->o_qsnd_ok); }
        }
        b_c++; if (t->o_dsp_base) { if (b_l++ < 30) fprintf(trace, "base after %d clk96\n", b_c); b_c = 0; }
        if (t->o_smp && !p_smp) {
            s_n++;
            int v[2] = {(u16)t->o_qs_l, (u16)t->o_qs_r};
            if (v[0] || v[1]) s_nz++;
            if (s_n < 24) fprintf(trace, "smp %d L %04X R %04X\n", (int)s_n, v[0], v[1]);
            if (synth) for (int i = 0; i < 2; i++) {
                const u32 bank = i ? 15 : 7, off = (0x100 + 0x2000 * bank) & 0xFFFF;
                auto exp = [&](int k) { return rom->qs[bank << 16 | ((off + k) & 0xFFFF)] << 8; };
                if (s_k[i] < 0) { if (s_nz > 3) { for (int k = 0; k < 4096 && s_k[i] < 0; k++) if (exp(k) == v[i] && exp(k - 1) == s_last[i]) s_k[i] = k; if (s_k[i] < 0) s_bad++; } }
                else { s_k[i]++; if (exp(s_k[i]) != v[i]) { if (s_bad++ < 5) fprintf(trace, "SOUND side %d sample %d: %04X expected %04X\n", i, s_k[i], v[i], exp(s_k[i])); s_k[i] = -1; } }
                s_last[i] = v[i];
            }
        }
        p_smp = t->o_smp;
    }
    int s_last[2] = {0, 0};
    int b_c = 0, b_l = 0;
    bool p_ot = false; int ob_t = 0, ob_c = 0, ob_tmax = 0, ob_cmax = 0, ob_list = 0;

    void init(T *top, const Rom *r, const Opt *op) {
        t = top; rom = r; o = op; ram.assign(0x200000, 0); synth = strstr(op->rom, "synthetic") != 0;
        trace = fopen((o->out + "/trace.txt").c_str(), "w"); hashes = fopen((o->out + "/hashes.txt").c_str(), "w");
        if (!trace || !hashes) FATAL("cannot write in %s", o->out.c_str());
        fprintf(hashes, "# frame sha256(game RGB888) sha256(game RGB565) sha256(frame buffer RGB565 or -)\n");
        memset(img, 0, sizeof(img)); t0 = time(0);
    }
    void check(int b, bool cs, bool ok, u32 addr, u32 got, u32 exp, bool in_range) {
        if (cs && (!prev_cs[b] || addr != prev_addr[b])) {
            acc[b]++; f_acc[b]++;
            if (open_[b]) lost[b]++;
            open_[b] = true; t_req[b] = cyc;
            if (listed[b] < 40) { fprintf(trace, "bus %-5s #%02d addr %06X  cyc %llu\n", bus_name[b], listed[b], addr, (unsigned long long)cyc); listed[b]++; }
        }
        prev_cs[b] = cs; prev_addr[b] = addr;
        if (!cs && open_[b]) { open_[b] = false; lost[b]++; }
        if (cs && ok && open_[b]) { u64 w = cyc - t_req[b]; open_[b] = false; if (w <= 1) whit[b]++; wsum[b] += w; wn[b]++; if (w > wmax[b]) wmax[b] = w; }
        if (!cs || !ok || !in_range) return;
        checked[b]++;
        if (got != exp) {
            bad[b]++;
            if (bad_listed[b] < 20) { fprintf(trace, "BADDATA %-5s addr %06X got %08X expected %08X frame %d cyc %llu\n", bus_name[b], addr, got, exp, frame, (unsigned long long)cyc); bad_listed[b]++; }
        }
    }
    void buses() {
        u32 ra = t->o_ram_addr; bool is_v = (ra >> 17) == 0 || (ra >> 17) == 4, is_w = (ra >> 18) == 3;        // ram_addr[20:18]==0: VRAM, 4: object RAM, [20:19]==3: work RAM
        bool wr = t->o_ram_cs && t->o_ram_we;
        if (wr && t->o_ram_ok && (is_v || is_w)) {
            if (!(t->o_ram_dsn & 1)) ram[2 * ra] = t->o_ram_din;
            if (!(t->o_ram_dsn & 2)) ram[2 * ra + 1] = t->o_ram_din >> 8;
            if (!p_wr) { if (is_v) f_vw++; else f_ww++; }
        }
        p_wr = wr && t->o_ram_ok;
        check(B_RAM, t->o_ram_cs && !t->o_ram_we, t->o_ram_ok, ra, t->o_ram_data, Rom::le16(ram, 2 * ra), is_v || is_w);
        u32 a = t->o_vram_addr; check(B_VRAM, t->o_vram_cs, t->o_vram_ok, a, t->o_vram_data, Rom::le16(ram, 2 * a), true);
        a = t->o_main_addr; check(B_MAIN, t->o_main_cs, t->o_main_ok, a, t->o_main_data, Rom::le16(rom->main, 2 * a), true);
        a = t->o_snd_addr; check(B_SND, t->o_snd_cs, t->o_snd_ok, a, t->o_snd_data, rom->sndr[a], true);
        a = t->o_oram_addr; check(B_ORAM, t->o_oram_cs, t->o_oram_ok, a, t->o_oram_data, Rom::le16(ram, 0x100000 + 2 * a), true);
        a = t->o_obj_addr; check(B_OBJ, t->o_obj_cs, t->o_obj_ok, a, t->o_obj_data, Rom::le32(rom->gfx, 4 * a), true);
        a = t->o_scr_addr; check(B_SCR, t->o_scr_cs, t->o_scr_ok, a, t->o_scr_data, Rom::le32(rom->gfx, Rom::PIECE + 4 * a), true);
        // register writes of the 68000
        bool a_sel = t->o_ppu1_cs && t->o_reg_dsn != 3, b_sel = t->o_ppu2_cs && t->o_reg_dsn != 3;
        u64 key = (a_sel || b_sel) ? ((u64)a_sel << 40 | (u64)t->o_reg_addr << 20 | t->o_reg_data) : ~0ull;
        if (key != p_reg && key != ~0ull) {
            int off = (a_sel ? 0x100 : 0x140) + 2 * t->o_reg_addr; u16 v = t->o_reg_data;
            bool changed = !regs.count(off) || regs[off] != v; regs[off] = v;
            if (changed && reg_listed < 600) { fprintf(trace, "reg %s 800%03X <= %04X  frame %d\n", a_sel ? "CPS-A" : "CPS-B", off, v, frame); reg_listed++; }
        }
        p_reg = key;
        if (!t->o_scr_hb && p_hb && t->o_lvbl) {        // the moment jtcps1_scroll takes the finished buffer
            lines++;
            if (t->o_scr_busy) { f_cut++; cut[t->o_scr_layer == 1 ? 0 : t->o_scr_layer == 2 ? 1 : 2]++; }
        }
        p_hb = t->o_scr_hb;
        if (t->o_dma_cut && !p_dc) dma_cut++;
        p_dc = t->o_dma_cut;
        if (t->o_scr_busy && !p_sb) sb_t = cyc;
        if (!t->o_scr_busy && p_sb) { u64 d = cyc - sb_t; sb_sum += d; sb_n++; if (d > sb_max) sb_max = d; }
        p_sb = t->o_scr_busy;
        if (t->o_obj_tile && !p_ot) ob_t++;
        p_ot = t->o_obj_tile;
        if (t->o_obj_busy) ob_c++;
        if (synth && Rom::le16(ram, 0x180000 + 0x9010) != 0x600D) ob_t = ob_c = 0;      // the table is not there yet: 1024 sprites at 0,0
        if (t->o_obj_start && !p_os) { if (t->o_lvbl && ob_t > ob_tmax) ob_tmax = ob_t; if (t->o_lvbl && ob_c > ob_cmax) ob_cmax = ob_c; if (ob_c > 2900 && ob_list++ < 20) fprintf(trace, "objline frame %d tiles %d clocks %d\n", frame, ob_t, ob_c); ob_t = ob_c = 0; }
        if (t->o_obj_start && !p_os && t->o_lvbl) { obj_lines++; if (t->o_obj_busy && !(synth && Rom::le16(ram, 0x180000 + 0x9010) != 0x600D)) obj_late++; }
        p_os = t->o_obj_start;
        if (t->o_pal_wr && !p_pal) f_pal++;
        p_pal = t->o_pal_wr;
    }
    // returns true when a game frame has just been completed AND the next one has started (the frame writer is done by then): the caller adds its picture
    bool video() {
        if (!t->o_pxl_cen) return false;
        bool h = t->o_lhbl, v = t->o_lvbl, done = false;
        if (v && !lv) { done = have; in_frame = true; y = -1; }
        if (in_frame && v && h && !lh) { y++; x = 0; if (y + 1 > max_h) max_h = y + 1; }
        if (in_frame && v && h) {
            if (x < W && y >= 0 && y < H) { u8 *p = &img[(y * W + x) * 3]; p[0] = t->o_red; p[1] = t->o_green; p[2] = t->o_blue; }
            x++; if (x > max_w) max_w = x;
        }
        if (!v && lv && in_frame) { have = true; in_frame = false; }
        lh = h; lv = v;
        return done;
    }
    static void ppm565(const std::string &p, const u16 *s) {
        std::vector<u8> rgb(W * H * 3);
        for (int i = 0; i < W * H; i++) { u16 c = s[i]; int r = c >> 11, g = (c >> 5) & 63, b = c & 31; rgb[3*i] = r << 3 | r >> 2; rgb[3*i+1] = g << 2 | g >> 4; rgb[3*i+2] = b << 3 | b >> 2; }
        write_file(p, rgb.data(), rgb.size(), "P6\n384 224\n255\n");
    }
    // img must be the completed frame: call at the cycle video() returned true (the first pixels of the next frame have at most begun)
    void frame_done(const u16 *fb) {
        std::vector<u16> g5(W * H);
        for (int i = 0; i < W * H; i++) g5[i] = (img[3*i] >> 3) << 11 | (img[3*i+1] >> 2) << 5 | img[3*i+2] >> 3;
        char n[64];
        snprintf(n, sizeof(n), "/frames/g_%05d.rgb", frame); write_file(o->out + n, img, sizeof(img));
        if (fb) { snprintf(n, sizeof(n), "/frames/fb_%05d.565", frame); write_file(o->out + n, (const u8 *)fb, W * H * 2); }
        fprintf(hashes, "%d %s %s %s\n", frame, sha256(img, sizeof(img)).c_str(), sha256((const u8 *)g5.data(), W * H * 2).c_str(), fb ? sha256((const u8 *)fb, W * H * 2).c_str() : "-");
        fflush(hashes);
        if (frame == o->vram_at && vram_mem) {             // S13: what the board's "Save debug dump" reads at vram_base, and where the CPS-A registers put the tables
            snprintf(n, sizeof(n), "/vram_%d.bin", frame); write_file(o->out + n, vram_mem, 0x40000);
            char r[300];
            int len = snprintf(r, sizeof(r), "obj_base %04X\nvram1 %04X\nvram2 %04X\nvram3 %04X\npal_base %04X\npage_en %04X\nlayer_ctrl %04X\nppu_ctrl %04X\n", (unsigned)t->o_obj_base,
                               (unsigned)t->o_vram1, (unsigned)t->o_vram2, (unsigned)t->o_vram3, (unsigned)t->o_pal_base, (unsigned)t->o_pal_page_en, (unsigned)t->o_layer_ctrl, (unsigned)t->o_ppu_ctrl);
            snprintf(n, sizeof(n), "/vram_%d.regs", frame); write_file(o->out + n, (const u8 *)r, len);
        }
        if (o->ppm && frame % o->ppm == 0) {
            snprintf(n, sizeof(n), "/game_%05d.ppm", frame); write_file(o->out + n, img, sizeof(img), "P6\n384 224\n255\n");
            if (fb) { snprintf(n, sizeof(n), "/fb_%05d.ppm", frame); ppm565(o->out + n, fb); }
        }
        u64 badsum = 0; for (int b = 0; b < NBUS; b++) badsum += bad[b];
        fprintf(trace, "FRAME %d: vram_wr %u wram_wr %u dma_rd %u pal_wr %u obj %u scr %u oram %u | game %02X layer %04X masks %08X pal_base %04X page_en %02X obj %04X scr %04X %04X %04X ctrl %04X bank %04X/%04X | scroll lines cut %u | bad %llu\n",
                frame, f_vw, f_ww, f_acc[B_VRAM], f_pal, f_acc[B_OBJ], f_acc[B_SCR], f_acc[B_ORAM], t->o_game, t->o_layer_ctrl, t->o_masks, t->o_pal_base, t->o_pal_page_en,
                t->o_obj_base, t->o_vram1, t->o_vram2, t->o_vram3, t->o_ppu_ctrl, t->o_bank_offset, t->o_bank_mask, f_cut, (unsigned long long)badsum);
        fflush(trace);
        f_vw = f_ww = f_pal = f_cut = 0; memset(f_acc, 0, sizeof(f_acc));
        frame++;
        last_frame_cyc = cyc;
        double s = difftime(time(0), t0);
        if (frame <= 3 || frame % 10 == 0) printf("frame %d/%d  %.1f s, %.2f s/frame, about %.0f min left  bad bus reads %llu\n", frame, o->frames, s, s / frame, s / frame * (o->frames - frame) / 60, (unsigned long long)badsum), fflush(stdout);
    }
    void step() {
        cyc++;
        if (cyc - last_frame_cyc > 20000000) FATAL("no picture for 20 M clocks (reset %d)", (int)t->o_rst_game);
    }
    void finish() {
        fprintf(trace, "SUMMARY: frames %d, picture %d x %d\n", frame, max_w, max_h);
        printf("done: %d frames, picture %d x %d\n", frame, max_w, max_h);
        for (int b = 0; b < NBUS; b++) {
            char s[200];
            snprintf(s, sizeof(s), "bus %-5s accesses %10llu  WRONG %llu  wait clk48 avg %.1f max %llu  abandoned %llu  answered in 1 clock %.1f %%", bus_name[b], (unsigned long long)acc[b], (unsigned long long)bad[b],
                     wn[b] ? (double)wsum[b] / wn[b] : 0.0, (unsigned long long)wmax[b], (unsigned long long)lost[b], wn[b] ? 100.0 * whit[b] / wn[b] : 0.0);
            fprintf(trace, "SUMMARY %s\n", s); printf("%s\n", s);
        }
        char s[200];
        snprintf(s, sizeof(s), "scroll engine: %llu of %llu picture lines not finished in time (stopped in layer 1/2/3: %llu/%llu/%llu)", (unsigned long long)(cut[0] + cut[1] + cut[2]),
                 (unsigned long long)lines, (unsigned long long)cut[0], (unsigned long long)cut[1], (unsigned long long)cut[2]);
        fprintf(trace, "SUMMARY %s\n", s); printf("%s\n", s);
        snprintf(s, sizeof(s), "tile row DMA: %llu loads cut by the next line (> 0 = stale tiles, seen as a band)", (unsigned long long)dma_cut);
        fprintf(trace, "SUMMARY %s\n", s); printf("%s\n", s);
        snprintf(s, sizeof(s), "scroll engine time per line, clk48 (a video line is 3072): avg %llu max %llu", (unsigned long long)(sb_n ? sb_sum / sb_n : 0), (unsigned long long)sb_max);
        fprintf(trace, "SUMMARY %s\n", s); printf("%s\n", s);
        snprintf(s, sizeof(s), "sprite engine: still busy at the next line's start on %llu of %llu picture lines; most tiles on a line %d, longest line %d clk48", (unsigned long long)obj_late, (unsigned long long)obj_lines, ob_tmax, ob_cmax);
        fprintf(trace, "SUMMARY %s\n", s); printf("%s\n", s);
        snprintf(s, sizeof(s), "QSound: DSP sample reads %llu WRONG %llu, waited clk96 avg %.1f max %llu; output periods %llu (%llu not silent), out of sequence %llu", (unsigned long long)q_reads, (unsigned long long)q_bad,
                 q_reads ? (double)q_wait / q_reads : 0.0, (unsigned long long)q_wmax, (unsigned long long)s_n, (unsigned long long)s_nz, (unsigned long long)s_bad);
        fprintf(trace, "SUMMARY %s\n", s); printf("%s\n", s);
        if (synth) {
            auto wr = [&](u32 a) { return Rom::le16(ram, 0x180000 + a); };
            bool ok = wr(0x9010) == 0x600D && wr(0x900C) == 0x600D && wr(0x9008) == 0 && wr(0x9000) && wr(0x9004);
            snprintf(s, sizeof(s), "test program %s: end %04X, Z80 answer %04X, errors %u, vblank interrupts %u, raster interrupts %u", ok ? "PASS" : "FAIL", wr(0x9010), wr(0x900C), wr(0x9008), wr(0x9000), wr(0x9004));
            fprintf(trace, "SUMMARY %s\n", s); printf("%s\n", s);
        }
        fclose(trace); fclose(hashes);
    }
};
