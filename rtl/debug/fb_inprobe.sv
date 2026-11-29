// Debug probe (Firebeat.sv DEBUG_ISSP, bm3): one player's keys against the CPU's reads of their port.
// A press is lost when no read saw it: every key-down between two reads but the last, and that one
// too if the key is up at the second read.
// press counts key-down edges, lost the lost ones, gap_max the most clocks between two reads,
// reads/l_reads the reads this frame and in the last. clear zeroes everything but the running gap.
// A lost press's length is the clocks its key was down: l_min and l_max the shortest and longest,
// l_short those under 2^18 clocks (3.9 ms at 66.67 MHz), so contact bounce shows apart from taps.

module fb_inprobe #(
    parameter int N = 6
) (
    input  logic          clk,
    input  logic          clear,
    input  logic          frame,      // one clock at the frame's start
    input  logic [N-1:0]  keys,       // active high, sampled on clk
    input  logic          rd,         // one clock: the CPU read the port (it saw keys as they are now)
    output logic [15:0]   press = '0,
    output logic [15:0]   lost = '0,
    output logic [25:0]   gap_max = '0,
    output logic [9:0]    l_reads = '0,
    output logic [20:0]   l_min = '1,
    output logic [20:0]   l_max = '0,
    output logic [7:0]    l_short = '0
);

logic [N-1:0] k_q = '0;
logic [N-1:0][2:0] downs = '0;   // key-down edges since the last read, saturating
logic [25:0]  gap = '0;
logic [9:0]   reads = '0;

wire [N-1:0] down = keys & ~k_q;
wire [N-1:0] up   = k_q & ~keys;

logic [N-1:0][20:0] t = '0;      // clocks the key has been down, saturating
logic [N-1:0]       sn = '0;     // a read saw it down

// a lost press's length waits in its key's slot until the scan, a key a clock, takes it (a key
// cannot end two presses within N clocks)
logic [N-1:0]       pv = '0;
logic [N-1:0][20:0] pl = '0;
logic [2:0]         sc = '0;
wire  [20:0]        sl = pl[sc];

// at a read: every key-down since the last one is lost, except the last when the key is still down
function automatic logic [5:0] lost_now(input logic [N-1:0][2:0] d, input logic [N-1:0] k, input logic [N-1:0] dn);
    lost_now = '0;
    for (int i = 0; i < N; i++) begin
        logic [3:0] n;
        n = d[i] + dn[i];
        if (n != 4'd0) begin
            lost_now = lost_now + n - k[i];
        end
    end
endfunction

function automatic logic [3:0] ones(input logic [N-1:0] v);
    ones = '0;
    for (int i = 0; i < N; i++) begin
        ones = ones + v[i];
    end
endfunction

always_ff @(posedge clk) begin
    k_q <= keys;
    for (int i = 0; i < N; i++) begin
        if (down[i]) begin
            t[i] <= 21'd1;
            sn[i] <= rd;
        end else if (keys[i]) begin
            if (t[i] != '1) begin
                t[i] <= t[i] + 1'd1;
            end
            if (rd) begin
                sn[i] <= 1'b1;
            end
        end
    end
    sc <= (sc == 3'(N - 1)) ? 3'd0 : sc + 1'd1;
    if (pv[sc]) begin
        if (sl < l_min) begin
            l_min <= sl;
        end
        if (sl > l_max) begin
            l_max <= sl;
        end
        if (sl[20:18] == 3'd0 && l_short != 8'hFF) begin
            l_short <= l_short + 1'd1;
        end
    end
    for (int i = 0; i < N; i++) begin
        if (up[i] && !sn[i]) begin
            pv[i] <= 1'b1;
            pl[i] <= t[i];
        end else if (sc == 3'(i)) begin
            pv[i] <= 1'b0;
        end
    end
    if (down != '0 && press != 16'hFFFF) begin
        press <= press + ones(down);
    end
    if (gap != '1) begin
        gap <= gap + 1'd1;
    end
    if (rd) begin
        if (lost != 16'hFFFF) begin
            lost <= lost + lost_now(downs, keys, down);
        end
        for (int i = 0; i < N; i++) begin
            downs[i] <= '0;
        end
        if (gap > gap_max) begin
            gap_max <= gap;
        end
        gap <= '0;
        if (reads != 10'h3FF) begin
            reads <= reads + 1'd1;
        end
    end else begin
        for (int i = 0; i < N; i++) begin
            if (down[i] && downs[i] != 3'd7) begin
                downs[i] <= downs[i] + 1'd1;
            end
        end
    end
    if (frame) begin
        l_reads <= reads;
        reads <= rd ? 10'd1 : 10'd0;
    end
    if (clear) begin
        press <= '0;
        lost <= '0;
        gap_max <= '0;
        l_min <= '1;
        l_max <= '0;
        l_short <= '0;
    end
end

endmodule
