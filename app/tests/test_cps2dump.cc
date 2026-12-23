// The debug dump writer (app/lib/cps2dump.cc) against a model of the registers, the EEPROM port, the DDR2 and the file system: layout round trip, the choice of the medium, registers that
// point outside the window, a medium that fails. With arguments it also writes the dump and the .rom of the same synthetic data for a check of scripts/s13.sh.
#include <vector>
#include <string>
#include <stdio.h>
#include "check.h"
#include "fakes.h"
#include "cps2_regs.h"
#include "cps2load.h"
#include "cps2dump.h"

struct DumpIo : FakeIo {
    DumpIo() { ddr.assign(0x03000000, 0); }
    int snaps = 0; uint8_t nv[128];
    void ddr_read(uint32_t off, void *p, uint32_t n) override
    {
        if ((uint64_t)off + n > 0x02F00000ull) { printf("FAIL ddr_read outside the window: %08x + %u\n", off, n); g_fails++; memset(p, 0, n); return; }
        FakeIo::ddr_read(off, p, n);
    }
    void wr(uint32_t reg, uint8_t v) override
    {
        if (reg == CPS_PR_SNAP) { snaps++; return; }                       // PR_SNAP reads 0: done at once
        if (reg == CPS_NV_GO) { if (!(v & 1)) regs[CPS_NV_DATA] = nv[regs[CPS_NV_ADDR] & 127]; return; }
        FakeIo::wr(reg, v);
    }
};
struct Rig {
    DumpIo io; FakeFs fs; CoreCtx c;
    Rig() { memset((void *)&c, 0, sizeof(c)); c.io = &io; c.fs = &fs; }
};

static uint32_t get32(const std::vector<uint8_t> &f, size_t o) { return f[o] | f[o + 1] << 8 | f[o + 2] << 16 | (uint32_t)f[o + 3] << 24; }
static void fill(std::vector<uint8_t> &v, size_t at, size_t n, uint32_t seed)
{
    uint32_t x = seed * 2654435761u + 1;
    for (size_t i = 0; i < n; i++) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; v[at + i] = (uint8_t)x; }
}
static void put_file(const char *p, const uint8_t *d, size_t n)
{
    FILE *f = fopen(p, "wb");
    if (!f || fwrite(d, 1, n, f) != n) { printf("FAIL cannot write %s\n", p); g_fails++; }
    if (f) fclose(f);
}

int main(int argc, char **argv)
{
    const uint32_t gfx_off = 0x90000, fw_off = 0x290000;
    Rig r;
    fill(r.io.ddr, CPS_W_VRAM, CPS_DUMP_VRAM, 1);
    for (int b = 0; b < 4; b++) fill(r.io.ddr, CPS_W_FB + b * CPS_FB_STRIDE_B, CPS_DUMP_FB, 10 + b);
    fill(r.io.ddr, CPS_W_ROM, fw_off + CPS_FW_BYTES, 3);
    for (int i = 0; i < 128; i++) r.io.nv[i] = (uint8_t)(i * 5 + 3);
    cps_wr32(&r.io, CPS_ROM_BASE, CPS_DDR_BASE + CPS_W_ROM);
    cps_wr32(&r.io, CPS_GFX_OFF, gfx_off);
    cps_wr32(&r.io, CPS_FW_OFF, fw_off);
    cps_wr32(&r.io, CPS_VRAM_BASE, CPS_DDR_BASE + CPS_W_VRAM);
    cps_wr32(&r.io, CPS_FB_BASE, CPS_DDR_BASE + CPS_W_FB);
    cps_wr32(&r.io, CPS_FB_STRIDE, CPS_FB_STRIDE_B);
    r.io.regs[CPS_FB_LATEST] = 0x82;
    r.io.regs[CPS_STATUS] = 0xEC;
    uint32_t sum = 0;
    for (uint32_t i = 0; i < CPS_FW_BYTES; i++) sum += r.io.ddr[CPS_W_ROM + fw_off + i];
    r.io.regs[CPS_FW_SUM] = (uint8_t)sum; r.io.regs[CPS_FW_SUM + 1] = (uint8_t)(sum >> 8);
    for (int i = 0; i < 64; i++) r.io.regs[CPS_HDR + i] = (uint8_t)(0xA0 + i);
    r.fs.put("/usb0/cps2dump.bin", std::vector<uint8_t>(2000000, 0x55));          // an older, longer dump: replaced

    char path[64], msg[200] = "";
    uint32_t bytes = 0;
    int rc = cps_dump(&r.c, path, sizeof(path), &bytes, msg, sizeof(msg));
    CHECK_EQ(rc, 0);
    if (rc) { printf("  %s\n", msg); return 1; }
    CHECK(!strcmp(path, "/usb0/cps2dump.bin"));
    CHECK_EQ(r.fs.open_files, 0);
    std::vector<uint8_t> f = r.fs.files["/usb0/cps2dump.bin"];
    CHECK_EQ(f.size(), bytes);
    CHECK_EQ(bytes, CPS_DUMP_HDR + 2 * CPS_DUMP_REGS + CPS_DUMP_VRAM + CPS_DUMP_FB + CPS_DUMP_VEC + CPS_DUMP_GFX + CPS_FW_BYTES + CPS_NV_BYTES);
    CHECK(!memcmp(f.data(), "CPS2DUMP", 8));
    CHECK_EQ(get32(f, 8), CPS_DUMP_VERSION); CHECK_EQ(get32(f, 12), CPS_DUMP_HDR); CHECK_EQ(get32(f, 16), bytes); CHECK_EQ(get32(f, 20), 8u);
    CHECK_EQ(get32(f, 24), CPS_DUMP_F_FB_VALID);
    CHECK_EQ(r.io.snaps, 2);
    const char *names[8] = { "regs", "vram", "fb", "vec", "gfx", "fw", "nv", "regs2" };
    uint32_t off[8], size[8], ddr[8], aux[8];
    for (int i = 0; i < 8; i++) {
        const size_t e = 32 + i * CPS_DUMP_ENTRY;
        CHECK(!strncmp((const char *)&f[e], names[i], 8));
        off[i] = get32(f, e + 8); size[i] = get32(f, e + 12); ddr[i] = get32(f, e + 16); aux[i] = get32(f, e + 20);
        CHECK(off[i] + (uint64_t)size[i] <= f.size());
    }
    CHECK_EQ(f[off[0] + CPS_HDR + 63], 0xA0 + 63);
    CHECK_EQ(f[off[7] + CPS_HDR + 63], 0xA0 + 63);
    CHECK(!memcmp(&f[off[1]], &r.io.ddr[CPS_W_VRAM], CPS_DUMP_VRAM));
    CHECK(!memcmp(&f[off[2]], &r.io.ddr[CPS_W_FB + 2 * CPS_FB_STRIDE_B], CPS_DUMP_FB));
    CHECK_EQ(ddr[2], 0x01180000u); CHECK_EQ(aux[2], 2u);
    CHECK(!memcmp(&f[off[3]], &r.io.ddr[CPS_W_ROM], CPS_DUMP_VEC));
    CHECK(!memcmp(&f[off[4]], &r.io.ddr[CPS_W_ROM + gfx_off], CPS_DUMP_GFX)); CHECK_EQ(aux[4], gfx_off);
    CHECK(!memcmp(&f[off[5]], &r.io.ddr[CPS_W_ROM + fw_off], CPS_FW_BYTES)); CHECK_EQ(aux[5], fw_off);
    CHECK(!memcmp(&f[off[6]], r.io.nv, 128));
    if (argc > 2) {                                                                // for scripts/s13.sh: the .rom whose payload the DDR2 holds (graphics back in dump order)
        std::vector<uint8_t> rom(64, 0xFF), pay(fw_off + CPS_FW_BYTES);
        for (uint32_t n = 0; n < pay.size(); n++) pay[n] = r.io.ddr[CPS_W_ROM + (n >= gfx_off && n < fw_off ? gfx_off + cps_gfx_natural(n - gfx_off) : n)];
        rom[4] = (gfx_off >> 10) & 255; rom[5] = gfx_off >> 18; rom[6] = (fw_off >> 10) & 255; rom[7] = fw_off >> 18;
        rom.insert(rom.end(), pay.begin(), pay.end());
        put_file(argv[1], f.data(), f.size());
        put_file(argv[2], rom.data(), rom.size());
    }

    // nothing loaded: garbage registers must not make it read outside the window
    {
        Rig z;
        cps_wr32(&z.io, CPS_FB_BASE, 0xFFFFF000u);
        CHECK_EQ(cps_dump(&z.c, path, sizeof(path), &bytes, msg, sizeof(msg)), 0);
        std::vector<uint8_t> g = z.fs.files["/usb0/cps2dump.bin"];
        CHECK_EQ(get32(g, 24), CPS_DUMP_F_BAD_FB | CPS_DUMP_F_BAD_VRAM | CPS_DUMP_F_BAD_ROM);
        CHECK_EQ(get32(g, 32 + 3 * CPS_DUMP_ENTRY + 12), 0u);
        CHECK_EQ(g.size(), bytes);
    }
    // the first medium that takes a file
    {
        Rig z;
        z.fs.deny_prefix = "/usb0";
        CHECK_EQ(cps_dump(&z.c, path, sizeof(path), &bytes, msg, sizeof(msg)), 0);
        CHECK(!strcmp(path, "/usb1/cps2dump.bin"));
    }
    {
        Rig z;
        z.fs.read_only = true;
        CHECK_EQ(cps_dump(&z.c, path, sizeof(path), &bytes, msg, sizeof(msg)), 1);
        CHECK(strstr(msg, "no USB stick"));
    }
    // the stick fails in the middle: a reason, and no half file left
    {
        Rig z;
        z.fs.write_fail_at = 3;
        CHECK_EQ(cps_dump(&z.c, path, sizeof(path), &bytes, msg, sizeof(msg)), 1);
        CHECK(strstr(msg, "could not be written"));
        CHECK_EQ(z.fs.open_files, 0);
        CHECK_EQ(z.fs.files.count("/usb0/cps2dump.bin"), 0u);
    }
    DONE("test_cps2dump");
}
