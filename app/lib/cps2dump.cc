// The CPS-2 debug dump: see cps2dump.h and docs/debug-dump.md.
#include "cps2dump.h"
#include "cps2load.h"
#include "cps2_regs.h"
#include <stdio.h>
#include <string.h>

#define CPS_DUMP_CHUNK 32768u
#define CPS_WIN_BYTES  0x02F00000u        // the application's DDR2 window (0x01000000..0x03EFFFFF)

enum { S_REGS, S_VRAM, S_FB, S_VEC, S_GFX, S_FW, S_NV, S_REGS2, S_N };
static const char *const sec_names[S_N] = { "regs", "vram", "fb", "vec", "gfx", "fw", "nv", "regs2" };
static_assert(32 + S_N * CPS_DUMP_ENTRY <= CPS_DUMP_HDR, "section table");

struct DumpSec {
    uint32_t off;                          // in the file
    uint32_t size;
    uint32_t ddr;                          // absolute DDR2 byte address; 0: the register window
    uint32_t aux;                          // fb: buffer index; vec / gfx: byte offset in the .rom payload
};

alignas(16) static uint8_t g_dump[CPS_DUMP_CHUNK];

static bool in_window(uint64_t addr, uint32_t n)
{
    return addr >= CPS_DDR_BASE && addr + n <= (uint64_t)CPS_DDR_BASE + CPS_WIN_BYTES;
}

static void put32(uint8_t *p, uint32_t v)
{
    for (int i = 0; i < 4; i++) {
        p[i] = (uint8_t)(v >> (8 * i));
    }
}

// the DDR2 address of the video RAM as the core's register says, or the application's default when that is nowhere it can be
static uint32_t vram_addr(CoreIo *io, uint32_t *flags)
{
    const uint32_t vram = cps_rd32(io, CPS_VRAM_BASE);
    if (!in_window(vram, CPS_DUMP_VRAM)) {
        *flags |= CPS_DUMP_F_BAD_VRAM;
        return CPS_DDR_BASE + CPS_W_VRAM;
    }
    return vram;
}

static void read_regs(CoreIo *io, uint8_t *out)
{
    io->wr(CPS_PR_SNAP, 1);                 // the probes: a new snapshot
    for (int i = 0; i < 100 && (io->rd(CPS_PR_SNAP) & 1); i++) {
        io->delay_us(10);
    }
    for (uint32_t r = 0; r < CPS_DUMP_REGS; r++) {
        out[r] = io->rd(r);
    }
}

// header, then every section at its offset, in order
static bool write_all(CoreIo *io, CoreFile *f, uint8_t *hdr, const DumpSec *sec, const uint8_t *regs)
{
    if (!f->write(0, hdr, CPS_DUMP_HDR)) {
        return false;
    }
    for (int i = 0; i < S_N; i++) {
        for (uint32_t o = 0; o < sec[i].size; o += CPS_DUMP_CHUNK) {
            const uint32_t n = sec[i].size - o > CPS_DUMP_CHUNK ? CPS_DUMP_CHUNK : sec[i].size - o;
            if (i == S_REGS) {
                memcpy(g_dump, regs + o, n);
            } else if (i == S_NV) {
                if (!cps_nv_read(io, g_dump)) {
                    memset(g_dump, 0, n);
                }
            } else if (i == S_REGS2) {
                read_regs(io, g_dump);          // after the memory: what moved while the dump was taken (frame_seq)
            } else {
                io->ddr_read(sec[i].ddr - CPS_DDR_BASE + o, g_dump, n);
            }
            if (!f->write(sec[i].off + o, g_dump, n)) {
                return false;
            }
        }
    }
    return f->sync();
}

int cps_dump(CoreCtx *c, char *path, int pathlen, uint32_t *bytes, char *msg, int msglen)
{
    CoreIo *io = c->io;
    static uint8_t regs[CPS_DUMP_REGS];
    static uint8_t hdr[CPS_DUMP_HDR];
    read_regs(io, regs);
    uint32_t flags = 0;

    const uint8_t latest = regs[CPS_FB_LATEST];
    if (latest & 0x80) {
        flags |= CPS_DUMP_F_FB_VALID;
    }
    uint64_t fb = (uint64_t)cps_rd32(io, CPS_FB_BASE) + (uint64_t)(latest & 3) * cps_rd32(io, CPS_FB_STRIDE);
    if (!in_window(fb, CPS_DUMP_FB)) {
        flags |= CPS_DUMP_F_BAD_FB;
        fb = CPS_DDR_BASE + CPS_W_FB + (latest & 3) * CPS_FB_STRIDE_B;
    }
    const uint32_t vram = vram_addr(io, &flags);
    const uint32_t rom = cps_rd32(io, CPS_ROM_BASE), gfx = cps_rd32(io, CPS_GFX_OFF), fw = cps_rd32(io, CPS_FW_OFF);
    const bool rom_ok = in_window(rom, CPS_DUMP_VEC) && in_window((uint64_t)rom + gfx, CPS_DUMP_GFX) && in_window((uint64_t)rom + fw, CPS_FW_BYTES);
    if (!rom_ok) {
        flags |= CPS_DUMP_F_BAD_ROM;
    }

    DumpSec sec[S_N];
    memset(sec, 0, sizeof(sec));
    sec[S_REGS].size = CPS_DUMP_REGS;
    sec[S_VRAM].size = CPS_DUMP_VRAM;                  sec[S_VRAM].ddr = vram;
    sec[S_FB].size = CPS_DUMP_FB;                      sec[S_FB].ddr = (uint32_t)fb;   sec[S_FB].aux = latest & 3;
    sec[S_VEC].size = rom_ok ? CPS_DUMP_VEC : 0;       sec[S_VEC].ddr = rom;
    sec[S_GFX].size = rom_ok ? CPS_DUMP_GFX : 0;       sec[S_GFX].ddr = rom + gfx;     sec[S_GFX].aux = gfx;
    sec[S_FW].size = rom_ok ? CPS_FW_BYTES : 0;        sec[S_FW].ddr = rom + fw;       sec[S_FW].aux = fw;
    sec[S_NV].size = CPS_NV_BYTES;
    sec[S_REGS2].size = CPS_DUMP_REGS;
    uint32_t total = CPS_DUMP_HDR;
    for (int i = 0; i < S_N; i++) {
        sec[i].off = total;
        total += (sec[i].size + 15u) & ~15u;           // every size is a multiple of 16 already: no gaps
    }

    memset(hdr, 0, sizeof(hdr));
    memcpy(hdr, "CPS2DUMP", 8);
    put32(hdr + 8, CPS_DUMP_VERSION);
    put32(hdr + 12, CPS_DUMP_HDR);
    put32(hdr + 16, total);
    put32(hdr + 20, S_N);
    put32(hdr + 24, flags);
    put32(hdr + 28, io->now_ms());
    for (int i = 0; i < S_N; i++) {
        uint8_t *e = hdr + 32 + i * CPS_DUMP_ENTRY;
        snprintf((char *)e, 8, "%s", sec_names[i]);
        put32(e + 8, sec[i].off);
        put32(e + 12, sec[i].size);
        put32(e + 16, sec[i].ddr);
        put32(e + 20, sec[i].aux);
    }

    static const char *const roots[] = { "/usb0", "/usb1", "/usb2", "/usb3", "/sd" };
    for (unsigned r = 0; r < sizeof(roots) / sizeof(roots[0]); r++) {
        snprintf(path, pathlen, "%s/%s", roots[r], CPS_DUMP_NAME);
        if (!c->fs->save(path, "", 0)) {               // makes or empties the file: the chunks are appended
            continue;
        }
        CoreFile *f = c->fs->open(path, true);
        const bool ok = f && f->writable() && write_all(io, f, hdr, sec, regs);
        if (f) {
            c->fs->close(f);
        }
        if (!ok) {
            c->fs->remove(path);
            snprintf(msg, msglen, "Debug dump failed: %s could not be written (medium full or gone?)", path);
            return 1;
        }
        *bytes = total;
        return 0;
    }
    snprintf(msg, msglen, "Debug dump failed: no USB stick or SD card takes a file");
    return 1;
}
