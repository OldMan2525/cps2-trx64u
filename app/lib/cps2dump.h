// "Save debug dump": the state of the real board in one file on a USB stick (docs/debug-dump.md), read with scripts/s13.sh. Pure: CoreFs and CoreIo only, so a bench runs it against
// a model. Registers over the core window (the probes after a PR_SNAP), the EEPROM through its port, memory over the application's own DDR2 window. The machine is not held.
#ifndef CPS2_DUMP_H
#define CPS2_DUMP_H

#include "ctx.h"
#include "cps2load.h"

#define CPS_DUMP_NAME    "cps2dump.bin"
#define CPS_DUMP_VERSION 1u
#define CPS_DUMP_HDR     512u             // file header with the section table
#define CPS_DUMP_ENTRY   32u              // bytes of one section entry, the first at offset 32
#define CPS_DUMP_REGS    0x2E0u           // register window 000-2DF (header window 200-23F, 68000 and sound probes 2A0-2D7)
#define CPS_DUMP_VRAM    CPS_VRAM_BYTES   // video RAM + object RAM
#define CPS_DUMP_FB      (384u * 224u * 2u)
#define CPS_DUMP_VEC     0x1000u          // at rom_base (68000 vectors, encrypted program)
#define CPS_DUMP_GFX     0x10000u         // at rom_base + gfx_off, natural order

#define CPS_DUMP_F_FB_VALID  0x1u         // FB_LATEST b7 was set
#define CPS_DUMP_F_BAD_FB    0x2u         // fb_base / fb_stride pointed outside the window: the application's defaults were read
#define CPS_DUMP_F_BAD_VRAM  0x4u         // vram_base did: default
#define CPS_DUMP_F_BAD_ROM   0x8u         // rom_base / gfx_off / fw_off did: sections vec / gfx / fw are empty

// Writes the file into the root of the first medium that takes it (/usb0 .. /usb3, /sd), replacing an older one. 0 with the path in `path`, or 1 with a reason in msg.
int cps_dump(CoreCtx *c, char *path, int pathlen, uint32_t *bytes, char *msg, int msglen);

#endif
