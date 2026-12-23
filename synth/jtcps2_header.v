// Hand-written equivalent of the jtcps2_header.v that `jtframe mame2mra` generates from the
// [header] registers of cores/cps2/cfg/mame2mra.toml (template: modules/jtframe/hdl/inc/header.v):
//   joymode = header byte 40 bits 1:0 (0: 6 buttons, 1: Puzz Loop 2, 2: Eco Fighters, 3: 4 buttons / 4 players)
module jtcps2_header(
    input            clk,
                     header, prog_we,
    output reg [1:0] joymode=0,
    input      [5:0] prog_addr,
    input      [7:0] prog_data
);

always @(posedge clk) begin
    if( header && prog_addr[5:0]==6'd40 && prog_we ) joymode <= prog_data[1:0];
end

endmodule
