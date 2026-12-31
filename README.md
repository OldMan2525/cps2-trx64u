# Capcom CPS-2 core for TRX64U-MultiCore

The Capcom CP System II arcade board (Super Street Fighter II Turbo, Street Fighter Alpha, Darkstalkers, Marvel vs. Capcom, 19XX and relatives) for the
[TRX64U-MultiCore](https://github.com/Jondalar/TRX64U-MultiCore) host on the Commodore 64 Ultimate: encrypted 68000 at 16 MHz, Z80, the QSound DSP running its own program, three scroll
layers, up to 32 MB of sprite graphics. The machine is [jotego's jtcps2](https://github.com/jotego/jtcores) (`cores/cps2`). It is a large (flat) core: host and core are one bitstream.
Credits: [CREDITS.md](CREDITS.md).

**Status: experimental, core id `cps2`, release v0.4.0 for host 0.4.0 (the machine of v0.3.7 with a new menu app). Super Street Fighter II Turbo plays on the C64 Ultimate with sound, music and voices, also with two players. It is the only game tested so
far; other games should load, but have not been tried.**

Each release has two files: `cps2.cor` for the XC7A50T (C64 Ultimate) and `cps2_100T.cor` for the XC7A100T. The host refuses the other one; in the cores folder the name is `cps2.cor`. The XC7A100T file runs on real hardware too (2026-12-31), the same as the other one.

## Make a .rom (you supply the game)
No game data is included or distributed here. You need your own MAME-style ROM zip, `qsound.zip` (the QSound chip's program, `dl-1425.bin`) and the game's `.mra` file from jotego's
[jtbin](https://github.com/jotego/jtbin) (`mra/`, the ones for `jtcps2`), then MiSTer's `mra` tool ([mra-tools-c](https://github.com/sebdel/mra-tools-c)):

    mra -z /folder/with/the/zips "Super Street Fighter II Turbo (World 940223).mra"

Copy the resulting `.rom` to the stick. The core takes images up to 45 MB.

## Use
Start the core, open the Library (F3), pick the `.rom`, **Run**. The game is also the "Game" slot on Home (**Reload the game**).

| Control | Player 1 | Player 2 |
|---|---|---|
| Stick | joystick port 1 | joystick port 2 |
| Button 1 | joystick fire | joystick fire |
| Buttons 2 / 3 / 4 / 5 / 6 | SPACE / Z / X / C / V | right SHIFT / `/` / `,` / `.` / `:` |
| Start | F1 | F7 |
| Coin | F5 | + |
| Service | F3 | = |

**USB pads (Xbox layout by default):** buttons 1 2 3 (punches) = X Y RB, buttons 4 5 6 (kicks) = A B LB, Start = Start, Back = Coin; D-pad or left stick. Change the map with
"Map buttons, pad 1 / 2".

**Settings:** *Video system* NTSC 60 Hz (default), PAL 50 Hz or PAL-60, for HDMI and the A/V port; 68000 speed (Fast: the video DMA does not stop the processor); test switch; QSound
level; joystick ports; pad map.

**Game settings:** the board has no DIP switches. "Test switch: On" opens the game's own test menu. The settings are kept per game in `cps2/saves/<game>.sav`; the task "Erase game
settings" starts the game with its defaults.

## Known limits
- Super Street Fighter II Turbo is silent in the title sequence while its own DEMO SOUND setting is OFF. To turn it on: Test switch On, 3 SYSTEM CONFIGURATION, DEMO SOUND ON, then EXIT
  with Start (this saves it).
- The game runs at the board's 59.64 Hz and the output at 60 Hz (or 50 Hz): every few seconds a frame is shown twice.
- More than about 84 sprite tiles on one line: the last ones are not drawn.
- The spinners of Eco Fighters and Puzz Loop 2 are not connected. Vertical games are not rotated.

## Build
See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md); how the port works: [docs/port-notes.md](docs/port-notes.md), [docs/rom-format.md](docs/rom-format.md), [docs/regs.md](docs/regs.md).

## Licence
GPL v3 or later: see [LICENSE](LICENSE) and [NOTICE](NOTICE). Provenance: [PROVENANCE.md](PROVENANCE.md).
