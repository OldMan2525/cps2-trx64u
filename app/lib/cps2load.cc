// The CPS-2 .rom loader: see cps2load.h.
#include "cps2load.h"
#include "cps2_regs.h"
#include <stdio.h>
#include <string.h>

void cps_wr32(CoreIo *io, uint32_t reg, uint32_t v)
{
    for (int i = 0; i < 4; i++) {
        io->wr(reg + (uint32_t)i, (uint8_t)(v >> (8 * i)));
    }
}

uint32_t cps_rd32(CoreIo *io, uint32_t reg)
{
    uint32_t v = 0;
    for (int i = 0; i < 4; i++) {
        v |= (uint32_t)io->rd(reg + (uint32_t)i) << (8 * i);
    }
    return v;
}

static uint32_t le16(const uint8_t *p)
{
    return (uint32_t)p[0] | (uint32_t)p[1] << 8;
}

int cps_plan(const uint8_t *hdr, uint64_t file_size, CpsPlan *out, char *msg, int msglen)
{
    memset(out, 0, sizeof(*out));
    memcpy(out->hdr, hdr, 64);
    if (file_size < 64 + 0x200000) {
        snprintf(msg, msglen, "Not a CPS-2 .rom: %u bytes is too small", (unsigned)fs_size32(file_size));
        return 1;
    }
    if (file_size - 64 > CPS_ROM_MAX) {
        snprintf(msg, msglen, "This .rom is %u MB: the CPS-2 core holds %u MB", (unsigned)((file_size + (1u << 20) - 1) >> 20), (unsigned)(CPS_ROM_MAX >> 20));
        return 1;
    }
    out->payload = (uint32_t)(file_size - 64);
    const uint32_t a = le16(hdr + 0), q = le16(hdr + 2), g = le16(hdr + 4), w = le16(hdr + 6);
    if (a == 0xFFFF || q == 0xFFFF || g == 0xFFFF) {
        snprintf(msg, msglen, "Not a CPS-2 .rom: its header has no region offsets (make it from the game's MRA with the mra tool)");
        return 1;
    }
    if (w == 0xFFFF) {
        snprintf(msg, msglen, "Not a CPS-2 .rom: its header has no QSound program (a CPS-1 game? That is the CPS-1 core's)");
        return 1;
    }
    if (a == 0 || a > q || q > g || g >= w || (uint64_t)w << 10 > out->payload) {
        snprintf(msg, msglen, "Not a CPS-2 .rom: the header's regions (Z80 %u, QSound %u, graphics %u, DSP %u KB) do not fit a %u KB payload",
                 (unsigned)a, (unsigned)q, (unsigned)g, (unsigned)w, (unsigned)(out->payload >> 10));
        return 1;
    }
    if (((uint64_t)w << 10) + CPS_FW_BYTES > out->payload) {
        snprintf(msg, msglen, "CPS-2 FATAL: the .rom has no QSound program: make it again with qsound.zip (dl-1425.bin) beside the game's zip");
        return 1;
    }
    if (((w - g) << 10) & 0x1FFFFFu) {
        snprintf(msg, msglen, "Not a CPS-2 .rom: %u KB of graphics is not a multiple of 2 MB", (unsigned)(w - g));
        return 1;
    }
    out->rom_base = CPS_DDR_BASE + CPS_W_ROM;
    out->snd_off = a << 10;
    out->qsnd_off = q << 10;
    out->gfx_off = g << 10;
    out->fw_off = w << 10;
    out->gfx_len = (w - g) << 10;
    out->scr_off = out->gfx_off + (out->gfx_len > 0x800000u ? 0x800000u : 0u);
    return 0;
}

static bool mismatch(uint32_t off, uint8_t wrote, uint8_t got, char *msg, int msglen)
{
    snprintf(msg, msglen, "CPS-2 FATAL: the DDR2 does not hold what was written at 0x%08X (wrote %02X, read %02X)", (unsigned)(CPS_DDR_BASE + CPS_W_ROM + off), (unsigned)wrote, (unsigned)got);
    return false;
}

// What is read back of a piece written to the DDR2: four times 32 bytes (first, a third, two thirds, last), 16 byte aligned inside the piece
static bool verify(CoreIo *io, uint32_t off, const uint8_t *data, uint32_t n16, char *msg, int msglen)
{
    uint8_t back[32];
    const uint32_t pos[4] = { 0, (n16 / 3) & ~15u, (2 * (n16 / 3)) & ~15u, n16 >= 32 ? n16 - 32 : 0 };
    for (int k = 0; k < 4; k++) {
        const uint32_t m = n16 - pos[k] < 32 ? n16 - pos[k] : 32;
        if (!m) {
            continue;
        }
        io->ddr_read(CPS_W_ROM + off + pos[k], back, m);
        for (uint32_t i = 0; i < m; i++) {
            if (back[i] != data[pos[k] + i]) {
                return mismatch(off + pos[k] + i, data[pos[k] + i], back[i], msg, msglen);
            }
        }
    }
    return true;
}

#define CPS_CHUNK 65536u
#define CPS_HALF  (CPS_CHUNK / 2)
#define CPS_TAGS  (2 * (CPS_ROM_MAX / CPS_CHUNK) + 4)
alignas(16) static uint8_t g_chunk[CPS_CHUNK + 16];
alignas(16) static uint8_t g_lo[CPS_HALF], g_hi[CPS_HALF];
struct CpsTag { uint32_t off; uint8_t d[16]; };           // the first 16 bytes of every piece written
static CpsTag g_tag[CPS_TAGS];
static uint32_t g_tags;

static bool put(CoreIo *io, uint32_t off, const uint8_t *data, uint32_t n16, char *msg, int msglen)
{
    io->ddr_write(CPS_W_ROM + off, data, n16);
    if (g_tags < CPS_TAGS) {
        g_tag[g_tags].off = off;
        memcpy(g_tag[g_tags].d, data, 16);
        g_tags++;
    }
    return verify(io, off, data, n16, msg, msglen);
}

static uint32_t crc32_of(const uint8_t *p, uint32_t n)
{
    uint32_t c = ~0u;
    while (n--) {
        c ^= *p++;
        for (int i = 0; i < 8; i++) {
            c = c >> 1 ^ (c & 1 ? 0xEDB88320u : 0);
        }
    }
    return ~c;
}

int cps_load(CoreCtx *c, const char *path, CpsPlan *plan, char *msg, int msglen, uint32_t *ms)
{
    CoreIo *io = c->io;
    const uint32_t t0 = io->now_ms();
    CoreFile *f = c->fs->open(path, false);
    if (!f) {
        snprintf(msg, msglen, "Cannot open %s", path);
        return 1;
    }
    uint8_t hdr[64];
    int rc = 0;
    if (!f->read(0, hdr, 64)) {
        snprintf(msg, msglen, "Cannot read %s (the medium is gone?)", path);
        rc = 1;
    } else {
        rc = cps_plan(hdr, f->size(), plan, msg, msglen);
    }
    // the DSP's program first: a .rom without it is found before 20 MB are copied
    if (!rc) {
        if (!f->read(64ull + plan->fw_off, g_chunk, CPS_FW_BYTES)) {
            snprintf(msg, msglen, "Cannot read %s at %u KB (the medium is gone?)", path, (unsigned)(plan->fw_off >> 10));
            rc = 1;
        } else {
            bool blank = true;
            plan->fw_sum = 0;
            for (uint32_t i = 0; i < CPS_FW_BYTES; i++) {
                plan->fw_sum = (uint16_t)(plan->fw_sum + g_chunk[i]);
                blank = blank && g_chunk[i] == g_chunk[0];
            }
            plan->fw_known = crc32_of(g_chunk, CPS_FW_BYTES) == CPS_FW_CRC;
            if (blank) {
                snprintf(msg, msglen, "CPS-2 FATAL: the QSound program in the .rom is empty: make it again with qsound.zip (dl-1425.bin) beside the game's zip");
                rc = 1;
            }
        }
    }
    g_tags = 0;
    const uint32_t gfx_end = rc ? 0 : plan->gfx_off + plan->gfx_len;
    for (uint32_t off = 0; !rc && off < plan->payload; ) {
        const bool gfx = off >= plan->gfx_off && off < gfx_end;
        const uint32_t stop = off < plan->gfx_off ? plan->gfx_off : gfx ? gfx_end : plan->payload;        // a chunk stays in its region (their borders are whole KB)
        const uint32_t n = stop - off > CPS_CHUNK ? CPS_CHUNK : stop - off;
        if (!f->read(64ull + off, g_chunk, n)) {
            snprintf(msg, msglen, "Cannot read %s at %u KB (the medium is gone?)", path, (unsigned)(off >> 10));
            rc = 1;
            break;
        }
        if (gfx) {                                                   // 2 MB is a whole number of chunks: a chunk's halves are two runs, 1 MB apart
            const uint32_t *s = (const uint32_t *)g_chunk;
            uint32_t *lo = (uint32_t *)g_lo, *hi = (uint32_t *)g_hi;
            for (uint32_t k = 0; k < n / 8; k += 2, s += 4) {
                lo[k] = s[0]; lo[k + 1] = s[1];
                hi[k] = s[2]; hi[k + 1] = s[3];
            }
            const uint32_t at = plan->gfx_off + cps_gfx_natural(off - plan->gfx_off);
            rc = !put(io, at, g_lo, n / 2, msg, msglen) || !put(io, at + 0x100000u, g_hi, n / 2, msg, msglen);
        } else {
            const uint32_t n16 = (n + 15u) & ~15u;
            memset(g_chunk + n, 0, n16 - n);
            rc = !put(io, off, g_chunk, n16, msg, msglen);
        }
        off += n;
    }
    for (uint32_t i = 0; !rc && i < g_tags; i++) {
        uint8_t back[16];
        io->ddr_read(CPS_W_ROM + g_tag[i].off, back, 16);
        for (int k = 0; k < 16 && !rc; k++) {
            if (back[k] != g_tag[i].d[k]) {
                mismatch(g_tag[i].off + (uint32_t)k, g_tag[i].d[k], back[k], msg, msglen);
                rc = 1;
            }
        }
    }
    c->fs->close(f);
    if (ms) {
        *ms = io->now_ms() - t0;
    }
    return rc;
}

int cps_write_plan(CoreIo *io, const CpsPlan &plan, char *msg, int msglen)
{
    const uint32_t r[7][2] = { { CPS_ROM_BASE, plan.rom_base }, { CPS_SND_OFF, plan.snd_off }, { CPS_QSND_OFF, plan.qsnd_off }, { CPS_GFX_OFF, plan.gfx_off },
                               { CPS_SCR_OFF, plan.scr_off }, { CPS_FW_OFF, plan.fw_off }, { CPS_VRAM_BASE, CPS_DDR_BASE + CPS_W_VRAM } };
    for (int i = 0; i < 7; i++) {
        cps_wr32(io, r[i][0], r[i][1]);
    }
    for (int i = 0; i < CPS_HDR_BYTES; i++) {
        io->wr(CPS_HDR + (uint32_t)i, plan.hdr[i]);
    }
    for (int i = 0; i < CPS_HDR_BYTES; i++) {
        const uint8_t v = io->rd(CPS_HDR + (uint32_t)i);
        if (v != plan.hdr[i]) {
            snprintf(msg, msglen, "CPS-2 FATAL: header byte %d did not reach the core (wrote %02X, read %02X)", i, (unsigned)plan.hdr[i], (unsigned)v);
            return 1;
        }
    }
    for (int i = 0; i < 7; i++) {
        const uint32_t v = cps_rd32(io, r[i][0]);
        if (v != r[i][1]) {
            snprintf(msg, msglen, "CPS-2 FATAL: region register %03X did not take its value (wrote %08X, read %08X)", (unsigned)r[i][0], (unsigned)r[i][1], (unsigned)v);
            return 1;
        }
    }
    return 0;
}

static bool nv_go(CoreIo *io, uint8_t go)
{
    io->wr(CPS_NV_GO, go);
    for (int i = 0; i < 1000; i++) {
        if (!(io->rd(CPS_NV_GO) & 1)) {
            return true;
        }
        io->delay_us(1);
    }
    return false;
}

bool cps_nv_read(CoreIo *io, uint8_t out[CPS_NV_BYTES])
{
    for (int i = 0; i < CPS_NV_BYTES; i++) {
        io->wr(CPS_NV_ADDR, (uint8_t)i);
        if (!nv_go(io, 0)) {
            return false;
        }
        out[i] = io->rd(CPS_NV_DATA);
    }
    return true;
}

bool cps_nv_write(CoreIo *io, const uint8_t in[CPS_NV_BYTES])
{
    for (int i = 0; i < CPS_NV_BYTES; i++) {
        io->wr(CPS_NV_ADDR, (uint8_t)i);
        io->wr(CPS_NV_DATA, in[i]);
        if (!nv_go(io, 1)) {
            return false;
        }
    }
    uint8_t back[CPS_NV_BYTES];
    return cps_nv_read(io, back) && !memcmp(back, in, CPS_NV_BYTES);
}
