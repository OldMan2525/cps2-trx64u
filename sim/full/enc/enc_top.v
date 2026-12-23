// encrypts test programs for the sim: jtcps2_decrypt (upstream) run backwards by trying all 65536 words. Built and run by scripts/s12.sh; no game key or data in it.
module enc_top(input clk, input [7:0] prog_din, input prog_we, input [23:1] addr, input [15:0] din, output [15:0] dout, output dec_en, output [15:0] rng);
    jtcps2_decrypt u_dec (.rst(1'b0), .clk(clk), .prog_din(prog_din), .prog_we(prog_we), .fc(3'b110), .dec_en(dec_en), .rom_ok(1'b1), .rom_ok_out(), .addr(addr), .din(din), .dout(dout));
    assign rng = u_dec.addr_rng;
endmodule
