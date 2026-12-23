// SPDX-License-Identifier: GPL-3.0-or-later
// The QSound DSP's sample bytes out of the DDR2 (jtcps15_sound's qsnd_* bus, clk96; the request side of cps_mem, clk48; both clocks come from one PLL and are timed against each other).
// The DSP16 firmware mixes 16 voices per 24 kHz sample. For each it sets the ROM bank (a dummy external read), some instructions later the 16 bit address (pdx0), and reads the byte about ten
// instructions after that: ~30 clk96 of notice. Two more addresses are on the bus on the way: {new bank, old offset} for some instructions, and {bank + 1, offset} under the next dummy read (the table
// pointer has stepped on). So a miss is asked for only when the address has stood for WAIT clocks or the DSP is really waiting (cs = its ext_rq), and the working set is two lines a voice plus the
// lines fetched ahead: 4 KB, 2 ways x 128 sets x 16 bytes (one RAMB36, tags in distributed RAM), the set a hash of the line address.
// A voice walks through its sample: from the middle of a line on the next line is fetched ahead, so a running voice does not miss. A fetch does not stop the look-ups.
// ok comes seven clocks after the address when the line is there; ok falls in the clock the address changes.
`timescale 1ns / 1ps
module cps_qsnd #(
    parameter WAIT = 20,
    parameter PREF = 1                      // 1: fetch the next line ahead
) (
    input  wire         clk96,
    input  wire         clk48,
    input  wire         inval,              // clk48, held >= 256 clk96
    input  wire         cs,                 // the DSP stands still until ok
    input  wire [22:0]  addr,
    output reg  [7:0]   dout = 8'd0,
    output wire         ok,
    // towards the arbiter of cps_mem (clk48)
    output wire         rq_v,
    output wire [18:0]  rq_line,
    input  wire         rq_ack,
    input  wire         op_v,
    input  wire [127:0] op_data
);
    // set = low 7 bits of the line ^ the 12 others folded; the tag (those 12) and the set together still name the line
    function [6:0] ix; input [18:0] l; ix = l[6:0] ^ l[13:7] ^ {2'b00, l[18:14]}; endfunction
    (* ram_style = "distributed" *) reg [12:0] tm0 [0:127];
    (* ram_style = "distributed" *) reg [12:0] tm1 [0:127];
    (* ram_style = "distributed" *) reg        lru [0:127];
    (* ram_style = "block" *)       reg [31:0] dm [0:1023];             // {way, set, word}
    integer i;
    // synthesis translate_off
    initial for (i = 0; i < 128; i = i + 1) begin tm0[i] = 13'd0; tm1[i] = 13'd0; lru[i] = 1'b0; end
    // synthesis translate_on

    // ------------------------------------------------------------ look-up: one address at a time, clk96
    localparam [3:0] L0 = 4'd0, L1 = 4'd1, L2 = 4'd2, L3 = 4'd3, R1 = 4'd4, R2 = 4'd5, P0 = 4'd6, P1 = 4'd7, P2 = 4'd8, P3 = 4'd9, IDLE = 4'd10;
    reg [3:0]   s = L0;
    reg [22:0]  a = 23'd0;                  // the address looked up
    reg         hv = 1'b0;
    reg [18:0]  ln = 19'd0;                 // the line in the tag pipeline: a's or the next one
    reg [6:0]   li = 7'd0;
    reg [12:0]  t0 = 13'd0, t1 = 13'd0;
    reg         h0 = 1'b0, h1 = 1'b0, vic = 1'b0;
    reg [9:0]   ra = 10'd0;
    reg [31:0]  q = 32'd0;
    reg [4:0]   st = 5'd0;                  // clocks the address has stood
    reg         inv_q = 1'b1;
    // the fetch in flight
    reg         busy = 1'b0, w_tgl = 1'b0, g_q = 1'b0, w_way = 1'b0;
    reg [18:0]  w_line = 19'd0;
    reg [6:0]   w_set = 7'd0;
    reg [3:0]   f = 4'd0;                   // the fill: 1 old tag off, 5-8 data, 9 new tag on
    reg         g_tgl = 1'b0;               // clk48
    reg [127:0] g_data = 128'd0;            // clk48
    reg [6:0]   swp = 7'd0;

    wire same = a == addr;
    assign ok = hv && same;
    wire want = cs || st >= WAIT;
    wire fetch = (s == L3 && !(h0 || h1) && !busy && want && same) || (s == P3 && !(h0 || h1) && !busy && same);
    always @(posedge clk96) begin
        inv_q <= inval;
        t0 <= tm0[li]; t1 <= tm1[li];
        q <= dm[ra];
        if (!same) begin
            a <= addr; hv <= 1'b0; st <= 5'd0; s <= L0;
            ln <= addr[22:4];
        end else begin
            if (st != 5'd31) st <= st + 5'd1;
            case (s)
                L0, P0: begin li <= ix(ln); s <= s + 4'd1; end
                L1, P1: s <= s + 4'd1;                                  // t0 / t1 are being read
                L2, P2: begin
                    h0 <= t0[12] && t0[11:0] == ln[18:7]; h1 <= t1[12] && t1[11:0] == ln[18:7];
                    vic <= !t0[12] ? 1'b0 : !t1[12] ? 1'b1 : ~lru[li];
                    s <= s + 4'd1;
                end
                L3: if (h0 || h1) begin ra <= {h1, li, a[3:2]}; lru[li] <= h1; s <= R1; end
                    else if (busy || fetch) s <= L0;                    // look again until the line is there
                R1: s <= R2;
                R2: begin
                    dout <= q[{a[1:0], 3'b000} +: 8];
                    hv <= 1'b1; ln <= a[22:4] + 19'd1;
                    s <= (PREF != 0 && a[3]) ? P0 : IDLE;
                end
                P3: s <= (!(h0 || h1) && busy) ? P0 : IDLE;
                default: ;
            endcase
        end
        if (inv_q) begin s <= L0; hv <= 1'b0; ln <= addr[22:4]; end
    end

    // ------------------------------------------------------------ fetch and fill
    wire fill = f >= 4'd5 && f <= 4'd8;
    wire [1:0] fw = f[1:0] - 2'd1;                                      // 5..8 -> 0..3
    wire tag_w = inv_q || f == 4'd1 || f == 4'd9;
    wire [6:0] tag_a = inv_q ? swp : w_set;
    wire [12:0] tag_d = {!inv_q && f == 4'd9, w_line[18:7]};
    always @(posedge clk96) begin
        swp <= swp + 7'd1;
        if (tag_w && (inv_q || !w_way)) tm0[tag_a] <= tag_d;
        if (tag_w && (inv_q ||  w_way)) tm1[tag_a] <= tag_d;
        if (fill) dm[{w_way, w_set, fw}] <= g_data[{fw, 5'd0} +: 32];
        if (inv_q) begin
            busy <= 1'b0; f <= 4'd0; w_tgl <= g_tgl; g_q <= g_tgl;
        end else if (fetch) begin
            w_line <= ln; w_set <= li; w_way <= vic; w_tgl <= ~w_tgl; busy <= 1'b1;
        end else if (busy) begin
            if (f != 4'd0) begin
                f <= f + 4'd1;
                if (f == 4'd9) begin f <= 4'd0; busy <= 1'b0; end
            end else if (g_q != g_tgl) begin g_q <= g_tgl; f <= 4'd1; end
        end
    end

    // ------------------------------------------------------------ clk48: the request and its answer (g_data stands until the next one)
    reg r_q = 1'b0, r_wait = 1'b0;
    assign rq_v = !inval && !r_wait && (w_tgl != r_q);
    assign rq_line = w_line;
    always @(posedge clk48) begin
        if (inval) begin r_q <= w_tgl; r_wait <= 1'b0; end
        else begin
            if (rq_v && rq_ack) begin r_wait <= 1'b1; r_q <= w_tgl; end
            if (op_v && r_wait) begin g_data <= op_data; g_tgl <= ~g_tgl; r_wait <= 1'b0; end
        end
    end
endmodule
