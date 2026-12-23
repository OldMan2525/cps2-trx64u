// Hand-written equivalent of the mem_ports.inc that `jtframe mem cps2` generates (template:
// modules/jtframe/hdl/inc/ports.v) for the TRX64U configuration:
//   CPS2, JTFRAME_MEMGEN, JTFRAME_HEADER=64, JTFRAME_IOCTL_RD=128, no ROMCACHE, CPS_OBJ_LATCH=0, no BRAM buses (no MISTER score code).
// Source of the bus list: cores/cps1/cfg/sdram.yaml + cores/cps2/cfg/mem.yaml + cores/cps15/cfg/audio.yaml.
// Address ranges follow addr_range() in jtframe/src/jtframe/mem/template.go: [aw-1 : log2(bytes per word)].
    // Clock enables made by the wrapper (mem.yaml `clocks:`)
    input           cen8,               // 8 MHz, from clk48: the QSound Z80
    // Audio (cfg/audio.yaml): the DSP16's output, new every 24 kHz
    output signed [15:0] qsnd_l, qsnd_r,
    // ROM download side: prom_we / prog_addr / prog_data load the DSP16's 8 KB program (rtl/cps_fw.v), header + ioctl_* the .rom header,
    // ioctl_ram + ioctl_* the 128 bytes of the EEPROM (rtl/cps_nv.v)
    input  [21:0]   prog_addr,
    input  [ 7:0]   prog_data,
    input           prog_we,
    input  [ 1:0]   prog_ba,
    input  [25:0]   ioctl_addr,         // byte index into the .rom (header: 0..63, CPS-B 8..39, keys 44..63) or the EEPROM
    input           prom_we,
    input           header,             // high while ioctl_addr < JTFRAME_HEADER
    input           ioctl_wr,
    output [ 7:0]   ioctl_din,          // EEPROM dump
    input  [ 7:0]   ioctl_dout,
    input           ioctl_ram,          // NVRAM (EEPROM) load/save phase
    input           ioctl_cart,
    // Buses to SDRAM (here: to the DDR2 bridge)
    input  [15:0]   ram_data,   output          ram_cs,  output [20: 1] ram_addr,
    output          ram_we,     output [15:0]   ram_din, output [ 1: 0] ram_dsn,    input ram_ok,
    input  [15:0]   vram_data,  output          vram_cs, output [17: 1] vram_addr,  input vram_ok,
    input  [15:0]   oram_data,  output          oram_cs, output [13: 1] oram_addr,  input oram_ok,
    input  [15:0]   main_data,  output          main_cs, output [21: 1] main_addr,  input main_ok,
    input  [ 7:0]   snd_data,   output          snd_cs,  output [18: 0] snd_addr,   input snd_ok,
    input  [ 7:0]   qsnd_data,  output          qsnd_cs, output [22: 0] qsnd_addr,  input qsnd_ok,
    // graphics in dump order, 8 MB pieces: obj0 = pieces 0 and 2, obj1 = pieces 1 and 3, scr = piece 1
    input  [31:0]   obj0_data,  output          obj0_cs, output [23: 2] obj0_addr,  input obj0_ok,
    input  [31:0]   obj1_data,  output          obj1_cs, output [23: 2] obj1_addr,  input obj1_ok,
    input  [31:0]   scr_data,   output          scr_cs,  output [22: 2] scr_addr,   input scr_ok
