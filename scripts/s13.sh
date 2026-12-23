#!/usr/bin/env bash
# Reads the board's debug dump (app task "Save debug dump" -> cps2dump.bin on the stick). docs/debug-dump.md.
#   s13.sh regs [dump]              the core's registers and the header window, decoded
#   s13.sh m68  [dump]              the 68000 probes, with the verdict line
#   s13.sh snd  [dump]              Z80, QSound DSP and sample reads, with the verdict line
#   s13.sh fb   [dump]              newest frame buffer -> $OUT/board_fb.png
#   s13.sh rom  [dump] [rom]        68000 program start, 64 KB of graphics and the DSP's program in the DDR2 against the .rom file
#   s13.sh nv   [dump]              the EEPROM
#   s13.sh probe [dump]             the DDR2 write probes
#   s13.sh all  [dump]              all of them
# defaults: dump ~/cps2dump.bin, rom ~/cps2-roms/ssf2t.rom; env OUT (~/cps2-sim-out)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$HOME/cps2-sim-out}
STAGE=${1:-}
DUMP=${2:-$HOME/cps2dump.bin}
ROM=${3:-$HOME/cps2-roms/ssf2t.rom}
die() { echo "FATAL: $*"; exit 1; }
case "$STAGE" in regs|fb|rom|probe|m68|snd|nv|all) ;; *) sed -n 2,11p "$0"; exit 2;; esac
[ -f "$DUMP" ] || die "no file $DUMP (copy cps2dump.bin from the stick to the VM, or give its path)"
mkdir -p "$OUT"
rc=0
for s in $([ "$STAGE" = all ] && echo regs m68 snd fb rom nv probe || echo "$STAGE"); do
  echo "--- $s"
  case "$s" in
    fb)  python3 -I "$HERE/s13.py" fb "$DUMP" "$OUT/board_fb.png" || rc=1;;
    rom) if [ -f "$ROM" ]; then python3 -I "$HERE/s13.py" rom "$DUMP" "$ROM" || rc=1; else echo "no $ROM: the DDR2 is not compared with the .rom"; [ "$STAGE" = all ] || rc=1; fi;;
    *)   python3 -I "$HERE/s13.py" "$s" "$DUMP" || rc=1;;
  esac
done
exit $rc
