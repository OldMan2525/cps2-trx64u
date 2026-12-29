# Building the core

Needs: Linux, git, python3, g++, iverilog, Verilator 5, Docker with a Vivado 2024.1 Artix-7 image (`vivado-env:2024.1` of
TRX64U-MultiCore), a `riscv32-unknown-elf-` toolchain image for the app, and about 35 minutes. One Vivado run at a time.

## One command

    git clone https://github.com/OldMan2525/cps2-trx64u ~/cps2-build
    export UP=https://github.com/Jondalar/TRX64U-MultiCore UP_URL=https://github.com/jotego/jtcores.git EEPROM_URL=https://github.com/jotego/jteeprom.git
    bash ~/cps2-build/scripts/v0310.sh tree

fetches jtcores at its pin (`~/jtcores`), makes `~/trx-cps2-0310` = MultiCore `v0.3.10` on the branch `cps2-0.3.10`, vendors the machine with `patches/cps2-trx.patch` into
`cores/cps2/rtl`, installs the glue, layer 2, the flat host copy (from the tag `v0.3.7`, the last one with the SNES core) and the app, checks, lints and commits.

`v0310.sh build` runs the author's helper `build_core.sh`, then `v0310.sh pack` links the app from SDK 0.9.0 (downloaded, sha256 checked) with a `riscv32-unknown-elf-gcc` in the PATH or in
the Docker image `1541u-build:latest`, and writes `~/trx64-artifacts/cps2-<commit>.cor`. Without the helper, the tree's own command makes the bitstream (`cores/cps2/mono/build.sh`):

    cd ~/trx-cps2-0310
    docker run --rm -v "$PWD":/src -w /src vivado-env:2024.1 cores/cps2/mono/build.sh

The build fails when timing is not met.

## Benches
| Command | Checks |
|---|---|
| `scripts/s4.sh all` | the glue modules (iverilog) and their lint |
| `scripts/s12.sh synth 14 300` | the full machine on the DDR2 model against ideal memory, with a generated program, no game data (Verilator, about 2 minutes) |
| `scripts/s12.sh all <game>.rom 600` | the same with your own `.rom` |
| `scripts/s9.sh check` | the installed core: ports, host copy, Verilator lint of layer 2 with the machine |
| `scripts/v0310.sh test` | the app against SDK 0.9.0: description, loader, EEPROM file, debug dump |
