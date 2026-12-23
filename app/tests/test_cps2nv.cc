// The start of a game and its EEPROM file (app/lib/cps2.cc, included whole): what is written into the core before the release, the release's steps and their failures, a changed EEPROM into
// <core folder>/saves/<game>.sav after it stood still, nothing written when nothing changed, the next start with the saved contents, a stick that refuses. The machine is a model.
#include <algorithm>
#include <vector>
#include "check.h"
#include "fakes.h"
#include "cps2.cc"

static int g_boot = 0;
bool pad_pace(CoreCtx *) { return false; }
int boot_finish(CoreCtx *c, char *msg, int n) { g_boot++; const int r = cps_release(c, msg, n); c->started = !r; return 0; }      // release_core does not pass the answer on

struct Io : FakeIo {
    uint8_t nv[128]; bool written_running = false; int stuck = 0; int nv_writes = 0; uint16_t sum_err = 0;
    Io() { ddr.assign(0x03000000, 0); memset(nv, 0, sizeof(nv)); regs[CPS_CTRL] = 1; }
    uint8_t rd(uint32_t reg) override
    {
        if (reg == CPS_STATUS) return (regs[CPS_CTRL] & 1) ? 0x21 : (uint8_t)(0xEC & ~stuck);
        if (reg == CPS_FW_SUM || reg == CPS_FW_SUM + 1) {
            uint16_t s = sum_err; const uint32_t fw = cps_rd32(this, CPS_FW_OFF);
            for (uint32_t i = 0; i < CPS_FW_BYTES; i++) s = (uint16_t)(s + ddr[CPS_W_ROM + fw + i]);
            return (uint8_t)(reg == CPS_FW_SUM ? s : s >> 8);
        }
        return FakeIo::rd(reg);
    }
    void wr(uint32_t reg, uint8_t v) override
    {
        FakeIo::wr(reg, v);
        if (reg != CPS_NV_GO) return;
        regs[reg] = 0;
        if (v & 1) { nv_writes++; if (!(regs[CPS_CTRL] & 1)) written_running = true; nv[regs[CPS_NV_ADDR] & 127] = regs[CPS_NV_DATA]; }
        else regs[CPS_NV_DATA] = nv[regs[CPS_NV_ADDR] & 127];
    }
};

static std::vector<uint8_t> rom(uint8_t seed)
{
    const unsigned kb[4] = { 1024, 1152, 2048, 4096 };
    std::vector<uint8_t> f(64 + (4096 + 8) * 1024);
    for (size_t i = 0; i < f.size(); i++) f[i] = (uint8_t)(i * 13 + (i >> 9) + seed);
    for (int i = 0; i < 4; i++) { f[2 * i] = kb[i] & 255; f[2 * i + 1] = kb[i] >> 8; }
    return f;
}

struct Rig {
    Io io; FakeFs fs; CoreCtx c; char msg[256];
    Rig() { memset((void *)&c, 0, sizeof(c)); c.io = &io; c.fs = &fs; snprintf(c.cor_path, sizeof(c.cor_path), "/usb0/cores/cps2.cor"); msg[0] = 0; fs.put("/usb0/ssf2t.rom", rom(1)); fs.put("/usb0/xmcota.rom", rom(2)); }
    int run(const char *p) { msg[0] = 0; return run_file(&c, p, msg, sizeof(msg)); }
    void ticks(int s) { for (int i = 0; i < s * 60; i++) { io.delay_ms(17); OpOut o; char m[200] = ""; memset((void *)&o, 0, sizeof(o)); o.msg = m; o.msglen = sizeof(m); op_service(&c, OpArgs(), o); } }
};
static const char *SAV = "/usb0/cores/cps2/saves/ssf2t.sav";

int main()
{
    Rig r;
    CHECK_EQ(r.run("/usb0/ssf2t.rom"), 0); if (r.msg[0]) printf("  %s\n", r.msg);
    CHECK_EQ(g_boot, 1);
    CHECK_EQ(r.io.regs[CPS_CTRL], 0);
    CHECK_EQ(r.io.nv[0], 0xFF); CHECK_EQ(r.io.nv[127], 0xFF);                       // a new game: a blank chip, written while the machine was held
    CHECK(!r.io.written_running);
    CHECK(!r.fs.has(SAV));
    r.ticks(10);
    CHECK(!r.fs.has(SAV));                                                          // nothing changed: no file
    CHECK(r.c.notice_pending && strstr(r.c.notice, "not the known dl-1425.bin"));   // the synthetic DSP program: told once
    for (int i = 0; i < 128; i++) r.io.nv[i] = (uint8_t)i;                          // the game writes its defaults
    r.ticks(5);
    CHECK(r.fs.has(SAV)); CHECK_EQ(r.fs.files[SAV].size(), 128u); CHECK(!memcmp(r.fs.files[SAV].data(), r.io.nv, 128));
    const size_t saves = r.fs.save_sizes.size();
    r.ticks(20);
    CHECK_EQ(r.fs.save_sizes.size(), saves);                                        // and once only
    for (int i = 0; i < 400; i++) { r.io.nv[5]++; r.io.delay_ms(17); OpOut o; char m[200]; memset((void *)&o, 0, sizeof(o)); o.msg = m; o.msglen = sizeof(m); op_service(&r.c, OpArgs(), o); }
    CHECK_EQ(r.fs.save_sizes.size(), saves);                                        // still being written: not saved half way
    r.io.nv[5] = 77;                                                                // changed just before another game is loaded: flushed
    CHECK(cps_media_pending(&r.c));
    CHECK_EQ(r.run("/usb0/xmcota.rom"), 0);
    CHECK_EQ(r.fs.files[SAV][5], 77);
    CHECK_EQ(r.io.nv[5], 0xFF);                                                     // the other game has its own
    CHECK_EQ(r.run("/usb0/ssf2t.rom"), 0);
    CHECK_EQ(r.io.nv[5], 77); CHECK_EQ(r.io.nv[6], 6);
    CHECK(!cps_media_pending(&r.c));
    // the stick refuses: told once, the game stays loaded, tried again
    r.c.notice_pending = false; r.fs.read_only = true; r.io.nv[9] = 1;
    r.ticks(12);
    CHECK(r.c.notice_pending && strstr(r.c.notice, "cannot write"));
    r.c.notice_pending = false; r.ticks(12); CHECK(!r.c.notice_pending);
    CHECK_EQ(cps_media_flush(&r.c, r.msg, sizeof(r.msg)), 1); CHECK(strstr(r.msg, "stays loaded"));
    CHECK_EQ(r.run("/usb0/xmcota.rom"), 1); CHECK(cps_state(&r.c)->loaded && !strcmp(cps_state(&r.c)->name, "ssf2t"));
    r.fs.read_only = false; r.ticks(5); CHECK_EQ(r.fs.files[SAV][9], 1);
    // erase: blank, the game writes again, the file follows
    { OpOut o; memset((void *)&o, 0, sizeof(o)); o.msg = r.msg; o.msglen = sizeof(r.msg); CHECK_EQ(op_nv_erase(&r.c, OpArgs(), o), OPE_OK); }
    CHECK_EQ(r.io.nv[9], 0xFF); CHECK_EQ(r.io.regs[CPS_CTRL], 0); CHECK(!r.io.written_running);
    r.ticks(5); CHECK_EQ(r.fs.files[SAV][9], 0xFF);
    // a file of another size is not a save
    r.fs.put(SAV, std::vector<uint8_t>(64, 1)); CHECK_EQ(r.run("/usb0/ssf2t.rom"), 0); CHECK_EQ(r.io.nv[0], 0xFF);
    // the release's steps, each failing with its own words, the machine held again
    const struct { int stuck; uint16_t sum; const char *say; } f[] = { { 0x40, 0, "DDR2 bridge" }, { 0x08, 0, "header replay" }, { 0x80, 0, "QSound program" }, { 0, 3, "another program" } };
    for (auto &x : f) {
        r.io.stuck = x.stuck; r.io.sum_err = x.sum;
        CHECK_EQ(r.run("/usb0/ssf2t.rom"), 1); CHECK(strstr(r.msg, x.say) && strstr(r.msg, "FATAL")); CHECK_EQ(r.io.regs[CPS_CTRL], 1);
        if (!strstr(r.msg, x.say)) printf("  %s\n", r.msg);
    }
    DONE("test_cps2nv");
}
