#!/usr/bin/env bash
# The CPS-2 core on MultiCore v0.4.0 / SDK 0.10.0 for both FPGAs, in a build tree of its own (~/trx-cps2-040; no other core's tree is touched).
#   bash scripts/v0400.sh all      tree, app, build, pack (one Vivado run at a time: it refuses to start beside another)
#   bash scripts/v0400.sh tree     jtcores at its pin (scripts/s0.sh; ~/jtcores when it is there and untouched), v0.4.0 + cores/cps2 (scripts/s9.sh, s10.sh), checked, committed on the branch cps2-0.4.0
#   bash scripts/v0400.sh app      the core's app from the published SDK 0.10.0 (the same for both FPGAs)
#   bash scripts/v0400.sh build    the XC7A100T's bitstream (Vivado); the XC7A50T's is the tested one of the release below (its gateware is unchanged, and that is checked)
#   bash scripts/v0400.sh pack     ~/trx64-artifacts/cps2-<commit>.cor and cps2_100T-<commit>.cor
#   bash scripts/v0400.sh test     optional: the app's checks and benches (s10_check.sh) against SDK 0.10.0's sources (a minute, no Vivado)
# Every step stops with "STOP:" and the reason. Safe to run again. scripts/both.sh has the steps every core shares.
# Env overrides: T (tree), UP / UP_URL / EEPROM_URL (git URLs or local paths of MultiCore, jtcores, jteeprom), JT (jtcores checkout), ART (output folder).
set -euo pipefail
ID=cps2; REPO=cps2-trx64u
W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-$ID-040}; TAG=v0.4.0; BR=$ID-0.4.0
export UP=${UP:-git@github.com:Jondalar/TRX64U-MultiCore.git}
JT_PIN=b25314ad8e978e13e678ecca1e1ed0467249e105; JT_MODS="fx68k:1217ab8 jtdsp16:71fa564 jteeprom:72a28e3"
REL50=v0.3.10; COM50=ba603def; COR50=d262a9dbca9891ce089102465eb5f8e1ac3597a63cac05cc6636fa0efb7ce188; GW50=54c0eb3fa94d0469
source "$W/scripts/both.sh"
clean() { [ -z "$(git -C "$1" status --porcelain)" ] || stop "$1 has uncommitted changes (git -C $1 status --short)"; }
run() { # run <log name> <what> <command...>: quiet, the end of the log on trouble
  local l=$OUT/$1.log w=$2; shift 2
  "$@" > "$l" 2>&1 || { tail -12 "$l"; stop "$w (log $l)"; }
}

pristine() { # the checkout $1 is at the pin and nobody changed a file in it
  local m d=$1            # jtcores has files of its own under modules/jteeprom; s0.sh puts the jteeprom repository there, as for every release of this core
  [ "$(git -C "$d" rev-parse HEAD 2>/dev/null)" = "$JT_PIN" ] && [ -z "$(git -C "$d" status --porcelain -uno --ignore-submodules -- . ':(exclude)modules/jteeprom')" ] || return 1
  for m in $JT_MODS; do
    [ -e "$d/modules/${m%:*}/.git" ] || continue          # not fetched yet: s0.sh does it
    [ "$(git -C "$d/modules/${m%:*}" rev-parse --short=7 HEAD)" = "${m#*:}" ] && [ -z "$(git -C "$d/modules/${m%:*}" status --porcelain -uno)" ] || return 1
  done
}
upstream() { # sets JT: ~/jtcores when it can be used, else an own checkout beside it
  if [ -z "${JT:-}" ]; then
    JT=$HOME/jtcores
    if [ -e "$JT" ] && ! pristine "$JT"; then JT=$HOME/jtcores-${JT_PIN:0:7}; echo "tree: ~/jtcores is at another commit or has changes: using $JT"; fi
  fi
  export JT
  run upstream "jtcores: scripts/s0.sh" bash "$W/scripts/s0.sh"
  pristine "$JT" || stop "$JT is not jotego/jtcores ${JT_PIN:0:7} with its pinned modules ($JT_MODS), unchanged"
}

tree() {
  clean "$W"
  command -v g++ >/dev/null || stop "no g++: sudo apt install -y build-essential"
  command -v verilator >/dev/null || [ -x "$HOME/tools/oss-cad-suite/bin/verilator" ] || stop "no verilator (the lint of the installed core): the OSS CAD Suite in ~/tools, or sudo apt install -y verilator"
  upstream
  export TRX=$T TAG BR
  run branch   "the MultiCore tree (s9.sh branch)" bash "$W/scripts/s9.sh" branch
  run vendor   "s9.sh vendor"   bash "$W/scripts/s9.sh" vendor
  run install  "s9.sh install"  bash "$W/scripts/s9.sh" install
  run app      "s10.sh install" bash "$W/scripts/s10.sh" install
  run check    "s9.sh check"    bash "$W/scripts/s9.sh" check
  grep -E 'boot ROM =|lint:|check: OK' "$OUT/check.log" | cut -c1-150
  run commit   "s9.sh commit"   bash "$W/scripts/s9.sh" commit
  run appc     "s10.sh commit"  bash "$W/scripts/s10.sh" commit
  cd "$T"
  run gates    "the tree's own checks" bash -c "python3 tools/core_toml.py --check && python3 tools/check_core_id.py && bash ci/layers_check.sh && python3 tools/check_large_copies.py"
  [ -z "$(git status --short --ignored "cores/$ID" | grep '^!!' || true)" ] || stop ".gitignore of $T hides a file of cores/$ID"
  clean "$T"; clean "$W"
  echo "tree: OK $(git log --oneline -1)"
}
tests() { # the tree's own coreapp/src is not SDK 0.10.0's: a scratch clone gets the base sources of the pinned SDK, the ones the app is linked from
  on_tree; get_sdk
  local X; X=$(mktemp -d); trap "rm -rf '$X'" EXIT
  git clone -q "$T" "$X/t" || stop "scratch clone"
  tar -xzf "$SDKFILE" -C "$X" || stop "unpacking $SDK"
  cp -r "$X/${SDK%.tar.gz}"/menusim/. "$X/t/" || stop "the SDK has no menusim"
  TRX=$X/t bash "$W/scripts/s10_check.sh" all || stop "a check is red"
  echo "test: OK"
}
if [ "${1:-}" = test ]; then tests; else main "$@"; fi
