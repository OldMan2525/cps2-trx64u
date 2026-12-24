// The CPS-2's sound into the host's audio: the QSound DSP's stereo output (signed 16 bit, a new pair every 24 kHz) times an unsigned 4.4 gain (0x10 = 1.0, register AUD_GAIN), saturated, averaged over
// 1000 clk48 (one 48 kHz sample), scaled by 256 (full level = the host's full 24 bit range; v0.3.6 had 128, too quiet), handed to mclk by a toggle. `mute` (held / reset) makes the next samples exactly 0.
// Derived from cps_audio.v of OldMan2525/cps1-trx64u (YM2151 + OKI mixer there), which is after cores/neogeo/trx/neo_audio.v of TRX64U-MultiCore v0.3.6 (Alex/Jondalar).
`timescale 1ns / 1ps
module cps_audio (
    input  wire               clk,           // the machine clock (48 MHz)
    input  wire signed [15:0] qs_l,
    input  wire signed [15:0] qs_r,
    input  wire        [7:0]  gain,          // 4.4 unsigned, clk48 domain (quasi static: cps_cfgsync)
    input  wire               mute,
    input  wire               mclk,
    output reg  signed [23:0] audio_l = 24'sd0,
    output reg  signed [23:0] audio_r = 24'sd0
);
    // ------------------------------------------------------------------ mixer, three register stages
    reg signed [24:0] pf_l = 25'sd0, pf_r = 25'sd0;          // 16 x 9 bit
    reg signed [15:0] m_l = 16'sd0, m_r = 16'sd0;            // the saturated mix, one 16 bit sample per clock
    wire signed [8:0] fg = {1'b0, gain};
    wire signed [25:0] pf_lx = {{1{pf_l[24]}}, pf_l}, pf_rx = {{1{pf_r[24]}}, pf_r};          // sign-extended to the sum's width
    wire signed [25:0] sum_l = pf_lx >>> 4;
    wire signed [25:0] sum_r = pf_rx >>> 4;
    function signed [15:0] sat16(input signed [25:0] v);
        begin
            if (v > 26'sd32767) sat16 = 16'sh7FFF;
            else if (v < -26'sd32768) sat16 = 16'sh8000;
            else sat16 = v[15:0];
        end
    endfunction
    always @(posedge clk) begin
        pf_l <= qs_l * fg;
        pf_r <= qs_r * fg;
        m_l  <= sat16(sum_l);
        m_r  <= sat16(sum_r);
    end
    // ------------------------------------------------------------------ 48 kHz: average 1000 clocks, scale, hand to mclk
    reg [9:0]  cnt = 10'd0;
    reg signed [25:0] acc_l = 26'sd0, acc_r = 26'sd0;
    wire signed [25:0] acc_nl = acc_l + {{10{m_l[15]}}, m_l};
    wire signed [25:0] acc_nr = acc_r + {{10{m_r[15]}}, m_r};
    localparam signed [15:0] K = 16'sd16777;                 // 256 * 65536 / 1000, rounded down: 1000 x -32768 stays inside 24 bit
    reg signed [41:0] prod_l = 42'sd0, prod_r = 42'sd0;
    reg               fin = 1'b0;
    reg signed [23:0] sl = 24'sd0, sr = 24'sd0;
    reg               tgl = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] t_s = 3'b000;
    always @(posedge clk) begin
        fin <= 1'b0;
        if (cnt == 10'd999) begin
            cnt <= 10'd0;
            prod_l <= acc_nl * K;
            prod_r <= acc_nr * K;
            acc_l <= 26'sd0; acc_r <= 26'sd0;
            fin <= 1'b1;
        end else begin
            cnt <= cnt + 10'd1;
            acc_l <= acc_nl; acc_r <= acc_nr;
        end
        if (fin) begin
            if (mute) begin sl <= 24'sd0; sr <= 24'sd0; end
            else begin sl <= prod_l[39:16]; sr <= prod_r[39:16]; end
            tgl <= ~tgl;
        end
    end
    always @(posedge mclk) begin
        t_s <= {t_s[1:0], tgl};
        if (t_s[2] != t_s[1]) begin
            audio_l <= sl;
            audio_r <= sr;
        end
    end
endmodule
