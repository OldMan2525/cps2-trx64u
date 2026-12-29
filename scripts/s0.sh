#!/usr/bin/env bash
# Fetches the upstream sources: jotego/jtcores at the pinned commit into ~/jtcores (shallow, sparse; + the submodules fx68k jtdsp16, + jteeprom), over SSH. A checkout made for the
# CPS-1 core is extended by the two directories the CPS-2 needs. Runs on the VM (host `multicore`, user `rix`); this repo is cloned there as ~/cps2-plan.
#   bash ~/cps2-plan/scripts/s0.sh
# Environment: JT (checkout, default ~/jtcores), UP_URL, EEPROM_URL.
# Idempotent: skips what is there. Never fetches a ROM.
set -euo pipefail

JT=${JT:-$HOME/jtcores}
UP_URL=${UP_URL:-git@github.com:jotego/jtcores.git}
UP_SHA=b25314ad8e978e13e678ecca1e1ed0467249e105      # 2026-12-18
EEPROM_URL=${EEPROM_URL:-git@github.com:jotego/jteeprom.git}
EEPROM_SHA=72a28e36e3b4ea737e861eef662287f769fd1dc9
MODS="fx68k jtdsp16"                             # submodules the CPS2 machine needs (jteeprom is NOT a submodule)

die() { echo "FATAL: $*"; exit 1; }

# the submodule URLs in .gitmodules are https://github.com/... (and a few git@): the VM uses SSH for everything
gitssh() {   # SSH for the submodules too, unless the upstream URL is https (UP_URL=https://... for a machine without a GitHub key)
  case "$UP_URL" in https://*) git "$@";; *) git -c url."git@github.com:".insteadOf="https://github.com/" -c url."git@github.com:".insteadOf="https://www.github.com/" "$@";; esac; }

stage_fetch() {
  if [ ! -d "$JT/.git" ]; then
    echo "fetch: cloning $UP_URL at ${UP_SHA:0:7} (sparse: cores/cps1 cores/cps15 cores/cps2 modules/jtframe)"
    mkdir -p "$JT"
    git -C "$JT" init -q
    git -C "$JT" remote add origin "$UP_URL"
    git -C "$JT" sparse-checkout init --cone
    git -C "$JT" sparse-checkout set cores/cps1 cores/cps15 cores/cps2 modules/jtframe
    gitssh -C "$JT" fetch -q --depth 1 --filter=blob:none origin "$UP_SHA" || die "git fetch of ${UP_SHA:0:7} failed (ssh key to github?)"
    git -C "$JT" checkout -q FETCH_HEAD
  fi
  if [ ! -d "$JT/cores/cps2/hdl" ] || [ ! -d "$JT/cores/cps15/hdl" ]; then       # the checkout of the CPS-1 core's work is sparse: add the two directories
    echo "fetch: adding cores/cps15 cores/cps2 to the sparse checkout"
    gitssh -C "$JT" sparse-checkout add cores/cps15 cores/cps2 || die "sparse-checkout add failed"
  fi
  [ "$(git -C "$JT" rev-parse HEAD)" = "$UP_SHA" ] || die "$JT is at $(git -C "$JT" rev-parse --short HEAD), not ${UP_SHA:0:7}"
  for m in $MODS; do
    if [ -f "$JT/modules/$m/hdl/$( [ $m = fx68k ] && echo fx68k.sv || echo $m.v)" ]; then echo "fetch: modules/$m present"; continue; fi
    echo "fetch: submodule $m"
    gitssh -C "$JT" submodule update --init --depth 1 "modules/$m" || die "submodule $m failed"
  done
  if [ -f "$JT/modules/jteeprom/hdl/jt9346.v" ]; then echo "fetch: modules/jteeprom present"
  else
    echo "fetch: jteeprom"
    gitssh clone -q --depth 1 "$EEPROM_URL" "$JT/modules/jteeprom" || die "jteeprom clone failed"
    if [ "$(git -C "$JT/modules/jteeprom" rev-parse HEAD)" != "$EEPROM_SHA" ]; then       # upstream moved on: take the pinned commit
      gitssh -C "$JT/modules/jteeprom" fetch -q --depth 1 origin "$EEPROM_SHA" && git -C "$JT/modules/jteeprom" checkout -q FETCH_HEAD || die "jteeprom ${EEPROM_SHA:0:7} fetch failed"
    fi
    got=$(git -C "$JT/modules/jteeprom" rev-parse HEAD)
    [ "$got" = "$EEPROM_SHA" ] || echo "WARN: jteeprom is at ${got:0:7}, S0 was written against ${EEPROM_SHA:0:7} (upstream moved; check synth/files.f still matches)"
  fi
  for f in cores/cps2/hdl/jtcps2_game.v cores/cps1/hdl/jtcps1_video.v cores/cps15/hdl/jtcps15_sound.v modules/fx68k/hdl/microrom.mem modules/jtdsp16/hdl/jtdsp16.v modules/jtframe/hdl/cpu/t80/T80.vhd; do
    [ -f "$JT/$f" ] || die "missing $f"
  done
  echo "fetch: OK ($(git -C "$JT" rev-parse --short HEAD))"
}

stage_fetch
