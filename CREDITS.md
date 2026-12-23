# Credits

## The machine
- **Jose Tejada (jotego)**: jtcps2, jtcps1, jtcps15, jtframe, jtdsp16 (the QSound DSP), jteeprom, from [jtcores](https://github.com/jotego/jtcores) at `b25314a`.
  jotego's MRAs (jtbin) are the source of the `.rom` layout.
- **Jorge Cwik**: fx68k (68000).
- **Daniel Wallner**, **MikeJ** and **Sorgelig**: T80 (Z80).

## The platform
- **Alex Damhuis / Jondalar**: [TRX64U-MultiCore](https://github.com/Jondalar/TRX64U-MultiCore), the host; the Neo Geo core's layer-2 shell, app, pad, register, raster, save and
  frame-writer patterns; the Super Nintendo core's flat host copy.

## This repository
- Glue (DDR2 bridge and caches, QSound sample cache, DSP program loader, EEPROM port, frame writer, video raster, audio, controls, registers), the patch to the machine, the core app,
  build scripts and benches: **OldMan2525**. Based on the [CPS-1 core](https://github.com/OldMan2525/cps1-trx64u).
