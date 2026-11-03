// Independent two-entry shift queue. Only the first edge requires reset.
module fifo_formal(input clk, rst_n, push, pop, input [3:0] din);
    wire [3:0] dout;
    wire [1:0] count;
    wire empty, full;
    sync_fifo #(.DEPTH(2), .DATA_WIDTH(4)) dut (.*);

    reg started = 0;
    reg [1:0] used;
    reg [3:0] head, tail, expected;
    wire wr = push && used < 2;
    wire rd = pop && used != 0;

    always @(posedge clk) begin
        started <= 1;
        if (!started)
            assume(!rst_n);
        else begin
            assert(count == used && count <= 2);
            assert(empty == (used == 0));
            assert(full == (used == 2));
            assert(dout == expected);
        end

        if (!rst_n) begin
            used <= 0;
            expected <= 0;
        end else begin
            used <= used + wr - rd;
            if (rd) begin
                expected <= head;
                head <= tail;
            end
            if (wr) begin
                if (used == 0 || rd) head <= din;
                else tail <= din;
            end
        end
    end
endmodule
