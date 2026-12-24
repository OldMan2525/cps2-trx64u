#!/usr/bin/env bash
# the core's app (cores/cps2/app of the TRX tree): install the files of this repository, check them, link the app with the SDK, pack the .cor. Runs on the VM (host `multicore`, user `rix`);
# this repo is cloned there as ~/cps2-plan. The TRX tree is ~/trx-cps2 on branch cps2-0.3.7 (S9 made it). Nothing here needs Vivado except what build_core.sh already did.
#   bash ~/cps2-plan/scripts/s10.sh install   gen_regs.py check, then app/{desc,sdk,ue2emu,gateware}.toml -> cores/cps2/app, app/lib/* + app/cps2_regs.h -> cores/cps2/app/lib, app/tests/* -> cores/cps2/app/tests
#   bash ~/cps2-plan/scripts/s10.sh check     scripts/s10_check.sh all against the TRX tree: desc.toml compiles, the driver table, cps2.cc / cps2load.cc compile (host g++, base headers),
#                                             the compiled-in descriptor equals the record, the native loader bench (needs g++ and python3 only, ~20 s)
#   bash ~/cps2-plan/scripts/s10.sh nolink    tools/sdk_core_app.sh ... --no-link with the SDK package of the last build_core.sh run: the real generation (record against [sizes], driver table,
#                                             library table, sources found in the package), no RISC-V compiler needed
#   bash ~/cps2-plan/scripts/s10.sh link      the real link in the build image (docker 1541u-build:latest, riscv32-unknown-elf-gcc): ~/cps2-app/cps2.app (+ .map, .elf, .desc.bin)
#   bash ~/cps2-plan/scripts/s10.sh pack      tools/pack_large_cor.sh with the flat bitstream of build_core.sh cps2 and ~/cps2-app/cps2.app -> ~/cps2-cor/cps2.cor (refuses a bitstream older than the gateware)
#   bash ~/cps2-plan/scripts/s10.sh commit    one commit of cores/cps2/app in the TRX tree (branch cps2-0.3.7)
#   bash ~/cps2-plan/scripts/s10.sh all       install check nolink (then link / pack / commit by hand, see the printed commands)
# Environment: TRX (default ~/trx-cps2), SDKDIR (default /srv/trx64-build/app-src/.dev-out/trxapps: where build_core.sh leaves trx64-sdk-*.tar.gz), APPOUT (default ~/cps2-app), COROUT (default ~/cps2-cor),
# BIT (default /srv/trx64-build/cache/multicore/runs/local/large-cps2/cps2_mono.bit), BR (cps2-0.3.7).
# Idempotent: `install` rewrites exactly the files it owns. No ROM, no .rom, no MRA data is read or written.
set -euo pipefail
PLAN=${PLAN:-$(cd "$(dirname "$0")/.." && pwd)}
TRX=${TRX:-$HOME/trx-cps2}
BR=${BR:-cps2-0.3.7}
SDKDIR=${SDKDIR:-/srv/trx64-build/app-src/.dev-out/trxapps}
APPOUT=${APPOUT:-$HOME/cps2-app}
COROUT=${COROUT:-$HOME/cps2-cor}
BIT=${BIT:-/srv/trx64-build/cache/multicore/runs/local/large-cps2/cps2_mono.bit}
D=$TRX/cores/cps2
A=$D/app
fatal() { echo "FATAL: $*"; exit 1; }
say() { echo "s10: $*"; }

sdk_tgz() {
  local t
  t=$(ls -t "$SDKDIR"/trx64-sdk-*.tar.gz 2>/dev/null | head -1 || true)
  [ -n "$t" ] || fatal "no trx64-sdk-*.tar.gz in $SDKDIR: run 'time TRX_REPO=$TRX build_core.sh cps2' once from the tree (its app lane makes the SDK package), or set SDKDIR"
  echo "$t"
}

stage_install() {
  [ -d "$D" ] || fatal "$D does not exist: S9 first (bash $PLAN/scripts/s9.sh all)"
  python3 -I "$PLAN/tools/gen_regs.py" check | tail -2 || fatal "tools/gen_regs.py check is red: the generated app/gateware.toml / app/cps2_regs.h are not the table's"
  mkdir -p "$A/lib" "$A/tests"
  for f in desc.toml sdk.toml ue2emu.toml gateware.toml; do install -m 644 "$PLAN/app/$f" "$A/$f"; done
  for f in "$PLAN"/app/lib/*; do install -m 644 "$f" "$A/lib/$(basename "$f")"; done
  install -m 644 "$PLAN/app/cps2_regs.h" "$A/lib/cps2_regs.h"
  for f in "$PLAN"/app/tests/*; do install -m 644 "$f" "$A/tests/$(basename "$f")"; done
  say "installed $(find "$A" -type f | wc -l) files in $A"
  git -C "$TRX" status --short -- cores/cps2/app | head -20 || true
}

stage_check() {
  command -v g++ >/dev/null || fatal "no g++: sudo apt install -y build-essential"
  TRX="$TRX" bash "$PLAN/scripts/s10_check.sh" all
}

stage_nolink() {
  [ -f "$A/sdk.toml" ] || fatal "$A/sdk.toml missing: s10.sh install"
  local t; t=$(sdk_tgz)
  say "SDK package $(basename "$t")"
  mkdir -p "$APPOUT"
  ( cd "$TRX" && bash tools/sdk_core_app.sh "$t" cps2 "$APPOUT" --no-link ) || fatal "tools/sdk_core_app.sh --no-link failed (the first lines of its output say which file)"
  say "nolink OK: record, driver table, library table generated from the SDK package alone"
}

stage_link() {
  [ -f "$A/sdk.toml" ] || fatal "$A/sdk.toml missing: s10.sh install"
  command -v docker >/dev/null || fatal "no docker"
  docker ps --format '{{.Image}} {{.Status}}' | grep vivado >/dev/null 2>&1 && say "NOTE: a Vivado container is running; the app link is light, but do not start a second build"
  local t; t=$(sdk_tgz)
  mkdir -p "$APPOUT"
  docker run --rm --entrypoint /bin/bash --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$TRX":/w -v "$SDKDIR":/sdk:ro -v "$APPOUT":/out -w /w 1541u-build:latest \
    -c "RV_PREFIX=riscv32-unknown-elf- bash tools/sdk_core_app.sh /sdk/$(basename "$t") cps2 /out" || fatal "the link of the app failed (see above)"
  ls -l "$APPOUT"/cps2.app "$APPOUT"/cps2.desc.bin
  python3 -I "$TRX/tools/check_app_size.py" "$APPOUT/cps2.app" || say "WARNING: check_app_size.py is not happy (above)"
  say "link OK: $APPOUT/cps2.app"
}

stage_pack() {
  [ -s "$APPOUT/cps2.app" ] || fatal "$APPOUT/cps2.app missing: s10.sh link"
  [ -s "$BIT" ] || fatal "no flat bitstream $BIT: time TRX_REPO=$TRX build_core.sh cps2 first (or set BIT)"
  # a stale bitstream (packing trap, notes/large-core-60hz-menu-recipe.md): the .bit has to be newer than the last commit that changed the gateware
  local gw bt
  gw=$(git -C "$TRX" log -1 --format=%ct -- cores/cps2/rtl cores/cps2/trx cores/cps2/mono cores/cps2/fix cores/cps2/layer2_cps2.v cores/cps2/cps_timing.tcl cores/cps2/cps_mem_timing.tcl 2>/dev/null || echo 0)
  bt=$(stat -c %Y "$BIT")
  [ "$bt" -ge "$gw" ] || fatal "$BIT (written $(date -d @"$bt" '+%F %T')) is older than the last gateware commit ($(date -d @"$gw" '+%F %T')): stale bitstream, build again"
  local desc="$D/mono/core.toml" bsha asha
  bsha=$(git -C "$TRX" log -1 --format=%h --abbrev=8 -- cores/cps2/rtl cores/cps2/trx cores/cps2/mono cores/cps2/fix cores/cps2/layer2_cps2.v cores/cps2/cps_timing.tcl cores/cps2/cps_mem_timing.tcl)
  asha=$(git -C "$TRX" rev-parse --short=8 HEAD)
  mkdir -p "$COROUT"
  ( cd "$TRX" && tools/pack_large_cor.sh --id cps2 \
      --name "$(TRX_CORE_DESC="$desc" python3 tools/core_toml.py get cps2 name)" \
      --version "$(TRX_CORE_DESC="$desc" python3 tools/core_toml.py get cps2 version)" \
      --short "$(TRX_CORE_DESC="$desc" python3 tools/core_toml.py get cps2 short)" \
      --bit "$BIT" --app-bin "$APPOUT/cps2.app" --heap 0 --sizes cores/cps2/app/sdk.toml \
      --bit-commit "$bsha" --app-commit "$asha" --out "$COROUT" ) || fatal "tools/pack_large_cor.sh failed"
  ls -l "$COROUT"/*.cor
  ( cd "$COROUT" && sha256sum ./*.cor | tail -3 )
}

stage_commit() {
  cd "$TRX"
  [ "$(git branch --show-current)" = "$BR" ] || fatal "$TRX is not on $BR"
  git add cores/cps2/app
  git diff --cached --quiet && { say "nothing to commit"; return; }
  git commit -q -m "cps2: core app (desc.toml, sdk.toml, gateware.toml, lib: .rom loader, EEPROM file, pads, Video system)"
  git log --oneline -1
}

case "${1:-}" in
  install) stage_install ;;
  check)   stage_check ;;
  nolink)  stage_nolink ;;
  link)    stage_link ;;
  pack)    stage_pack ;;
  commit)  stage_commit ;;
  all)     stage_install; stage_check; stage_nolink
           echo "next, one at a time (one Vivado run at a time: docker ps --format '{{.Image}} {{.Status}}' | grep vivado || echo 'no Vivado running'):"
           echo "  bash $PLAN/scripts/s10.sh commit        (the app files in the tree: build_core.sh builds only committed state)"
           echo "  cd $TRX && time TRX_REPO=$TRX build_core.sh cps2     (gateware + shared app; skip if cps2_mono.bit is current)"
           echo "  bash $PLAN/scripts/s10.sh link && bash $PLAN/scripts/s10.sh pack" ;;
  *) fatal "usage: s10.sh install|check|nolink|link|pack|commit|all" ;;
esac
