// The MiSTer pre-assembled .rom of a CPS-2 game (jotego's MRA + the mra tool, 64 header bytes): what the header says, where the payload goes in the DDR2 and what the core is told
// (docs/rom-format.md). Pure: CoreFs and CoreIo only, so a bench runs it against a model of the register block and the DDR2 (app/tests/test_cps2load.cc).
//
// File: 64 header bytes, then maincpu (encrypted 68000 program) | audiocpu (Z80) | qsound (samples) | gfx | firmware (the QSound DSP's program dl-1425.bin, 8 KB) [| scorecode].
// Header: bytes 0-7 the starts of audiocpu, qsound, gfx and firmware in the payload, little endian 16 bit, in KB; 8-9 the start of scorecode or 0xFFFF; 16-33 the CPS-B
// configuration; 40 b1:0 joymode; 44-63 the decryption key. The core replays the 64 bytes into the game after its reset.
// The payload goes into the DDR2 byte for byte, but for the graphics: the .rom has them in dump order, the DDR2 gets them in natural order (cps_gfx_put), so that the pixels
// of a tile lie side by side and one DDR2 read brings a whole row of them.
#ifndef CPS2_LOAD_H
#define CPS2_LOAD_H

#include "ctx.h"

// The DDR2 map of the application: offsets from the DDR2 window at 0x01000000. The CPU writes below 0x03F00000, all of this is inside. The firmware's RAM disk "Temp" at 0x02000000
// exists only while the C64U's own bitstream runs: a large core has the memory to itself (the Neo Geo core uses it the same way).
#define CPS_DDR_BASE    0x01000000u
#define CPS_W_VRAM      0x00000000u     // vram_base: 256 KB video RAM, then 16 KB object RAM
#define CPS_VRAM_BYTES  0x00044000u
#define CPS_W_FB        0x00100000u     // four frame buffers 256 KB apart (384 x 224 x 2 = 168 KB), 0x01100000..0x011FFFFF
#define CPS_FB_STRIDE_B 0x00040000u
#define CPS_W_ROM       0x00200000u     // rom_base: payload byte 0
#define CPS_ROM_MAX     0x02D00000u     // 45 MB: ends at the CPU's write limit (the largest set is 44.3 MB)
#define CPS_FW_BYTES    0x2000u         // dl-1425.bin
#define CPS_FW_CRC      0xD6CF5EF5u     // of the known dump

struct CpsPlan {
    uint8_t hdr[64];                    // the file's header, byte for byte
    uint32_t payload;                   // payload bytes (file size - 64)
    uint32_t rom_base;                  // DDR2 byte address of payload byte 0 (absolute)
    uint32_t snd_off, qsnd_off, gfx_off, fw_off;   // bytes from rom_base: the registers of the same names
    uint32_t gfx_len;
    uint32_t scr_off;                   // the scroll layers' graphics: 8 MB behind gfx_off, or gfx_off itself for a game with 8 MB or less
    // filled by cps_load
    uint16_t fw_sum;                    // 16 bit sum of the DSP program's bytes: the core sums what it copied (register FW_SUM)
    bool fw_known;                      // the CRC is dl-1425.bin's
};

// The header of a file of `file_size` bytes against what this core can run. 0, or a reason in msg.
int cps_plan(const uint8_t *hdr64, uint64_t file_size, CpsPlan *out, char *msg, int msglen);

// Where byte `n` of the graphics region (dump order) goes: in every 2 MB block the first 8 bytes of each 16 fill the lower megabyte, the other 8 the upper one.
static inline uint32_t cps_gfx_natural(uint32_t n)
{
    return (n & ~0x1FFFFFu) | (n & 8u) << 17 | (n & 0x1FFFF0u) >> 1 | (n & 7u);
}

// Reads the file, checks its header, writes the payload into the DDR2 in chunks, reads samples of every chunk back, and at the end a piece of every chunk again (memory that
// answers at two addresses would show). The machine must be held. Does not touch the core's registers. 0, or a reason in msg. `ms` (may be null) gets the time it took.
int cps_load(CoreCtx *c, const char *path, CpsPlan *plan, char *msg, int msglen, uint32_t *ms);

// The plan into the core: region registers, vram_base, the 64 header bytes, all read back. 0, or a reason in msg.
int cps_write_plan(CoreIo *io, const CpsPlan &plan, char *msg, int msglen);

// The game's EEPROM (93C46, 128 bytes), one byte at a time through the core's port. Reading does not disturb a running game; write only while it is held. False: no answer.
#define CPS_NV_BYTES 128
bool cps_nv_read(CoreIo *io, uint8_t out[CPS_NV_BYTES]);
bool cps_nv_write(CoreIo *io, const uint8_t in[CPS_NV_BYTES]);

void cps_wr32(CoreIo *io, uint32_t reg, uint32_t v);
uint32_t cps_rd32(CoreIo *io, uint32_t reg);

#endif
