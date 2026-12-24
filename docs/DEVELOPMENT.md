# Building the core

Needs: Linux, git, python3, g++, iverilog, Verilator 5, Docker with a Vivado 2024.1 Artix-7 image (`vivado-env:2024.1` of
TRX64U-MultiCore), a `riscv32-unknown-elf-` toolchain image for the app, and about 35 minutes. One Vivado run at a time.

The scripts expect these checkouts:

    git clone https://github.com/OldMan2525/cps2-trx64u ~/cps2-plan
    git clone -b v0.3.7 https://github.com/Jondalar/TRX64U-MultiCore ~/trx-cps2
    UP_URL=https://github.com/jotego/jtcores.git EEPROM_URL=https://github.com/jotego/jteeprom.git bash ~/cps2-plan/scripts/s0.sh

## 1. The core into the MultiCore tree

    UP=https://github.com/Jondalar/TRX64U-MultiCore.git bash ~/cps2-plan/scripts/s9.sh all

makes branch `cps2-0.3.7` from `v0.3.7`, vendors the machine with `patches/cps2-trx.patch` into `cores/cps2/rtl`, installs the glue,
layer 2 and flat host copy, checks and lints, and commits.

## 2. The app's files

    bash ~/cps2-plan/scripts/s10.sh install
    bash ~/cps2-plan/scripts/s10.sh check
    bash ~/cps2-plan/scripts/s10.sh commit

## 3. Gateware
The releases are built with the author's helper `TRX_REPO=~/trx-cps2 build_core.sh cps2`, which runs the tree's flat build and app lane on a
committed checkout. Without it, the tree's own command is (see `cores/cps2/mono/build.sh`):

    cd ~/trx-cps2
    docker run --rm -v "$PWD":/src -w /src vivado-env:2024.1 cores/cps2/mono/build.sh

The build fails when timing is not met.

## 4. The core's own app and the .cor
The app is linked from the host's SDK package (`SDKDIR`, default: where `build_core.sh` leaves it):

    bash ~/cps2-plan/scripts/s10.sh nolink
    bash ~/cps2-plan/scripts/s10.sh link
    bash ~/cps2-plan/scripts/s10.sh pack

`link` uses the Docker image `1541u-build:latest` (a `riscv32-unknown-elf-gcc` image). `pack` writes `~/cps2-cor/cps2.cor`;
set `BIT=` to the flat bitstream if you built without `build_core.sh`. The `.cor` that `build_core.sh` itself writes carries
the shared app, not this core's: do not use it.

## Benches
| Command | Checks |
|---|---|
| `scripts/s4.sh all` | the glue modules (iverilog) and their lint |
| `scripts/s12.sh synth 14 300` | the full machine on the DDR2 model against ideal memory, with a generated program, no game data (Verilator, about 2 minutes) |
| `scripts/s12.sh all <game>.rom 600` | the same with your own `.rom` |
| `scripts/s9.sh check` | the installed core: ports, host copy, Verilator lint of layer 2 with the machine |
| `scripts/s10.sh check` | the app: description, loader, EEPROM file, debug dump |
