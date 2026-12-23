# The .rom file and the DDR2

One game = one MiSTer pre-assembled `.rom`: jotego's MRA (jtbin, `<rbf>jtcps2</rbf>`) through the `mra` tool with the game's zip **and `qsound.zip`**.

| File bytes | Contents |
|---|---|
| 0-7 | starts of audiocpu, qsound, gfx, firmware in the payload: little endian 16 bit, in KB |
| 8-9 | start of scorecode, 0xFFFF without one |
| 16-33 | CPS-B configuration |
| 40 | b1:0 joymode (0 six buttons, 1 Puzz Loop 2, 2 Eco Fighters, 3 four buttons) |
| 41 | PCB id |
| 44-63 | decryption key |
| 64.. | maincpu (encrypted), audiocpu (Z80), qsound (samples), gfx, firmware (`dl-1425.bin`, 8 KB), scorecode if any |

`ssf2t`: 3.5 MB, 256 KB, 4 MB, 16 MB, 8 KB: 24.9 million bytes.

The app (`app/lib/cps2load.cc`) copies the payload to the DDR2 byte for byte, except the graphics. In every 2 MB block of these, the first 8 bytes of each 16 go to the lower megabyte and
the other 8 to the upper one (MAME's cps2 unshuffle). The pixels of a tile row then lie side by side. `cps_core.v` turns the game's dump-order addresses round to match.

| DDR2 | Use |
|---|---|
| 0x01000000 | video RAM 256 KB, object RAM 16 KB at +0x40000 |
| 0x01100000 | four frame buffers, 256 KB apart |
| 0x01200000 - 0x03EFFFFF | payload, 45 MB at most |

After the release the gateware replays the 64 header bytes into the game, copies the 8 KB firmware into the QSound DSP and only then lets the game start. The app compares the sum of
those 8 KB (`FW_SUM`) with the file's.

The EEPROM (93C46, 128 bytes) is loaded from `<core folder>/saves/<game>.sav`, or is blank (0xFF) for a new game. A changed EEPROM is written back two to four seconds after the change
and before another game is loaded.

The header and region rules of the loader were checked against all 360 `jtcps2` MRAs of jtbin (2026-12-23): every one loads, the largest is 44.3 MB.
