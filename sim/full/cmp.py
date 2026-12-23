#!/usr/bin/env python3
"""S12: compares the frames of the two sim modes. usage: cmp.py <out dir with ideal/ and ours/>
1. ours: the game's own picture (RGB565) against what cps_pixw put in the DDR2 frame buffer (suspect: the frame writer)
2. ideal against ours: the game's picture with ideal memory against the one with our bridge (suspect: data, header, coherence)"""
import os
import sys

W, H = 384, 224
top = sys.argv[1]


def hashes(mode):
    p = os.path.join(top, mode, "hashes.txt")
    if not os.path.exists(p):
        return None
    return {int(s[0]): s[1:] for s in (ln.split() for ln in open(p) if ln[0] != "#") if len(s) == 4}


def load(mode, name):
    return open(os.path.join(top, mode, "frames", name), "rb").read()


def rows888(n, mode):
    d = load(mode, "g_%05d.rgb" % n)
    return [d[3 * W * y:3 * W * (y + 1)] for y in range(H)]


def rows565_of_888(n):
    out = []
    for r in rows888(n, "ours"):
        b = bytearray()
        for x in range(W):
            v = (r[3 * x] >> 3) << 11 | (r[3 * x + 1] >> 2) << 5 | r[3 * x + 2] >> 3
            b += v.to_bytes(2, "little")
        out.append(bytes(b))
    return out


def first_diff(a, b, bpp):
    for y in range(H):
        if a[y] != b[y]:
            for x in range(W):
                pa, pb = a[y][bpp * x:bpp * (x + 1)], b[y][bpp * x:bpp * (x + 1)]
                if pa != pb:
                    n = sum(1 for k in range(H) if a[k] != b[k])
                    return "line %d pixel %d: %s / %s; %d of %d lines differ" % (y, x, pa.hex(), pb.hex(), n, H)
    return "identical"


ours, ideal = hashes("ours"), hashes("ideal")
if ours:
    bad = [n for n in sorted(ours) if ours[n][1] != ours[n][2]]
    print("GAME vs FRAME BUFFER (ours): %d frames, %d differ" % (len(ours), len(bad)))
    if bad:
        n = bad[0]
        g = rows565_of_888(n)
        d = load("ours", "fb_%05d.565" % n)
        f = [d[2 * W * y:2 * W * (y + 1)] for y in range(H)]
        print("  first differing frame %d: %s" % (n, first_diff(g, f, 2)))
        where = {}
        for y in range(H):
            where.setdefault(g[y], y)
        offs = [where[f[y]] - y if f[y] in where else None for y in range(H)]
        print("  frame buffer line -> game line offset (every 8th line): %s" % " ".join("-" if o is None else str(o) for o in offs[::8]))
        print("  last differing frame %d" % bad[-1])
if ours and ideal:
    common = sorted(set(ours) & set(ideal))
    bad = [n for n in common if ours[n][0] != ideal[n][0]]
    print("IDEAL vs OURS (game picture): %d frames compared, %d differ at the same frame number" % (len(common), len(bad)))
    if bad:
        by_hash = {}
        for n in sorted(ideal):
            by_hash.setdefault(ideal[n][0], []).append(n)
        nowhere = [n for n in bad if ours[n][0] not in by_hash]
        shifted = [(n, min(by_hash[ours[n][0]], key=lambda k: abs(k - n)) - n) for n in bad if ours[n][0] in by_hash]
        print("  of those: %d equal another ideal frame (timing only; offsets %s), %d match no ideal frame" % (len(shifted), sorted(set(o for _, o in shifted))[:10], len(nowhere)))
        for label, lst in (("first differing", bad), ("first matching no ideal frame", nowhere)):
            if lst:
                n = lst[0]
                print("  %s: frame %d: %s" % (label, n, first_diff(rows888(n, "ideal"), rows888(n, "ours"), 3)))
for mode in ("ideal", "ours"):
    p = os.path.join(top, mode, "trace.txt")
    if os.path.exists(p):
        t = open(p).read().splitlines()
        for ln in [x for x in t if x.startswith("SUMMARY ")]:
            if ("SUMMARY bus" in ln and ("bus scr" in ln or "bus obj" in ln or "WRONG 0 " not in ln)) or "scroll engine" in ln:
                print("%s %s" % (mode, ln[8:]))
        bd = [x for x in t if x.startswith("BADDATA")]
        for ln in bd[:5]:
            print("%s %s" % (mode, ln))
        fr = [x for x in t if x.startswith("FRAME ")]
        if fr:
            print("%s last %s" % (mode, fr[-1]))
