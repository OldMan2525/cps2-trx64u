// enc <plain words LE> <out> <seed>: writes 20 key bytes, then the encrypted words (as 68000 program fetches see them decrypted to the input)
#include "Venc_top.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <cstdint>
int main(int c, char **v) {
    Venc_top t; FILE *f = fopen(v[1], "rb"); std::vector<uint16_t> p; uint8_t b[2]; while (fread(b, 1, 2, f) == 2) p.push_back(b[0] | b[1] << 8); fclose(f);
    auto clk = [&]() { t.clk = 0; t.eval(); t.clk = 1; t.eval(); };
    srand(atoi(v[3])); uint8_t key[20];
    for (;;) {
        for (int i = 0; i < 20; i++) { key[i] = rand() >> 8; t.prog_din = key[i]; t.prog_we = 1; clk(); t.prog_we = 0; clk(); clk(); }
        clk(); clk(); if (t.dec_en && (t.rng & 0x3FF) >= 4 && (t.rng & 0x3FF) < 0x100) break;
    }
    f = fopen(v[2], "wb"); fwrite(key, 1, 20, f); int diff = 0;
    for (size_t a = 0; a < p.size(); a++) {
        t.addr = a; clk(); clk(); clk(); int x; for (x = 0; x < 65536; x++) { t.din = x; clk(); clk(); if (t.dout == p[a]) break; }
        if (x == 65536) { printf("enc: word %zu has no cipher\n", a); return 1; }
        diff += x != p[a]; b[0] = x; b[1] = x >> 8; fwrite(b, 1, 2, f);
    }
    fclose(f); printf("enc: %zu words, %d changed, range %04X\n", p.size(), diff, t.rng); return 0;
}
