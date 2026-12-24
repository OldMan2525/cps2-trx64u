# How the port works, and what the simulation found

## Clocks
| Clock | Runs |
|---|---|
| clk48 | 68000 16 MHz (1/3, with catch-up after a slow bus cycle), Z80 8 MHz, video 8 MHz dot, all buses |
| clk96 | only the QSound DSP16 and its sample cache |
| ui_clk (host) | DDR2 side of the bridge and frame writer |

Upstream runs video and SDRAM at 96 MHz. Here they run at 48 MHz, as in the CPS-1 core, and each bus of the game goes to a cache in front of the DDR2 (`cps_mem.v`).

- **DSP16** (`JTDSP16_PH3`): one step every 3 clk96 instead of upstream's 2, so its long register paths have two clocks. A sample takes about 3750 of its 4000 clocks.
  The division unit waits one clock more. Upstream's instruction tests give the same results for both versions.
- **QSound samples** (`cps_qsnd.v`): 4 KB cache, two ways, next-line prefetch. `JTCPS15_CREDIT` lets the sample rate catch up after a late answer, so the pitch stays right.
- **Work RAM** is in block RAM; video and object RAM are in the DDR2 behind caches that see the 68000's writes.

## Two bugs of the shared CPS-1 video code at 48 MHz
Found by comparing the machine on our memory with the same machine on ideal memory. Both are in the CPS-1 core too (upstream code meant for 96 MHz).

1. **The scroll line buffer is chosen 89 dots too early.** `jtcps1_scroll.v` picks the buffer to show at `line_start` (dot 487), not where the line starts to be read. The engine has about
   2540 clocks per line instead of 3072. A line that takes longer shows the wrong line's pixels. Fix: `JTCPS1_SCR_LATE` takes it at dot 60.
2. **The tile row bank changes while the engine still draws from it.** At the first line of a new row of tiles, the last few pixels came from the next row. Fix: the engine's bank is held
   until it is done (`act_rd`).

These would look like occasional background splits.

## Simulation (`scripts/s12.sh`, results of 2026-12-23)
`s12.sh synth` generates a `.rom` without game data: an encrypted 68000 program with interrupts, raster splits and three moving scroll layers, a Z80 program, a DSP program that plays
samples, and 300 sprites. It runs the machine twice, on ideal memory and on our bridge with a DDR2 model.

| Check (14 frames, 300 sprites, DDR2 22-52 ui clocks) | Result |
|---|---|
| words delivered wrong, all buses | 0 |
| scroll lines late, sprite lines late, tile rows cut | 0, 0, 0 |
| QSound samples wrong / out of sequence | 0 / 0 |
| picture against frame buffer | equal |
| picture against ideal memory | equal but for one frame of the setup, while the picture is being switched on |
| slower DDR2 (40-80 ui clocks) | still 0 / 0 / 0 |
| much slower (60-120) | data still right, 14 of 2466 scroll lines late |

Sprite limit: about 84 tiles of 16 pixels on one line (upstream at ideal memory about 104). More than that drops the last ones.

The Vivado build of v0.3.6 fits and closes with WNS +0.078 ns. On the C64 Ultimate, `ssf2t` plays with sound (2026-12-23). No other game has been tried.
v0.3.7 (host 0.3.7, output level doubled) closes with the same margin and plays the same, two players and saved settings included (2026-12-24).

## Size (open-source yosys, the same flow for both cores)
| | LUT | block RAM tiles | DSP |
|---|---|---|---|
| CPS-1 core | 23,779 | 42.0 | 11 |
| CPS-2 core | 19,582 | 53.5 | 8 |

yosys counts more LUTs than Vivado (CPS-1 in Vivado: about 12.5k) and slightly fewer block RAMs. The CPS-2 needs fewer LUTs and about 11 more block RAM tiles: 55 to 57 tiles
estimated for Vivado, plus 13 to 16.5 of the host, of the 75 of the XC7A50T. The v0.3.6 build fits.

Where they go: work RAM 16, four caches 4 to 5 each, sprites 4.5, video DMA 3.5, DSP 3, Z80 RAM 2, fx68k microcode 1.5, scroll 1.5, QSound samples 1.
If a later version does not fit: `SB_OBJ` and `SB_MAIN` in `rtl/cps_mem.v` from 9 to 8 (one tile each, half the cache), then `SHADOW` = 0 in `rtl/cps_core.v` (half a tile).
