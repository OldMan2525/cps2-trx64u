// cps_audio bench. Level in, level out: DC levels through the gain (4.4 fixed point, reset 1.0), saturation both ways, a 1 kHz sine at the QSound rate, the 48 kHz sample rate, mute.
// Negative controls: wrong gain / wrong scale expectations are caught.
`timescale 1ns / 1ps
module tb_audio;
    reg clk = 0, mclk = 0;
    always #10.4167 clk = ~clk;
    always #5.3 mclk = ~mclk;
    reg signed [15:0] ql = 0, qr = 0; reg [7:0] gain = 8'h10; reg mute = 0;
    wire signed [23:0] al, ar;
    cps_audio dut (.clk(clk), .qs_l(ql), .qs_r(qr), .gain(gain), .mute(mute), .mclk(mclk), .audio_l(al), .audio_r(ar));
    integer errs = 0;
    task check(input cond, input [8*60:1] msg);
        begin if (!cond) begin errs = errs + 1; $display("FAIL: %0s", msg); end else $display("PASS: %0s", msg); end
    endtask
    task negctl(input bad, input [8*60:1] msg);
        begin if (bad) begin errs = errs + 1; $display("FAIL: negative control not caught: %0s", msg); end else $display("PASS: negative control: %0s", msg); end
    endtask
    function near(input integer got, input integer expv, input integer tol); near = (got >= expv - tol) && (got <= expv + tol); endfunction
    task settle; begin repeat (4000) @(posedge clk); repeat (20) @(posedge mclk); end endtask
    integer nsamp = 0, pk = 0, i, n0, n1; real w;
    always @(posedge clk) if (dut.fin) nsamp <= nsamp + 1;
    initial begin
        settle; check(al == 0 && ar == 0, "silence in, silence out");
        ql = 1000; qr = -2000; settle;
        $display("L %0d R %0d", al, ar);
        check(near(al, 128000, 100) && near(ar, -256000, 200), "L = 1000 x 128, R = -2000 x 128");
        negctl(near(al, 256000, 100), "the gain 2.0 result");
        gain = 8'h08; settle; check(near(al, 64000, 100) && near(ar, -128000, 100), "gain 0.5");
        gain = 8'h28; settle; check(near(al, 320000, 300) && near(ar, -640000, 600), "gain 2.5");
        negctl(near(al, 128000, 300), "gain ignored");
        ql = 30000; qr = -30000; settle;
        check(near(al, 32767 * 128, 500), "above +32767 saturates at +32767 x 128");
        check(near(ar, -32768 * 128, 500), "below -32768 saturates at -32768 x 128");
        gain = 8'h00; settle; check(al == 0 && ar == 0, "gain 0 is silence");
        gain = 8'h10; ql = 0; qr = 0; settle;
        n0 = nsamp; w = 6.283185307 * 1000.0;
        for (i = 0; i < 500000; i = i + 1) begin
            if (i % 2000 == 0) ql = $rtoi(10000.0 * $sin($itor(i) * 20.8333333e-9 * w));       // 24 kHz, the QSound rate
            @(posedge clk); if ($itor(al) > $itor(pk)) pk = al;
        end
        n1 = nsamp;
        $display("tone: peak %0d (expect %0d), %0d samples", pk, 10000 * 128, n1 - n0);
        check(near(pk, 10000 * 128, 40000), "1 kHz sine, amplitude 10000: peak within 3 %");
        check(n1 - n0 >= 499 && n1 - n0 <= 501, "one sample per 1000 clk48 (48 kHz)");
        negctl(near(pk, 5000 * 128, 40000), "half the level");
        ql = 5000; qr = 5000; settle; check(near(al, 5000 * 128, 100), "level before the mute");
        mute = 1; settle; check(al == 0 && ar == 0, "mute: exactly 0");
        mute = 0; settle; check(near(al, 5000 * 128, 100), "unmuted");
        if (errs == 0) $display("TB_AUDIO PASS"); else $display("TB_AUDIO FAIL (%0d)", errs);
        $finish(errs != 0);
    end
    initial begin #400_000_000; $display("TB_AUDIO FAIL timeout"); $finish(1); end
endmodule
