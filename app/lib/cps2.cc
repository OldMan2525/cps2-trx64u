// SPDX-License-Identifier: GPL-3.0-or-later
// The Capcom CPS-2 descriptor and app code: the game is one MiSTer pre-assembled .rom (jotego's MRA + the mra tool) chosen in the Library; its 64 byte header goes into the core's
// header window, the payload into the DDR2 where the core's bridge reads it (cps2load.cc), the EEPROM image of the game into the core, then the reset is released: the gateware replays the
// header into the game, copies the QSound DSP's program out of the DDR2 and starts it. The board has no DIP switches: the settings are in the EEPROM (test menu), kept in
// <core folder>/saves/<game>.sav. Settings, USB pads and Video system are as the other large cores' (cores/neogeo/app/lib/neogeo.cc of MultiCore v0.3.6 is the template; Video system is
// the 60 Hz menu recipe of OldMan2525/rix-multicore-management notes/large-core-60hz-menu-recipe.md). The register block is cores/cps2/trx/cps_regs.v (docs/regs.md).
// No ROM, no MRA data, no EEPROM image and no game is part of this application or of the repository.
#include "hk_defaults.h"
#include "ctx.h"
#include "memops.h"
#include "boot.h"
#include "corefolder.h"
#include "cps2_regs.h"
#include "cps2load.h"
#include "cps2dump.h"
#include "engines.h"
#include "mediamounts.h"
#include "picture.h"
#include "pad.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct CpsState {
    char name[FS_NAME_MAX + 1];         // the game now loaded: the .rom file's name without the extension
    char path[FS_PATH_MAX];             // its file
    bool loaded;
    bool starting;                      // the start of a game releases the machine now: a failed release is its answer, not a notice
    char release_why[160];              // why the last release left the machine held, "" when it did not
    CpsPlan plan;
    // the game's EEPROM (settings of the test menu, some games' high scores)
    char save_path[FS_PATH_MAX];        // "" = nowhere to keep it
    uint8_t nv_file[CPS_NV_BYTES];      // what the file holds (or would hold: a new game's blank EEPROM)
    uint8_t nv_last[CPS_NV_BYTES];      // the last look
    bool nv_failed;                     // the last write of the file failed: said once, tried again
    uint32_t nv_ms;
    char warn[120];                     // said once the game runs
};

static CpsState *cps_state(CoreCtx *c)
{
    if (!c->state) {
        c->state = new CpsState();
        memset(c->state, 0, sizeof(CpsState));
    }
    return (CpsState *)c->state;
}

// ---- settings --------------------------------------------------------------------------------------------------------------
static const char *const vsys_names[]   = { "PAL", "NTSC", "PAL-60" };
static const char *const speed_names[]  = { "As the board", "Fast" };
static const char *const off_on[]       = { "Off", "On" };
static const char *const qs_names[]     = { "50 %", "75 %", "100 %", "150 %", "200 %" };
static const uint8_t qs_bytes[]  = { 0x08, 0x0C, 0x10, 0x18, 0x20 };      // 4.4 gain, 0x10 = 1.0
static const char *const swap_names[]   = { "Normal", "Swapped" };
static const char *const padmap_names[] = { "Default", "Custom" };

static const RegBind b_turbo = { CPS_OPT, 0, 1, 0 };
static const RegBind b_test  = { CPS_OPT, 2, 1, 0 };
static const RegBind b_qs    = { CPS_AUD_GAIN, 0, 0xFF, qs_bytes };
static const RegBind b_swap  = { CPS_PADCFG, 0, 1, 0 };

static const Setting settings[] = {
    { "Video system",     vsys_names,   3, 1, WHEN_LIVE,  "cps2.set_vsys" },                       // the 60 Hz menu recipe: picture_set_system + VMODE
    { "68000 speed",      speed_names,  2, 0, WHEN_RESET, 0, &b_turbo },
    { "Test switch",      off_on,       2, 0, WHEN_LIVE,  0, &b_test },
    { "QSound level",     qs_names,     5, 2, WHEN_LIVE,  0, &b_qs, 0, "audio" },
    { "Joystick ports",   swap_names,   2, 0, WHEN_LIVE,  0, &b_swap, 0, "input" },
    { "Pad map",          padmap_names, 2, 0, WHEN_LIVE,  "pad.set_map", 0, 0, "input" },
};

// The USB pads: PAD1 / PAD2 are the machine's words (cps_pad.v): b0 right, 1 left, 2 down, 3 up, 4-9 buttons 1-6 (on the 6 button panel: top row LP MP HP, bottom row LK MK HK),
// 10 Start, 11 Coin, 12 Service. The default map is by POSITION (pad.h: roles, resolved per pad; an Xbox pad's A B X Y LB RB Back Start): X Y RB = buttons 1 2 3 (the punch row),
// A B LB = buttons 4 5 6 (the kick row; the triggers are no role, "Map buttons" can put RT / LT on a button), Start = Start, Back = Coin, the D-pad and the left stick = the directions.
static const char *const padbtn_names[13] = { "Right", "Left", "Down", "Up", "Button 1", "Button 2", "Button 3", "Button 4", "Button 5", "Button 6", "Start", "Coin", "Service" };
static const uint8_t padbtn_def[13] = { PAD_SRC_RIGHT, PAD_SRC_LEFT, PAD_SRC_DOWN, PAD_SRC_UP,
                                        PAD_ROLE_LEFT, PAD_ROLE_TOP, PAD_ROLE_R,              // X Y RB
                                        PAD_ROLE_BOTTOM, PAD_ROLE_RIGHT, PAD_ROLE_L,          // A B LB
                                        PAD_ROLE_START, PAD_ROLE_SELECT, PAD_SRC_NONE };
static const PadSpec pad_spec = { { CPS_PAD1, CPS_PAD2 }, 13, padbtn_names, padbtn_def };

// ---- video system: picture_set_system ONLY (no C64_VIDEOFORMAT write: sys_clk stays PAL, HDMI 60 Hz is a true 59.8 Hz) and VMODE b0 = the idle raster's 60 Hz / av_v60 (its own register:
// a reg_bind register would be rewritten at the next settings commit). 0 PAL 50, 1 NTSC 60, 2 PAL-60.
static const ArgSpec vsys_arg[] = { ARG_INT("value", 0, 2) };
static int op_set_vsys(CoreCtx *c, const OpArgs &a, OpOut &)
{
    const int v = a.i(0);
    picture_set_system(c, v == 1 ? VID_SYS_NTSC60 : v == 2 ? VID_SYS_PAL60 : VID_SYS_PAL50);
    c->io->wr(CPS_VMODE, v != 0 ? 1 : 0);
    return OPE_OK;
}

// ---- control ---------------------------------------------------------------------------------------------------------------
static int cps_init(CoreCtx *c, char *, int)
{
    c->io->wr(CPS_CTRL, CPS_CTRL_RESET_HOLD);
    c->io->mode_reset(true);
    cps_wr32(c->io, CPS_VRAM_BASE, CPS_DDR_BASE + CPS_W_VRAM);
    return 0;
}

// the machine stays held. release_core (boot.cc) does not pass the answer on: the start of a game takes it from release_why, every other release puts it up as the notice.
static int release_failed(CoreCtx *c, char *msg, int msglen, const char *why)
{
    CpsState *st = cps_state(c);
    if (why) {
        snprintf(msg, msglen, "%s", why);
    }
    snprintf(st->release_why, sizeof(st->release_why), "%s. The machine stays held.", msg);
    printf("[cps2] release: %s\n", st->release_why);
    c->io->wr(CPS_CTRL, CPS_CTRL_RESET_HOLD);
    if (!st->starting) {
        snprintf(c->notice, sizeof(c->notice), "%s", st->release_why);
        c->notice_pending = true;
    }
    return 1;
}

static bool wait_status(CoreCtx *c, uint8_t mask, uint32_t ms)
{
    const uint32_t t0 = c->io->now_ms();
    while (!(c->io->rd(CPS_STATUS) & mask)) {
        if (c->io->now_ms() - t0 > ms) {
            return false;
        }
        c->io->delay_ms(1);
    }
    return true;
}

// The last things before the machine runs: the PLL is up, the hold off; the gateware then sweeps the bridge's tags (mem_ready), replays the 64 header bytes (hdr_done) and copies the DSP's
// program (fw_done), and the game starts. mem_ready can only come after the release (cps_core: rst48 = host reset | CTRL b0): waiting for it before is a deadlock (CPS-1 board run 1).
static int cps_release(CoreCtx *c, char *msg, int msglen)
{
    CpsState *st = cps_state(c);
    CoreIo *io = c->io;
    st->release_why[0] = 0;
    if (!st->loaded) {
        return release_failed(c, msg, msglen, "CPS-2: no game loaded");
    }
    if (!wait_status(c, CPS_STATUS_PLL_LOCKED, 200)) {
        return release_failed(c, msg, msglen, "CPS-2 FATAL: the 48 MHz clock of the core is not locked");
    }
    io->wr(CPS_CTRL, 0);
    io->mode_reset(false);
    static const struct { uint8_t mask; const char *what; } steps[3] = {
        { CPS_STATUS_MEM_READY, "the DDR2 bridge of the core is not ready" },
        { CPS_STATUS_HDR_DONE, "the header replay did not finish" },
        { CPS_STATUS_FW_DONE, "the QSound program did not get into the DSP" },
    };
    char buf[112];
    for (int i = 0; i < 3; i++) {
        if (!wait_status(c, steps[i].mask, 500)) {
            snprintf(buf, sizeof(buf), "CPS-2 FATAL: %s (status %02X)", steps[i].what, (unsigned)io->rd(CPS_STATUS));
            return release_failed(c, msg, msglen, buf);
        }
    }
    const uint16_t sum = (uint16_t)(io->rd(CPS_FW_SUM) | io->rd(CPS_FW_SUM + 1) << 8);
    if (sum != st->plan.fw_sum) {
        snprintf(buf, sizeof(buf), "CPS-2 FATAL: the DSP got another program than the .rom's (sum %04X, file %04X)", (unsigned)sum, (unsigned)st->plan.fw_sum);
        return release_failed(c, msg, msglen, buf);
    }
    printf("[cps2] released, QSound program sum %04X\n", (unsigned)sum);
    return 0;
}

// ---- the EEPROM's file ---------------------------------------------------------------------------------------------------------
static void nv_paths(CoreCtx *c)
{
    CpsState *st = cps_state(c);
    char file[FS_NAME_MAX + 8];
    size_t n = strlen(st->name) > FS_NAME_MAX - 4 ? FS_NAME_MAX - 4 : strlen(st->name);
    memcpy(file, st->name, n);
    memcpy(file + n, ".sav", 5);
    if (!corefolder_save_path(c->cor_path, file, st->save_path, sizeof(st->save_path))) {
        st->save_path[0] = 0;
        printf("[cps2] no core folder: the EEPROM is not kept\n");
    }
}

// The game's EEPROM into the core, the machine held: the file, or blank (0xFF, a new chip: the game writes its defaults into it at the first start)
static bool nv_load(CoreCtx *c)
{
    CpsState *st = cps_state(c);
    uint8_t buf[CPS_NV_BYTES + 1];
    memset(st->nv_file, 0xFF, sizeof(st->nv_file));
    if (st->save_path[0]) {
        const int n = c->fs->load(st->save_path, buf, sizeof(buf));
        if (n == CPS_NV_BYTES) {
            memcpy(st->nv_file, buf, CPS_NV_BYTES);
        }
        printf("[cps2] EEPROM %s: %s\n", st->save_path, n == CPS_NV_BYTES ? "loaded" : n < 0 ? "no file, blank" : "not 128 bytes, blank");
    }
    memcpy(st->nv_last, st->nv_file, CPS_NV_BYTES);
    st->nv_failed = false;
    return cps_nv_write(c->io, st->nv_file);
}

static bool nv_changed(CoreCtx *c)
{
    CpsState *st = cps_state(c);
    if (!st->loaded || !st->save_path[0] || !(c->io->rd(CPS_STATUS) & CPS_STATUS_PLL_LOCKED)) {
        return false;
    }
    uint8_t now[CPS_NV_BYTES];
    if (!cps_nv_read(c->io, now)) {
        return false;
    }
    memcpy(st->nv_last, now, CPS_NV_BYTES);
    return memcmp(now, st->nv_file, CPS_NV_BYTES) != 0;
}

// nv_last into the file
static bool nv_save(CoreCtx *c, char *msg, int msglen)
{
    CpsState *st = cps_state(c);
    corefolder_ensure(c->fs, c->cor_path);
    if (!c->fs->save(st->save_path, st->nv_last, CPS_NV_BYTES)) {
        st->nv_failed = true;
        snprintf(msg, msglen, "CPS-2: cannot write the game's settings to %s", st->save_path);
        return false;
    }
    memcpy(st->nv_file, st->nv_last, CPS_NV_BYTES);
    st->nv_failed = false;
    printf("[cps2] EEPROM saved: %s\n", st->save_path);
    return true;
}

static bool cps_media_pending(CoreCtx *c)
{
    return nv_changed(c);
}

static int cps_media_flush(CoreCtx *c, char *msg, int msglen)
{
    if (!nv_changed(c)) {
        return 0;
    }
    MediaSaving saving(c, true);
    if (!nv_save(c, msg, msglen)) {
        const size_t n = strlen(msg);
        snprintf(msg + n, (size_t)msglen - n, ". The game stays loaded.");
        return 1;
    }
    return 0;
}

// Every 16 ms the USB pads; every two seconds a look at the EEPROM: what differs from the file and stood still for one period is written (a game writes it word by word)
static int op_service(CoreCtx *c, const OpArgs &, OpOut &o)
{
    pad_pace(c);
    CpsState *st = cps_state(c);
    const uint32_t now = c->io->now_ms();
    if (!c->started || !st->loaded || now - st->nv_ms < 2000) {
        return OPE_OK;
    }
    st->nv_ms = now;
    if (st->warn[0]) {
        snprintf(c->notice, sizeof(c->notice), "%s", st->warn);
        c->notice_pending = true;
        st->warn[0] = 0;
    }
    uint8_t before[CPS_NV_BYTES];
    memcpy(before, st->nv_last, CPS_NV_BYTES);
    if (nv_changed(c) && !memcmp(before, st->nv_last, CPS_NV_BYTES)) {
        const bool told = st->nv_failed;
        if (!nv_save(c, o.msg, o.msglen) && !told) {
            snprintf(c->notice, sizeof(c->notice), "%s", o.msg);
            c->notice_pending = true;
        }
    }
    return OPE_OK;
}

// ---- games -------------------------------------------------------------------------------------------------------------------
static const char *base_name(const char *path, char *buf, int buflen, bool strip_ext)
{
    const char *s = strrchr(path, '/');
    s = s ? s + 1 : path;
    snprintf(buf, buflen, "%s", s);
    if (strip_ext) {
        char *dot = strrchr(buf, '.');
        if (dot) {
            *dot = 0;
        }
    }
    return buf;
}

// One .rom: hold, load (header + payload, read back), plan into the core, then the shared tail (settings, reset wait, release). 0 or the reason in msg.
static int run_file(CoreCtx *c, const char *path, char *msg, int msglen)
{
    MediaLoading loading(c);
    CpsState *st = cps_state(c);
    CpsPlan plan;
    uint32_t ms = 0;
    if (cps_media_flush(c, msg, msglen)) {                           // the game that is leaving has its settings in the file first
        return 1;
    }
    cps_init(c, msg, msglen);                                        // from here on the old game is gone
    c->program_loaded = false;
    st->loaded = false;
    st->path[0] = 0;
    c->io->delay_ms(2);
    if (cps_load(c, path, &plan, msg, msglen, &ms) || cps_write_plan(c->io, plan, msg, msglen)) {
        mount_notify(c, 0);                                          // the slot is empty
        return 1;
    }
    base_name(path, st->name, sizeof(st->name), true);
    snprintf(st->path, sizeof(st->path), "%s", path);
    st->plan = plan;
    st->loaded = true;
    c->program_loaded = true;
    nv_paths(c);
    st->nv_ms = c->io->now_ms();
    st->warn[0] = 0;
    if (!plan.fw_known) {
        snprintf(st->warn, sizeof(st->warn), "CPS-2: the QSound program in this .rom is not the known dl-1425.bin: sound may be wrong");
    }
    printf("[cps2] %s: %u KB in %u ms; Z80 +%X, QSound +%X, graphics +%X (%u MB), DSP program +%X %s\n", st->name, (unsigned)(plan.payload >> 10), (unsigned)ms,
           (unsigned)plan.snd_off, (unsigned)plan.qsnd_off, (unsigned)plan.gfx_off, (unsigned)(plan.gfx_len >> 20), (unsigned)plan.fw_off, plan.fw_known ? "(dl-1425.bin)" : "(CRC unknown)");
    if (!wait_status(c, CPS_STATUS_PLL_LOCKED, 200) || !nv_load(c)) {
        snprintf(msg, msglen, "CPS-2 FATAL: the EEPROM of the core does not take its contents (status %02X)", (unsigned)c->io->rd(CPS_STATUS));
        c->program_loaded = false;
        st->loaded = false;
        st->path[0] = 0;
        mount_notify(c, 0);
        return 1;
    }
    st->starting = true;
    st->release_why[0] = 0;
    int rc = boot_finish(c, msg, msglen);
    st->starting = false;
    if (!rc && st->release_why[0]) {
        snprintf(msg, msglen, "%s", st->release_why);
        return 1;
    }
    return rc;
}

static int op_run(CoreCtx *c, const OpArgs &a, OpOut &o) { return run_file(c, a.s(0), o.msg, o.msglen) ? OPE_FAILED : OPE_OK; }
static const ArgSpec run_args[] = { ARG_PATH("path") };

static int op_reload(CoreCtx *c, const OpArgs &, OpOut &o)
{
    CpsState *st = cps_state(c);
    if (!st->path[0]) {
        snprintf(o.msg, o.msglen, "No game loaded: choose a .rom file in Library (F3)");
        return OPE_FAILED;
    }
    char path[FS_PATH_MAX];
    snprintf(path, sizeof(path), "%s", st->path);
    return run_file(c, path, o.msg, o.msglen) ? OPE_FAILED : OPE_OK;
}

// Registers, video RAM, the newest frame, pieces of the .rom as they stand in the DDR2 and the EEPROM, into one file on the stick (cps2dump.cc; the machine is not touched)
static int op_debug_dump(CoreCtx *c, const OpArgs &, OpOut &o)
{
    char path[64];
    uint32_t bytes = 0;
    if (cps_dump(c, path, sizeof(path), &bytes, o.msg, o.msglen)) {
        printf("[cps2] %s\n", o.msg);
        return OPE_FAILED;
    }
    snprintf(o.msg, o.msglen, "Debug dump written: %s (%u KB)", path, (unsigned)(bytes >> 10));
    printf("[cps2] %s\n", o.msg);
    return OPE_OK;
}

// A blank EEPROM: the game writes its defaults into it when it starts again
static int op_nv_erase(CoreCtx *c, const OpArgs &, OpOut &o)
{
    CpsState *st = cps_state(c);
    if (!st->loaded) {
        snprintf(o.msg, o.msglen, "No game loaded: choose a .rom file in Library (F3)");
        return OPE_FAILED;
    }
    uint8_t blank[CPS_NV_BYTES];
    memset(blank, 0xFF, sizeof(blank));
    c->io->wr(CPS_CTRL, CPS_CTRL_RESET_HOLD);
    c->io->delay_ms(2);
    const bool ok = cps_nv_write(c->io, blank);
    if (cps_release(c, o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    snprintf(o.msg, o.msglen, "%s", ok ? "Game settings erased: the game starts with its defaults" : "The EEPROM of the core did not take the blank image");
    return ok ? OPE_OK : OPE_FAILED;
}

static const char *game_name(CoreCtx *c)
{
    CpsState *st = cps_state(c);
    return st->loaded ? st->name : 0;
}

// the game slot for the stored mounts: the .rom file's path; emptying it holds the machine and leaves it with no program
static const char *const slot_names[] = { "Game" };
static const char *slot_spec(CoreCtx *c, int)
{
    CpsState *st = cps_state(c);
    return st->loaded && st->path[0] ? st->path : 0;
}
static int slot_mount(CoreCtx *c, int, const char *spec, char *msg, int msglen)
{
    return run_file(c, spec, msg, msglen);
}
static int slot_eject(CoreCtx *c, int, char *msg, int msglen)
{
    CpsState *st = cps_state(c);
    if (cps_media_flush(c, msg, msglen)) {
        return 1;
    }
    cps_init(c, msg, msglen);
    c->program_loaded = false;
    st->loaded = false;
    st->path[0] = 0;
    mount_notify(c, 0);
    return 0;
}
static const MountSlots mount_slots = { 1, slot_names, slot_spec, slot_mount, slot_eject };

// ---- menu --------------------------------------------------------------------------------------------------------------------
static const OpBind run_bind[] = { B_FILE("path") };

static const Task tasks[] = {
    { "Reset",             "machine.cold_reset", 0, 0, true },
    { "Reload the game",   "cps2.reload",        0, 0, true },
    { "Erase game settings", "cps2.nv_erase",  0, 0, true },
    { "Save debug dump",   "cps2.debug_dump",    0, 0, false },
    { "Map buttons, pad 1", "menu.pad_map_1",    0, 0, false, 0, 0, false, 0, "input" },
    { "Map buttons, pad 2", "menu.pad_map_2",    0, 0, false, 0, 0, false, 0, "input" },
};
static const FileAction rom_actions[] = { { "Run", "cps2.run", run_bind, 1, true } };
static const FileType filetypes[] = { { ".rom", rom_actions, 1 } };
static const MediaSlot media[] = { { "Game", "cps2.game.image", 0, 0, 0, 0, ".rom", "Run", 0, "Reload the game" } };

static const MemMap cps_mem = { 0, 0, false, "The CPS-2's RAMs are in the core's DDR2 window behind a cache; no window of the application reaches them" };

static void cps_register(OpRegistry &r)
{
    r.contributor("cps2");
    MEM_OPS(r, cps_mem, 0xFFFFFF);
    r.add_op("cps2.set_vsys", vsys_arg, 1, op_set_vsys);
    r.add_op("cps2.service", 0, 0, op_service);
    r.add_op("cps2.run", run_args, 1, op_run);
    r.add_op("cps2.reload", 0, 0, op_reload);
    r.add_op("cps2.debug_dump", 0, 0, op_debug_dump);
    r.add_op("cps2.nv_erase", 0, 0, op_nv_erase);
    r.add_state("cps2.game.image", game_name);
}

static const char *const caps[] = { "cartridge", "pad" };

extern const CoreDesc cps2_desc;
const CoreDesc cps2_desc = {
    { 'C', 'P', 'S', '2' },
    "Capcom CPS-2",
    "Capcom CPS-2",
    "CPS-2",
    "cps2",
    "CPS-2 Settings",
    1,
    0, 0,
    settings, 6,
    tasks, 6,
    filetypes, 1,
    media, 1,
    // 384 x 224 at scale 3 is 1152 x 672, centred on 1920 x 1080; four frame buffers 256 KB apart at the DDR2 window's 1 MB
    { 384, 224, 3, 384, 204, CPS_DDR_BASE + CPS_W_FB, CPS_FB_STRIDE_B, 4, CPS_FB_LATEST, CPS_FRAME_SEQ, CPS_FB_BASE, CPS_FB_STRIDE },
    { CPS_STATUS, CPS_STATUS_HELD, 200 },
    cps_init, cps_release, 0, 20,
    "cps2.service", 16, false,
    "Choose a .rom file in Library (F3)", ".rom",
    cps_register,
    caps, 2,
    false,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,     // id_shared ... own_volume
    &pad_spec,
    0, false,                                  // live_ms, menu_first
    cps_media_flush, cps_media_pending,        // the EEPROM's file
    &mount_slots,
    &hk_console,
    0, true, 0,                                // alt_video, no_tone, rom_key
    "Video system,68000 speed",                // machine_info
};
