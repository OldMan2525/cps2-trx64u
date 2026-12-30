# Building the core

Needs: Linux, git, python3, g++, iverilog, Verilator 5, Docker with a Vivado 2024.1 Artix-7 image (`vivado-env:2024.1` of
TRX64U-MultiCore), a `riscv32-unknown-elf-` toolchain image for the app, and about 35 minutes. One Vivado run at a time.

## One command

    git clone https://github.com/OldMan2525/cps2-trx64u ~/cps2-build
    export UP=https://github.com/Jondalar/TRX64U-MultiCore UP_URL=https://github.com/jotego/jtcores.git EEPROM_URL=https://github.com/jotego/jteeprom.git
    bash ~/cps2-build/scripts/v0400.sh tree

fetches jtcores at its pin (`~/jtcores`), makes `~/trx-cps2-040` = MultiCore `v0.4.0` on the branch `cps2-0.4.0`, vendors the machine with `patches/cps2-trx.patch` into
`cores/cps2/rtl`, installs the glue, layer 2, the flat host copy (from the tag `v0.3.7`, the last one with the SNES core) and the app, checks, lints and commits.

`v0400.sh app` links the app from SDK 0.10.0 (downloaded, sha256 checked) with a `riscv32-unknown-elf-gcc` in the PATH or in
the Docker image `1541u-build:latest`, `v0400.sh build` makes the XC7A100T bitstream with the tree's own Vivado lane in the image `vivado-env:2024.1` (the XC7A50T's comes out of the released v0.3.10 file: its gateware is unchanged), and `v0400.sh pack` writes `~/trx64-artifacts/cps2-<commit>.cor` and `cps2_100T-<commit>.cor`. By hand the tree's own command makes the XC7A50T bitstream (`cores/cps2/mono/build.sh`):

    cd ~/trx-cps2-040
    docker run --rm -v "$PWD":/src -w /src vivado-env:2024.1 cores/cps2/mono/build.sh

The build fails when timing is not met.

## Benches
| Command | Checks |
|---|---|
| `scripts/s4.sh all` | the glue modules (iverilog) and their lint |
| `scripts/s12.sh synth 14 300` | the full machine on the DDR2 model against ideal memory, with a generated program, no game data (Verilator, about 2 minutes) |
| `scripts/s12.sh all <game>.rom 600` | the same with your own `.rom` |
| `scripts/s9.sh check` | the installed core: ports, host copy, Verilator lint of layer 2 with the machine |
| `scripts/v0400.sh test` | the app against SDK 0.10.0: description, loader, EEPROM file, debug dump |
