# Provenance

Where every third-party or derived part comes from and what was changed. State: 2026-12-29.

## Upstream (fetched at build time, not stored here)
| Upstream | Commit |
|---|---|
| https://github.com/jotego/jtcores (`cores/cps2`, `cores/cps1`, `cores/cps15`, `modules/jtframe`, submodules fx68k `1217ab8`, jtdsp16 `71fa564`) | `b25314ad8e978e13e678ecca1e1ed0467249e105` |
| https://github.com/jotego/jteeprom | `72a28e36e3b4ea737e861eef662287f769fd1dc9` |
| https://github.com/Jondalar/TRX64U-MultiCore (build environment) | tag `v0.3.10` (`2395b4d8`); host copy and layer 2 template from tag `v0.3.7` (`d33b827`) |

## Changes to upstream
`patches/cps2-trx.patch` (applied by `scripts/s1.sh` / `s9.sh` in the build tree, where it is also stored with checksums and a NOTICE). Each change is behind a define (`synth/defines`),
or adds an output or a clock port:

| File | Change |
|---|---|
| jtcps1_dma.v, jtcps1_video.v, jtcps1_pal.v | as in the CPS-1 core: tile-map tap, `JTCPS1_PAL_6CLK`, `JTCPS1_DMA_PRELOAD`, `JTCPS1_DMA_EARLY`; the tile row bank held while the engine reads it (`JTCPS1_SCR_LATE`) |
| jtcps1_scroll.v | the line buffer is chosen when it is read (`JTCPS1_SCR_LATE`) |
| jtcps2_game.v, jtcps2_main.v | debug taps; a clk96 for the sound board |
| jtcps15_sound.v | sample period with credit for late memory (`JTCPS15_CREDIT`) |
| jtdsp16.v, jtdsp16_div.v | one step every three clocks (`JTDSP16_PH3`) |

`synth/jtcps2_header.v` and `synth/mem_ports.inc` are hand-written stand-ins for files that jotego's jtframe tool generates.

## Taken or adapted
| File here | Source |
|---|---|
| rtl/cps_mem.v, cps_cache.v, cps_scr_shadow.v, cps_hdr.v, cps_probe.v, cps_m68probe.v, cps_cen.v, tools/, scripts/, sim/ | OldMan2525/cps1-trx64u |
| rtl/cps_audio.v, cps_pad.v, cps_regs.v, cps_raster.v, cps_pixw.v, cps_clk.v, cps_cfgsync.v | the Neo Geo core's modules of TRX64U-MultiCore (each header says so), through the CPS-1 core |
| app/lib/cps2.cc, app/*.toml | the shape of cores/neogeo/app |
| app/lib/hk_defaults.h | copy of the core apps' shared header |
| layer2_cps2.v, mono/ (not stored here) | generated in the build tree by tools/gen_layer2.py (from cores/neogeo/layer2_neogeo.v) and tools/gen_mono.py (from cores/snes/mono) |
| tools/check_no_roms.sh, .github/workflows/registry.yml | OldMan2525/cps1-trx64u |

The rest was written for this project by OldMan2525: cps_qsnd.v, cps_lutc.v, cps_fw.v, cps_nv.v, cps_core.v, the loader and the EEPROM file.
