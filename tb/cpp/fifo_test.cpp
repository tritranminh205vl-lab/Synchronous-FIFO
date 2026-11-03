#include "Vsync_fifo.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <queue>
#include <random>

int main(int argc, char** argv) {
    constexpr unsigned depth = TEST_DEPTH;
    constexpr unsigned width = TEST_WIDTH;
    static_assert(width >= 1 && width <= 32, "C++ model supports 1..32 bits");
    const unsigned seed = argc > 1 ? std::stoul(argv[1]) : 42;
    std::mt19937 rng(seed);
    Vsync_fifo dut;
    std::queue<uint32_t> fifo;
    uint32_t expected = 0;
    unsigned cycles = 0, reads = 0, writes = 0;
    auto tick = [&](bool push, bool pop, bool reset = false) {
        ++cycles;
        dut.clk = 0;
        dut.rst_n = !reset;
        dut.push = push;
        dut.pop = pop;
        dut.din = rng() >> (32 - width);
        dut.eval();
        // Both decisions use occupancy before the rising edge.
        const bool rd = pop && !fifo.empty();
        const bool wr = push && fifo.size() < depth;
        if (reset) {
            fifo = {};
            expected = 0;
        } else {
            if (rd) { expected = fifo.front(); fifo.pop(); ++reads; }
            if (wr) { fifo.push(dut.din); ++writes; }
        }
        dut.clk = 1;
        dut.eval();
        if (dut.dout != expected || dut.count != fifo.size() ||
            dut.empty != fifo.empty() || dut.full != (fifo.size() == depth)) {
            std::fprintf(stderr, "FAIL depth=%u width=%u seed=%u cycle=%u reset=%d push=%d pop=%d "
                         "count=%u/%zu dout=%u/%u empty=%d full=%d\n",
                         depth, width, seed, cycles, reset, push, pop,
                         unsigned(dut.count), fifo.size(), unsigned(dut.dout),
                         expected, dut.empty, dut.full);
            std::exit(1);
        }
    };
    tick(1, 1, true);
    tick(0, 1);
    tick(1, 1); // empty: write only
    for (unsigned i = 1; i < depth; ++i) tick(1, 0);
    tick(1, 0); // overflow attempt
    tick(1, 1); // full: read only
    for (unsigned i = 0; i < 3 * depth; ++i) tick(1, 1);
    tick(1, 0);
    tick(1, 1, true); // reset while occupied
    for (unsigned i = 0; i < 10000; ++i) {
        const unsigned op = rng() & 3;
        tick(op & 1, op & 2);
    }
    while (!fifo.empty()) tick(0, 1);
    tick(0, 0);
    dut.final();
    std::printf("PASS depth=%u width=%u seed=%u cycles=%u reads=%u writes=%u\n",
                depth, width, seed, cycles, reads, writes);
}
