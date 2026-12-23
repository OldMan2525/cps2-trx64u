#!/usr/bin/env python3
"""Reads the board's debug dump (cps2dump.bin, app task "Save debug dump"; format: docs/debug-dump.md). Called by scripts/s13.sh.
usage: s13.py regs <dump> | m68 <dump> | snd <dump> | nv <dump> | fb <dump> <out.png> | rom <dump> <rom> | probe <dump>"""
import os
import struct
import sys
import zlib


def fatal(msg):
    print("FATAL: " + msg)
    sys.exit(1)


class Dump:
    def __init__(self, path):
        self.d = open(path, "rb").read()
        if len(self.d) < 512 or self.d[:8] != b"CPS2DUMP":
            fatal("%s is not a CPS-2 debug dump" % path)
        ver, hdr, total, n, self.flags, self.ms = struct.unpack_from("<6I", self.d, 8)
        if ver != 1:
            fatal("dump version %d, this script reads 1" % ver)
        self.ver = ver
        if total != len(self.d):
            fatal("the dump is %d bytes, its header says %d (copy incomplete?)" % (len(self.d), total))
        self.sec = {}
        for i in range(n):
            name, off, size, ddr, aux = struct.unpack_from("<8s4I", self.d, 32 + 32 * i)
            self.sec[name.rstrip(b"\0").decode()] = (self.d[off:off + size], ddr, aux)

    def get(self, name):
        if name not in self.sec or not self.sec[name][0]:
            fatal("the dump has no section '%s' (flags %X)" % (name, self.flags))
        return self.sec[name]


FLAGS = {1: "frame buffer valid", 2: "BAD fb_base/stride (defaults read)", 4: "BAD vram_base (default read)", 8: "BAD rom_base/gfx_off/fw_off (no vec/gfx/fw)"}
STATUS = ["in_reset", "held", "running", "hdr_done", "hdr_busy", "pll_locked", "mem_ready", "fw_done"]
REGS = [  # offset, bytes, name
    (0x008, 4, "build"), (0x010, 1, "irq_en"), (0x014, 1, "irq_cause"), (0x020, 4, "ddr_cal0"), (0x024, 4, "ddr_cal1"),
    (0x0A0, 1, "ctrl"), (0x0A1, 1, "opt"), (0x0A2, 1, "padcfg"), (0x0A3, 1, "vmode"), (0x0A4, 1, "status"),
    (0x0AC, 1, "aud_gain"), (0x0AE, 1, "gfx_en"), (0x0B0, 2, "fw_sum"),
    (0x0C0, 1, "fb_latest"), (0x0C1, 1, "frame_seq"), (0x0C2, 2, "fb_overruns"), (0x0C4, 4, "fb_base"), (0x0C8, 4, "fb_stride"),
    (0x0CC, 2, "seen_cols"), (0x0CE, 2, "seen_lines"),
    (0x0D0, 4, "rom_base"), (0x0D4, 4, "snd_off"), (0x0D8, 4, "qsnd_off"), (0x0DC, 4, "gfx_off"), (0x0E0, 4, "vram_base"), (0x0E8, 4, "scr_off"), (0x0EC, 4, "fw_off"),
    (0x0E4, 2, "x0"), (0x0E6, 2, "y0"), (0x0F0, 1, "dial"), (0x0F4, 2, "pad1"), (0x0F6, 2, "pad2"),
]


def reg(r, off, n):
    return int.from_bytes(r[off:off + n], "little")


def cmd_regs(d):
    r, r2 = d.get("regs")[0], d.get("regs2")[0]
    print("dump at app time %d ms, flags: %s" % (d.ms, ", ".join(v for k, v in FLAGS.items() if d.flags & k) or "none"))
    print("ident %r" % r[0:4])
    for off, n, name in REGS:
        v, v2 = reg(r, off, n), reg(r2, off, n)
        extra = ""
        if name == "status":
            extra = "  " + " ".join(s for i, s in enumerate(STATUS) if v >> i & 1)
        print("  %03X %-12s %0*X%s%s" % (off, name, 2 * n, v, extra, "   (after the dump: %0*X)" % (2 * n, v2) if v2 != v else ""))
    st = [reg(r, 0x150 + 4 * i, 4) for i in range(16)]
    print("st_cnt: " + ("all 0 (STATS=0 in this build)" if not any(st) else " ".join("%X" % x for x in st)))
    h = r[0x200:0x240]
    print("header window (64 bytes):")
    for i in range(0, 64, 16):
        print("  %02X: %s" % (i, h[i:i + 16].hex(" ")))
    print("sections: " + ", ".join("%s %d @%08X" % (k, len(v[0]), v[1]) for k, v in d.sec.items()))


def png(path, w, h, rgb):
    def chunk(t, b):
        return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))
    raw = b"".join(b"\0" + rgb[3 * w * y:3 * w * (y + 1)] for y in range(h))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def cmd_fb(d, out):
    fb, ddr, buf = d.get("fb")
    px = struct.unpack("<%dH" % (len(fb) // 2), fb)
    rgb = bytearray()
    count = {}
    for c in px:
        r, g, b = c >> 11, c >> 5 & 63, c & 31
        rgb += bytes((r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2))
        count[c] = count.get(c, 0) + 1
    png(out, 384, 224, bytes(rgb))
    top = sorted(count.items(), key=lambda x: -x[1])[:4]
    print("frame buffer %d at %08X%s -> %s" % (buf, ddr, "" if d.flags & 1 else " (FB_LATEST was not valid)", out))
    print("%d colours; most used (RGB565 x pixels): %s" % (len(count), ", ".join("%04X x %d" % t for t in top)))


def diff(name, have, want):
    if have == want:
        print("%s: %d bytes EQUAL" % (name, len(have)))
        return
    if len(have) != len(want):
        print("%s: the .rom has only %d of %d bytes there" % (name, len(want), len(have)))
    n = min(len(have), len(want))
    bad = [i for i in range(n) if have[i] != want[i]]
    if not bad:
        return
    i = bad[0]
    print("%s: DIFFERENT: %d of %d bytes, first at +0x%X" % (name, len(bad), n, i))
    print("  dump %s\n  rom  %s" % (have[i & ~15:(i & ~15) + 16].hex(" "), want[i & ~15:(i & ~15) + 16].hex(" ")))
    swapped = bytearray(want[:n & ~1])
    swapped[0::2], swapped[1::2] = want[1:n & ~1:2], want[0:n & ~1:2]
    if bytes(swapped) == have[:n & ~1]:
        print("  (the dump is the .rom with the two bytes of every word swapped)")


def natural(n):
    """where byte n of the graphics region (dump order) is in the DDR2"""
    return n & ~0x1FFFFF | (n & 8) << 17 | (n & 0x1FFFF0) >> 1 | n & 7


def cmd_rom(d, path):
    rom = open(path, "rb").read()
    if len(rom) < 64:
        fatal("%s is too small" % path)
    pay = rom[64:]
    gfx_off, fw_off = [(rom[i] | rom[i + 1] << 8) << 10 for i in (4, 6)]
    vec = d.get("vec")[0]
    gfx, _, aux = d.get("gfx")
    fw = d.get("fw")[0]
    diff("68000 program (payload +0)", vec, pay[:len(vec)])
    if aux != gfx_off:
        print("GFX_OFF in the core %X, the .rom header says %X: comparing at the header's" % (aux, gfx_off))
    want = bytearray(len(gfx))
    for n in range(0, 2 * len(gfx), 16):                      # the lower megabyte: the first 8 bytes of each 16
        want[natural(n):natural(n) + 8] = pay[gfx_off + n:gfx_off + n + 8]
    diff("graphics (payload +0x%X, natural order)" % gfx_off, gfx, bytes(want))
    diff("QSound program (payload +0x%X)" % fw_off, fw, pay[fw_off:fw_off + len(fw)])
    s = reg(d.get("regs")[0], 0x0B0, 2)
    print("QSound program sum: core %04X, .rom %04X%s" % (s, sum(pay[fw_off:fw_off + 0x2000]) & 0xFFFF, "" if s == sum(pay[fw_off:fw_off + 0x2000]) & 0xFFFF else "  DIFFERENT"))


def cmd_nv(d):
    nv = d.get("nv")[0]
    print("EEPROM (128 bytes)%s:" % (" all FF: blank" if nv == b"\xff" * 128 else ""))
    for i in range(0, 128, 16):
        print("  %02X: %s  %s" % (i, nv[i:i + 16].hex(" "), "".join(chr(c) if 32 <= c < 127 else "." for c in nv[i:i + 16])))


def snd_state(r):
    return [reg(r, 0x2CC + 4 * i, 4) for i in range(3)]


def cmd_snd(d):
    a, b = snd_state(d.get("regs")[0]), snd_state(d.get("regs2")[0])
    lo, hi = lambda v: v & 0xFFFF, lambda v: v >> 16
    s16 = lambda v: v - 65536 if v & 0x8000 else v
    for name, w in (("before", a), ("after the dump", b)):
        print("sound %s: words %08X %08X %08X; level now %d / %d; longest wait of the DSP for a sample byte %d clk96" % (name, w[0], w[1], w[2], s16(hi(w[0])), s16(lo(w[0])), lo(w[1])))
    dn = lambda x, y: (y - x) & 0xFFFF
    z, o, q = dn(hi(a[2]), hi(b[2])), dn(lo(a[2]), lo(b[2])), dn(hi(a[1]), hi(b[1]))
    print("between the two register reads: %d Z80 program reads, %d DSP output samples, %d sample bytes" % (z, o, q))
    print("sound: " + ("no verdict (machine held)" if reg(d.get("regs")[0], 0x0A0, 1) & 1 else "the Z80 does not run" if not z else "the Z80 runs, the DSP gives no samples" if not o else
                       "Z80 and DSP run, the DSP reads no samples (silence is right when nothing plays)" if not q else "Z80, DSP and sample reads run"))


PROBES = ["VRAM writes pushed (clk48)", "accepted by e_ (ui_clk)", "picture writes accepted", "e_ read commands", "c_ reads for the DMA's VRAM cache",
          "pushes without byte strobe", "last wf_ba (clk48, byte address)", "last e_addr of a VRAM write (word address)", "its {mask, data}", "VRAM base in the bridge (bytes)"]
def m68_state(r):
    return [reg(r, 0x2A0 + 4 * i, 4) for i in range(11)]


def m68_print(title, w):
    pc, da, live, idle, nreq, nans, va, vd, buses, nf, ni = w
    rw = lambda v: "read" if v >> 27 & 1 else "write"
    print("68000 %s:" % title)
    print("  last fetch %06X (FC %d); last data access %06X %s (FC %d); %d fetches, %d interrupt acks" % (pc & 0xFFFFFF, pc >> 24 & 7, da & 0xFFFFFF, rw(da), da >> 24 & 7, nf, ni))
    print("  bus now: A %06X %s FC %d, AS %d DTACK %d BGACK %d HALT %d; %.3f ms since the last DTACK; bus selects %03X"
          % (live & 0xFFFFFF, rw(live), live >> 24 & 7, live >> 28 & 1, live >> 29 & 1, live >> 30 & 1, live >> 31 & 1, idle * 256 / 48000.0, buses))
    print("  VRAM reads on the ram bus: %d asked, %d answered; last %06X -> %s" % (nreq, nans, va, "%04X" % (vd & 0xFFFF) if vd >> 16 & 1 else "no answer yet" if nreq else "none"))


def m68_verdict(w, later_fetches=None):
    pc, da, live, idle, nreq, nans, va, vd, buses, nf, ni = w
    ms = idle * 256 / 48000.0
    a, held = live & 0xFFFFFF, buses >> 9 & 1
    if held:
        return "68000: no verdict (machine held in reset)"
    if not nf:
        return "68000: stuck, no instruction fetched since the reset (bus at %06X)" % a
    if live >> 31 & 1 and not live >> 28 & 1:
        return "68000: paused by Freeze (menu open), no bus cycle hanging; last fetch %06X, %d fetches since the reset" % (pc & 0xFFFFFF, nf)
    if ms < 10:
        return "68000: running (last fetch %06X%s)" % (pc & 0xFFFFFF, "" if later_fetches is None or later_fetches != nf else ", but no new fetch between the two register reads")
    if not live >> 28 & 1:
        return "68000: stuck with no bus cycle open (stopped or halted), last fetch %06X" % (pc & 0xFFFFFF)
    main_cs, main_ok, ram_cs, ram_ok, ram_we, vsel, wsel = [buses >> i & 1 for i in range(7)]
    if main_cs and not main_ok:
        bus = "main (ROM)"
    elif ram_cs and not ram_ok:
        bus = ("VRAM %s" % ("write" if ram_we else "read")) if vsel else "work RAM" if wsel else "ram (no RAM there)"
    else:
        bus = "no memory bus (I/O or DTACK: main_cs %d ok %d, ram_cs %d ok %d)" % (main_cs, main_ok, ram_cs, ram_ok)
    return "68000: stuck on %s at %06X" % (bus, a)


def cmd_m68(d):
    w, w2 = m68_state(d.get("regs")[0]), m68_state(d.get("regs2")[0])
    m68_print("at dump time", w)
    print(m68_verdict(w, w2[9]))


def probes(r):
    return [reg(r, 0x100 + 4 * i, 4) for i in range(10)]


def cmd_probe(d):
    p, p2 = probes(d.get("regs")[0]), probes(d.get("regs2")[0])
    for i, name in enumerate(PROBES):
        x = "%08X" % p[i] if i > 5 else "%d" % p[i]
        y = "%08X" % p2[i] if i > 5 else "%d" % p2[i]
        print("  %-45s %s%s" % (name, x, "   (after the dump: %s)" % y if p[i] != p2[i] else ""))
    print("  -> last VRAM write on e_: byte address %08X, mask %04X (0 bits are written), data %04X" % (p[7] * 2, p[8] >> 16, p[8] & 0xFFFF))
    v = d.get("vram")[0]
    print("video RAM: %d of %d words not zero; object RAM: %d of %d" % (sum(1 for i in range(0, 0x40000, 2) if v[i:i + 2] != b"\0\0"), 0x20000, sum(1 for i in range(0x40000, 0x44000, 2) if v[i:i + 2] != b"\0\0"), 0x2000))
    print("verdict: VRAM writes issued %d / accepted %d" % (p[0], p[1]))


def main(a):
    one = {"m68": cmd_m68, "probe": cmd_probe, "regs": cmd_regs, "snd": cmd_snd, "nv": cmd_nv}
    if len(a) == 2 and a[0] in one:
        one[a[0]](Dump(a[1]))
    elif len(a) == 3 and a[0] in ("fb", "rom"):
        {"fb": cmd_fb, "rom": cmd_rom}[a[0]](Dump(a[1]), a[2])
    else:
        fatal(__doc__)


main(sys.argv[1:])
