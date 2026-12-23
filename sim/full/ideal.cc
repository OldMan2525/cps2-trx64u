// Mode A: jtcps2_game with ideal memory in jtframe's SDRAM layout; the header goes in through ioctl while the machine is held.
#include <memory>
#include "Vsimi_top.h"
#include "sim.h"

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Opt o; o.parse(argc, argv);
    Rom rom; rom.load(o.rom);
    auto top = std::make_unique<Vsimi_top>(); Vsimi_top *t = top.get();
    static Monitor<Vsimi_top> m; m.init(t, &rom, &o);
    std::vector<u8> ram(0x200000, 0);                                  // +0 VRAM, +0x100000 object RAM, +0x180000 work RAM
    m.vram_mem = &ram[0];

    // one bus: ok `lat` clocks after a new request (cs, address, write); ok falls with the address
    struct Bus { u64 key = ~0ull; int n = 0; bool step(bool cs, u64 k, int lat) { if (!cs) { key = ~0ull; return false; } if (k != key) { key = k; n = 0; } return n >= lat; } void tick() { if (n < 1000) n++; } } bus[NBUS];

    auto drive = [&]() {
        u32 ra = t->o_ram_addr; bool we = t->o_ram_we;
        bool ok = bus[B_RAM].step(t->o_ram_cs, (u64)ra | (u64)we << 24 | (u64)(we ? t->o_ram_din : 0) << 25 | (u64)(we ? t->o_ram_dsn : 0) << 41, o.lat);
        t->i_ram_ok = ok; t->i_ram_data = Rom::le16(ram, 2 * ra);
        if (ok && we) { u32 a = 2 * ra; if (!(t->o_ram_dsn & 1)) ram[a] = t->o_ram_din; if (!(t->o_ram_dsn & 2)) ram[a + 1] = t->o_ram_din >> 8; }
        u32 a = t->o_vram_addr; t->i_vram_ok = bus[B_VRAM].step(t->o_vram_cs, a, o.lat); t->i_vram_data = Rom::le16(ram, 2 * a);
        a = t->o_main_addr; t->i_main_ok = bus[B_MAIN].step(t->o_main_cs, a, o.lat); t->i_main_data = Rom::le16(rom.main, 2 * a);
        a = t->o_snd_addr; t->i_snd_ok = bus[B_SND].step(t->o_snd_cs, a, o.lat); t->i_snd_data = rom.sndr[a];
        a = t->o_oram_addr; t->i_oram_ok = bus[B_ORAM].step(t->o_oram_cs, a, o.lat); t->i_oram_data = Rom::le16(ram, 0x100000 + 2 * a);
        a = t->o_obj_addr; t->i_obj_ok = bus[B_OBJ].step(t->o_obj_cs, a, o.lat); t->i_obj_data = Rom::le32(rom.gfx, 4 * a);
        a = t->o_scr_addr; t->i_scr_ok = bus[B_SCR].step(t->o_scr_cs, a, o.lat); t->i_scr_data = Rom::le32(rom.gfx, Rom::PIECE + 4 * a);
    };
    Bus qb;
    auto drive96 = [&]() { u32 a = t->o_qsnd_addr; t->i_qsnd_ok = qb.step(true, a, o.lat); t->i_qsnd_data = rom.qs[a]; t->eval(); };
    auto cycle = [&](bool mon) {
        t->eval(); drive(); drive96(); t->eval();
        if (mon) { m.step(); m.buses(); m.dsp(); if (m.video()) m.frame_done(0); }
        t->clk = 1; t->clk96 = 1; t->eval();
        for (auto &b : bus) b.tick();
        qb.tick(); drive(); drive96();
        t->clk96 = 0; t->eval(); drive96();
        if (mon) m.dsp();
        t->clk = 0; t->clk96 = 1; t->eval(); qb.tick(); drive96();
        t->clk96 = 0; t->eval();
    };

    t->rst = 1; t->header = 0; t->ioctl_wr = 0; t->prom_we = 0;
    for (int i = 0; i < 200; i++) cycle(false);
    for (int i = 0; i < 64; i++) {                                     // as cps_hdr: one ioctl_wr every 4 clocks
        t->header = 1; t->ioctl_addr = i; t->ioctl_dout = rom.hdr[i];
        cycle(false); cycle(false); t->ioctl_wr = 1; cycle(false); t->ioctl_wr = 0; cycle(false);
    }
    for (int i = 0; i < 8; i++) cycle(false);
    t->header = 0;
    for (int i = 0; i < 0x2000; i++) { t->prom_addr = i; t->prom_data = rom.fw[i]; cycle(false); t->prom_we = 1; cycle(false); t->prom_we = 0; cycle(false); }
    for (int i = 0; i < 1100; i++) cycle(false);
    t->rst = 0;
    while (m.frame < o.frames) cycle(true);
    m.finish();
    t->final();
    return 0;
}
