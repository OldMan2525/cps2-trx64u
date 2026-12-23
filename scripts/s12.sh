#!/usr/bin/env bash
# full-machine Verilator sim of the CPS-2 core (sim/full). Frames and traces go to ~/cps2-sim-out, never into the repo.
#   s12.sh build                      both models (needs ~/jtcores, or JT=<dir>)
#   s12.sh ideal [rom] [frames]       jtcps2_game with ideal memory         (rom default ~/cps2-roms/ssf2t.rom, frames 600)
#   s12.sh ours  [rom] [frames]       cps_core with our DDR2 bridge and frame writer
#   s12.sh cmp                        game picture vs frame buffer, ideal vs ours
#   s12.sh synth [frames] [objects]   build + both modes on a generated .rom without game data (encrypted 68000 program, own Z80 and DSP programs) + cmp
#   s12.sh all   [rom] [frames]       build ideal ours cmp
# env: JT, OUT (~/cps2-sim-out), PPM (a picture every N frames, 10), DIRTY=1 (DDR2 starts with junk, ours only)
#      VRAM=N (ideal / ours: also write vram_N.bin of frame N), SHADOW=0 (at build: ours without the scroll prefetcher), LAT (ideal memory latency, clk48, 3), LATMIN LATRND (ours: DDR2 read latency in ui clocks, 22 + 0..30)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
SIM=$HERE/sim/full
JT=${JT:-$HOME/jtcores}
OUT=${OUT:-$HOME/cps2-sim-out}
ROM_DEF=$HOME/cps2-roms/ssf2t.rom
if [ -x "$HOME/tools/oss-cad-suite/bin/verilator" ]; then VERILATOR=${VERILATOR:-$HOME/tools/oss-cad-suite/bin/verilator}; else VERILATOR=${VERILATOR:-verilator}; fi
die() { echo "FATAL: $*"; exit 1; }

build() {
  [ -d "$JT/cores/cps2" ] || die "$JT/cores/cps2 missing (run scripts/s0.sh fetch)"
  command -v "$VERILATOR" >/dev/null || die "no verilator"
  local args=() incs=("-I$HERE/synth" "-I$SIM") defs=() tag path line m
  while read -r tag path _; do
    case "$tag" in
      inc)        incs+=("-I$JT/$path");;
      v|sv|lint)  args+=("$JT/$path");;
      local)      args+=("$HERE/synth/$path");;
    esac
  done < "$HERE/synth/files.f"
  args+=("$HERE/rtl/cps_cen.v")
  while read -r line; do
    line=${line%%//*}; line=${line//[[:space:]]/}
    [ -n "$line" ] && defs+=("-D$line")
  done < "$HERE/synth/defines"
  mkdir -p "$OUT/build/patched"
  # the machine with patches/cps2-trx.patch, in patched copies: $JT stays untouched
  local fixed="cores/cps1/hdl/jtcps1_dma.v cores/cps1/hdl/jtcps1_video.v cores/cps1/hdl/jtcps1_pal.v cores/cps1/hdl/jtcps1_scroll.v cores/cps2/hdl/jtcps2_game.v cores/cps2/hdl/jtcps2_main.v cores/cps15/hdl/jtcps15_sound.v modules/jtdsp16/hdl/jtdsp16.v modules/jtdsp16/hdl/jtdsp16_div.v" k
  for k in $fixed; do cp "$JT/$k" "$OUT/build/patched/"; done
  patch -s -d "$OUT/build/patched" -p1 < "$HERE/patches/cps2-trx.patch" || die "patches/cps2-trx.patch does not apply to $JT"
  for k in "${!args[@]}"; do [ -f "$OUT/build/patched/${args[$k]##*/}" ] && args[$k]="$OUT/build/patched/${args[$k]##*/}"; done
  for m in ${1:-i b}; do
    local top=sim${m}_top cc=ideal extra=()
    if [ $m = b ]; then
      cc=ours
      local f
      for f in core mem cache lutc qsnd fw nv regs hdr pixw audio pad cfgsync raster scr_shadow probe m68probe; do extra+=("$HERE/rtl/cps_$f.v"); done
      extra+=("$SIM/cps_clk_sim.v" "-GSHADOW=${SHADOW:-1}")
    fi
    echo "s12: verilating $top ($("$VERILATOR" --version | cut -d' ' -f1-2))"
    "$VERILATOR" --cc --exe --build -j "$(nproc)" --top-module $top --Mdir "$OUT/build/$m" -o sim \
      -O3 --x-assign fast --x-initial fast --noassert --timescale 1ns/1ps \
      -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD \
      -CFLAGS "-O2 -std=c++17 -I$SIM" -DJTFRAME_VZ80 "${defs[@]}" "${incs[@]}" "${args[@]}" "${extra[@]}" "$SIM/$top.v" "$SIM/$cc.cc" \
      > "$OUT/build/$m.log" 2>&1 || { grep -E '%Error|error:' "$OUT/build/$m.log" | head -20; die "build of $top failed: $OUT/build/$m.log"; }
  done
  echo "s12: build ok"
}

run() {   # run <ideal|ours> <rom> <frames>
  local mode=$1 rom=$2 frames=$3 m=i extra=()
  [ $mode = ours ] && m=b
  [ -f "$rom" ] || die "no rom at $rom"
  rom=$(readlink -f "$rom")
  [ -x "$OUT/build/$m/sim" ] || die "not built (s12.sh build)"
  [ "${DIRTY:-0}" = 1 ] && [ $mode = ours ] && extra+=(--dirty)
  [ -n "${VRAM:-}" ] && extra+=(--vram-at "$VRAM")
  local dir=${OUT_RUN:-$mode}
  rm -rf "${OUT:?}/$dir"; mkdir -p "$OUT/$dir/frames" "$OUT/work"
  cp -f "$JT"/modules/fx68k/hdl/*.mem "$JT"/cores/cps1/hdl/pal_lut.hex "$OUT/work/"
  echo "s12: $mode, $frames frames (printed: seconds per frame and minutes left); pictures in $OUT/$dir"
  ( cd "$OUT/work" && "$OUT/build/$m/sim" --rom "$rom" --out "$OUT/$dir" --frames "$frames" --ppm "${PPM:-10}" --lat "${LAT:-3}" --latmin "${LATMIN:-22}" --latrnd "${LATRND:-30}" "${extra[@]}" ) \
    | grep -vE 'INFO: Read|^- ' | tee "$OUT/$dir.log"
}

mkrom() {   # the synthetic .rom: the program is encrypted by upstream's own decryptor run backwards
  local H=$JT/cores/cps2/hdl
  mkdir -p "$OUT/enc"
  export NOBJ=$1
  python3 -I "$SIM/mkrom.py" plain "$OUT/enc/plain.bin"
  [ -x "$OUT/enc/b/enc" ] || "$VERILATOR" --cc --exe --build --Mdir "$OUT/enc/b" -o enc -O3 -Wno-fatal -Wno-lint -Wno-style --top-module enc_top "$SIM/enc/enc_top.v" \
    "$H"/jtcps2_{decrypt,keyload,fn1,fn2,fn_sbox,sbox,dec_ctrl}.v "$SIM/enc/enc.cc" > "$OUT/enc/build.log" 2>&1 || { tail -5 "$OUT/enc/build.log"; die "build of the encrypter"; }
  cmp -s "$OUT/enc/plain.bin" "$OUT/enc/plain.last" || { "$OUT/enc/b/enc" "$OUT/enc/plain.bin" "$OUT/enc/enc.bin" 7 || die "encrypter"; cp "$OUT/enc/plain.bin" "$OUT/enc/plain.last"; }
  python3 -I "$SIM/mkrom.py" rom "$JT" "$OUT/enc/enc.bin" "$OUT/synthetic.rom"
}

cmp_() { python3 -I "$SIM/cmp.py" "$OUT" | tee "$OUT/cmp.txt"; }

case "${1:-}" in
  build) build;;
  ideal) run ideal "${2:-$ROM_DEF}" "${3:-600}";;
  ours)  run ours "${2:-$ROM_DEF}" "${3:-600}";;
  cmp)   cmp_;;
  synth) build; mkrom "${3:-160}"
         run ideal "$OUT/synthetic.rom" "${2:-8}"; run ours "$OUT/synthetic.rom" "${2:-8}"; cmp_;;
  all)   build; run ideal "${2:-$ROM_DEF}" "${3:-600}"; run ours "${2:-$ROM_DEF}" "${3:-600}"; cmp_;;
  *) sed -n 2,13p "$0"; exit 2;;
esac
