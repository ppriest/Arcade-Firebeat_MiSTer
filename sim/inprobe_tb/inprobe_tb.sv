// fb_inprobe: lost presses, gaps and read counts on hand-made sequences
`timescale 1ns/1ns
module inprobe_tb;
logic clk = 0, clear = 0, frame = 0, rd = 0;
logic [5:0] keys = 0;
wire [15:0] press, lost;
wire [25:0] gap_max;
wire [9:0] l_reads;
wire [20:0] l_min, l_max;
wire [7:0] l_short;
fb_inprobe dut (.clk, .clear, .frame, .keys, .rd, .press, .lost, .gap_max, .l_reads, .l_min, .l_max, .l_short);
always #5 clk = ~clk;
int fails = 0;
task tick(input int n = 1); repeat (n) @(posedge clk); #1; endtask
task read; rd = 1; tick(); rd = 0; endtask
task check(input int p, input int l, input string what);
    if (press !== p || lost !== l) begin
        $display("FAIL %s: press %0d lost %0d, want %0d %0d", what, press, lost, p, l);
        fails++;
    end
endtask
initial begin
    tick(3);
    read();                                     // gap starts here
    keys[0] = 1; tick(5); read(); keys[0] = 0; tick(5); read();
    check(1, 0, "seen press");
    keys[1] = 1; tick(3); keys[1] = 0; tick(3); read();
    check(2, 1, "press between reads");
    keys[2] = 1; keys[3] = 1; tick(2); keys = 0; tick(2); read();
    check(4, 3, "two presses between reads");
    keys[4] = 1; rd = 1; tick(); rd = 0; keys[4] = 0; tick(2); read();
    check(5, 3, "down on the read's clock");
    keys[5] = 1; tick(2); read(); tick(2); read(); tick(2); read(); keys[5] = 0; tick(2); read();
    check(6, 3, "held across reads");
    // a lost press's length is taken within 6 clocks (a key at a time), so the taps are 8 apart
    keys[0] = 1; tick(2); keys[0] = 0; tick(8); keys[0] = 1; tick(2); keys[0] = 0; tick(2); read();
    check(8, 5, "two taps of one key between reads");
    tick(8);
    // lost press lengths so far: 3 (key 1), 2 and 2 (keys 2, 3), 2 and 2 (key 0's taps)
    if (l_min !== 2 || l_max !== 3 || l_short !== 5) begin
        $display("FAIL lengths: min %0d max %0d short %0d, want 2 3 5", l_min, l_max, l_short);
        fails++;
    end
    tick(100); read();
    if (gap_max < 108 || gap_max > 110) begin $display("FAIL gap_max %0d", gap_max); fails++; end
    frame = 1; tick(); frame = 0;
    read(); read(); read();
    frame = 1; tick(); frame = 0;
    if (l_reads !== 3) begin $display("FAIL l_reads %0d, want 3", l_reads); fails++; end
    keys[1] = 1; tick(300000); keys[1] = 0; tick(2); read(); tick(8);
    check(9, 6, "a long press between reads");
    if (l_max !== 300000 || l_short !== 5) begin
        $display("FAIL long press: max %0d short %0d, want 300000 5", l_max, l_short);
        fails++;
    end
    clear = 1; tick(); clear = 0;
    check(0, 0, "clear");
    if (l_min !== 21'h1FFFFF || l_max !== 0 || l_short !== 0) begin
        $display("FAIL clear lengths");
        fails++;
    end
    $display("%s (%0d failures)", fails ? "FAILED" : "PASSED", fails);
    $finish;
end
endmodule
