#!/usr/bin/env python3
"""A SYNTHETIC CPS-2 .rom (no game data): a hand assembled 68000 program (encrypted with a random key by sim/full/enc) that fills scroll maps, both halves of the object RAM and a palette, takes the
vblank and raster interrupts, checks object / video / work RAM and talks to the Z80 through the QSound RAM; a Z80 program that answers and starts the DSP; a DSP16 program (own, not Capcom's) that reads 16
voices with the bus pattern of the real firmware; pseudo random graphics and samples.
usage: mkrom.py plain <words.bin>                      the 68000 program before encryption
       mkrom.py rom <jtcores dir> <enc.bin> <out.rom>     (NOBJ in the environment: objects per half, default 160)"""
import os, random, re, struct, sys

NOBJ = int(os.environ.get("NOBJ", "160"))
ORG = 0x400
code, labels, fix = [], {}, []
def here(): return ORG + 2 * len(code)
def w(*v): code.extend(x & 0xFFFF for x in v)
def l(v): w(v >> 16, v)
def label(n): labels[n] = here()
def bcc(op, n):                                      # word displacement
    w(op); fix.append((len(code), n)); w(0)
def movw(imm, a): w(0x33FC, imm); l(a)
def movb(imm, a): w(0x13FC, imm); l(a)
def lea(an, a): w(0x41F9 | an << 9); l(a)
def movd(dn, imm): w(0x303C | dn << 9, imm)
def dbra(dn, n): w(0x51C8 | dn); fix.append((len(code), n)); w(0)
def post(dn, an): w(0x30C0 | an << 9 | dn)           # move.w Dn,(An)+
def ldw(dn, a): w(0x3039 | dn << 9); l(a)            # move.w abs,Dn
def ldb(dn, a): w(0x1039 | dn << 9); l(a)
def stw(dn, a): w(0x33C0 | dn); l(a)                 # move.w Dn,abs
def addqw(a): w(0x5279); l(a)
FRAMES, RASTERS, ERRORS, QSOK, DONE = 0xFF9000, 0xFF9004, 0xFF9008, 0xFF900C, 0xFF9010

def program():
    w(0x46FC, 0x2700)
    for a in (FRAMES, RASTERS, ERRORS, QSOK, DONE): movw(0, a)
    movw(0x0008, 0x804040)                           # Z80 out of reset
    # scroll maps {code, attr}
    for base, cs, as_ in ((0x904000, 1, 7), (0x908000, 3, 5), (0x90C000, 1, 9)):
        lea(0, base); movd(0, 4095); movd(1, 0); movd(2, 0)
        n = "m%x" % base; label(n)
        w(0x3601); w(0x0243, 0x0FFF); post(3, 0)
        w(0x3602); w(0x0243, 0x007F); post(3, 0)
        w(0x0641, cs); w(0x0642, as_); dbra(0, n)
    # objects: base 0x7000, priorities, offsets; both halves of the object RAM (0x700000 / 0x708000)
    movw(0x7080, 0x400000); movw(0x4321, 0x400004); movw(0x0000, 0x400008); movw(0x0000, 0x40000A)
    for half in (0, 1):
        lea(0, 0x700000 + 0x8000 * half)
        movd(0, NOBJ - 1); movd(1, 0x0010 + 4 * half); movd(2, 0x0004); movd(4, 0x40)
        n = "o%d" % half; label(n)
        w(0x3601); w(0x0243, 0xE1FF); post(3, 0)     # x, priority in 15:13
        w(0x3602); w(0x0243, 0x20FF); post(3, 0)     # y, bank in 14:13 (0 and 1: 16 MB of graphics)
        post(4, 0)                                   # code
        w(0x3604); w(0x0243, 0x117F); post(3, 0)     # attr: up to 2 x 2 tiles, flips, palette
        w(0x0641, 0x2025); w(0x0642, 0x2005); w(0x0644, 0x0013)
        dbra(0, n)
        movd(1, 0); post(1, 0); movd(1, 0x8000); post(1, 0); movd(1, 0); post(1, 0); movd(1, 0xFF00); post(1, 0)
    # object RAM read back against a second computation of word 0 and 2 (coherence of posted writes)
    lea(0, 0x700000); movd(0, NOBJ - 1); movd(1, 0x0010); movd(4, 0x40)
    label("chk"); w(0x3601); w(0x0243, 0xE1FF); w(0xB658); bcc(0x6700, "c1"); addqw(ERRORS); label("c1")      # cmp.w (a0)+,d3
    w(0x5488)                                        # addq.l #2,a0
    w(0xB858); bcc(0x6700, "c2"); addqw(ERRORS); label("c2"); w(0x5488)
    w(0x0641, 0x2025); w(0x0644, 0x0013); dbra(0, "chk")
    # palette through work RAM and video RAM
    lea(0, 0xFF0000); movd(0, 3071); movd(1, 0x0123); label("pal"); w(0x3601); w(0x0043, 0xF000); post(3, 0); w(0x0641, 0x035B); dbra(0, "pal")
    for k, (s, d) in enumerate(((0xFF0000, 0x920000), (0x920000, 0x914000))):
        lea(0, s); lea(1, d); movd(0, 3071); label("cp%d" % k); w(0x32D8); dbra(0, "cp%d" % k)
    # row scroll table
    lea(0, 0x910000); movd(0, 1023); movd(1, 0); label("row"); w(0x3601); w(0x0243, 7); post(3, 0); w(0x0641, 1); dbra(0, "row")
    movw(0x06FE, 0x804166)
    for p in (0x28, 0x2A, 0x2C, 0x2E): movw(0, 0x804140 + p)
    movw(0x003F, 0x804170)
    movw(0x0106, 0x804152); movw(0x0070, 0x804150); movw(0x0000, 0x80414E)      # raster interrupt on one line
    for off, v in ((2, 0x9040), (4, 0x9080), (6, 0x90C0), (8, 0x9100), (0xC, 0), (0xE, 0x100), (0x10, 0x45), (0x12, 0x103), (0x14, 0x49), (0x16, 0x107), (0x20, 0), (0x22, 0x000F)):
        movw(v, 0x804100 + off)
    movw(0x9140, 0x80410A)
    w(0x46FC, 0x2000)                                # interrupts on
    # the Z80: 0x5A into its RAM (C000), 0xA5 comes back in C001
    movd(5, 0x2000); movb(0x5A, 0x618001)
    label("qs"); ldb(1, 0x618003); w(0x0C01, 0x00A5); bcc(0x6700, "qok"); movd(0, 200); label("qw"); dbra(0, "qw"); dbra(5, "qs"); bcc(0x6000, "qend")
    label("qok"); movw(0x600D, QSOK); label("qend"); movw(0x600D, DONE)
    label("loop"); movw(0x9140, 0x80410A); movd(0, 0x7FFF); label("w"); dbra(0, "w"); bcc(0x6000, "loop")
    label("vbl"); addqw(FRAMES); ldw(7, FRAMES); stw(7, 0x80410C); stw(7, 0x8040E0); w(0x4E73)
    label("ras"); addqw(RASTERS); w(0x4E73)
    label("bad"); addqw(ERRORS); w(0x4E73)
    for i, n in fix: code[i] = (labels[n] - (ORG + 2 * i)) & 0xFFFF
program()

if sys.argv[1] == "plain":
    img = [0x00FF, 0x8000, 0, ORG] + [0] * (ORG // 2 - 4) + code
    open(sys.argv[2], "wb").write(struct.pack("<%dH" % len(img), *img)); sys.exit(0)

jt, encf, out = sys.argv[2:5]
enc = open(encf, "rb").read(); key, enc = enc[:20], enc[20:]
main = bytearray(0x10000); main[:len(enc)] = enc
def vec(a, v): main[a:a + 4] = struct.pack("<2H", v >> 16, v & 0xFFFF)          # vectors are read as data: not encrypted
for v in range(2, 64): vec(4 * v, labels["bad"])
vec(0x68, labels["vbl"]); vec(0x70, labels["ras"])
# Z80: ld a,0x80; ld (D003),a (DSP out of reset); then answer the mailbox and send the DSP a command now and then
z = bytes([0xF3, 0x31, 0x00, 0xF0, 0xAF, 0x32, 0x00, 0xC0, 0x32, 0x01, 0xC0, 0x3E, 0x80, 0x32, 0x03, 0xD0])
loop = len(z)
z += bytes([0x3A, 0x00, 0xC0, 0xFE, 0x5A, 0x20, 0x05, 0x3E, 0xA5, 0x32, 0x01, 0xC0])                       # ld a,(C000); cp 5A; jr nz,+5; ld a,A5; ld (C001),a
z += bytes([0x21, 0x00, 0x20, 0x06, 0x20, 0x7E, 0x23, 0x10, 0xFC])                                          # ld hl,2000; ld b,32; l: ld a,(hl); inc hl; djnz l  (program ROM reads)
z += bytes([0xC3, loop & 0xFF, loop >> 8])
snd = bytearray(0x8000); snd[:len(z)] = z
# DSP16: per sample left then right, 8 voices each; the opcodes are the DSP16A manual's
SR = 0x2000                                          # voice stride
d = [0x51C0, 0x3800, 0x5130, 0x000C, 0x5190, 0x00FF, 0x5180, 0x02E8, 0x5110, 0x0000, 0x4500, 0x4100]        # pioc, auc, srta, sioc, y=0, a0=x, a1=x
d += [0x5100, 0x0100, 0x4100]                        # x = 0x0100; a1 = x: start offset
top = len(d)
for side, ps in ((0, 0x51E0), (1, 0x51D0)):
    d += [ps, 0x0000, 0x49A0, 0x70FF, 0x18F7, 0x70FF, 0x18F7]              # psel, sdx = a0, wait until the word has left
    for v in range(8):
        bank = side * 8 + v
        d += [0x5080, 0x8000 | bank, 0xF840] + [0x18F7] * 5 + [0x59D0] + [0x18F7] * 8 + [0xF840, 0x4500]      # bank, pdx0 = a1, x = sample, a0 = x
        d += [0x5110, SR, 0x37A0]                    # a1 += stride
d += [0x5110, 0x0001, 0x37A0, d and top]             # 16 strides of 0x2000 wrap to 0: + 1 per sample; goto top
fw = bytearray(0x2000)
for i, x in enumerate(d): fw[2 * i:2 * i + 2] = struct.pack("<H", x)
rnd = random.Random(1)
qs = bytearray(rnd.getrandbits(8) for _ in range(0x100000))
g8 = bytearray(rnd.randbytes(0x200000))
for i in range(0, len(g8), 64):                      # some transparent rows
    if rnd.random() < 0.25: g8[i:i + 8] = b"\xFF" * 8
gfx = bytearray()
for p in range(8): gfx += bytes(b ^ (0 if b == 0xFF else p) for b in g8)      # 16 MB, eight different 2 MB banks
payload = main + snd + qs + gfx + fw
hdr = bytearray(b"\xFF" * 64)
o = [len(main), len(main) + len(snd), len(main) + len(snd) + len(qs), len(main) + len(snd) + len(qs) + len(gfx)]
hdr[0:8] = struct.pack("<4H", *(x >> 10 for x in o))
toml = open(jt + "/cores/cps2/cfg/mame2mra.toml").read()
b = bytes.fromhex(re.search(r'offset=16, data="""\s*([0-9a-f ]+)"""', toml).group(1)); hdr[16:16 + len(b)] = b
hdr[40] = 0xFC; hdr[44:64] = key
open(out, "wb").write(hdr + payload)
print("mkrom: %s, %d bytes, program %d words, DSP %d words, %d objects" % (out, 64 + len(payload), len(code), len(d), NOBJ))
