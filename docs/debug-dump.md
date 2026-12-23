# Save debug dump

The app task writes `cps2dump.bin` into the root of the first USB stick or SD card that takes a file. The game keeps running. On the VM: `scripts/s13.sh all ~/cps2dump.bin`.

512 bytes header: `CPS2DUMP`, then little endian 32 bit words: version (1), header size, file size, number of sections, flags, app time in ms. Then 32 bytes for each section: name (8),
offset, size, DDR2 address, a word of its own.

| Section | Contents |
|---|---|
| regs, regs2 | register window 000-2DF before and after the memory was read (docs/regs.md) |
| vram | 256 KB video RAM + 16 KB object RAM |
| fb | the newest frame buffer (384 x 224 RGB565) |
| vec, gfx, fw | from the DDR2: the first 4 KB of the program, 64 KB of graphics (natural order), the DSP program |
| nv | the EEPROM |

Flags: 1 frame buffer valid, 2 / 4 / 8 the frame buffer / VRAM / ROM registers pointed outside the window.

`s13.sh m68` ends with a verdict on the 68000, `snd` with one on Z80, DSP and samples, `rom` compares the DDR2 with the `.rom`.
