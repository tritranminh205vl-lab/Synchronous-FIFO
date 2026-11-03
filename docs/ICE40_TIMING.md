# 8x8 synchronous FIFO timing study

The default FIFO remains unchanged. Define `FIFO_REGISTER_FLAGS` to register
the boundary flags, `FIFO_BLOCK_RAM` to request block RAM, or both for the
highest median internal clock frequency in this experiment.

## Reproduce on Ubuntu 24.04

```bash
sudo apt-get install build-essential python3 iverilog verilator yosys nextpnr-ice40
make lint basic synth matrix optimized
make benchmark
```

Use Yosys 0.33, nextpnr-ice40 0.6 and Verilator 5.020 to match this run.
Override ICE40_CELLS if the iCE40 simulation library lives outside
/usr/share/yosys/ice40/cells_sim.v. The benchmark synthesizes each variant
once, simulates its mapped netlist with Icarus and routes it ten times.
See [recorded results](evidence/ice40_8x8.csv). New reports and logs land
in build/benchmark under the variant name. The original make route target
still uses the default design and seed 1.

## Results

Target iCE40 HX8K-CT256, 100 MHz, seeds 1 through 10, automatic I/O placement.
Frequencies are post-route estimates in MHz for internal register paths.

| Design | Logic cells | RAM blocks | Min | Median | Max |
|---|---:|---:|---:|---:|---:|
| Baseline | 148 | 0 | 153.02 | 164.43 | 175.81 |
| Registered flags | 149 | 0 | 144.07 | 161.14 | 177.34 |
| Block RAM | 62 | 1 | 183.72 | 184.54 | 203.63 |
| Both | 66 | 1 | 173.04 | 230.06 | 238.66 |

All 40 runs met 100 MHz. Combining both changes raised median Fmax by
39.9% and reduced logic cells by 55.4% relative to baseline. The cost is one
4 Kbit memory block for 64 payload bits (1.56% capacity used). Use the
baseline if RAM is scarce. RAM alone used the fewest logic cells and had the
highest minimum Fmax observed. Registering flags alone lowered the median.

## Why timing changed

For seed 1 the baseline path passed through the full and push logic to
the memory write enable. Routing accounted for 4.124 ns of the 5.975 ns
path. Block RAM replaces the distributed storage and its write enables.
Registering flags removes the occupancy comparison from the combinational
accept path. For the combined variant the seed 1 critical path instead
ended at the count logic (4.288 ns total, 2.850 ns routing).
The combined seed 2 path to a RAM read-side register took 5.779 ns,
illustrating placement sensitivity. These observations concern the mapped
netlists. They do not establish board I/O timing or measured throughput.

## Behavioral checks

On a write alone the next full flag tests whether the current count is
DEPTH-1. On a read alone the next empty flag tests whether the count is 1.
Both flags hold when accepted reads and writes balance. Synchronous reset
sets empty and clears full. This preserves the pre-edge acceptance policy,
including a rejected push on a full FIFO with a simultaneous pop.
There is no additional interface cycle.

The default and combined RTL each passed 40,155 cycles with seed 42 over
1x1, 3x13, 8x8 and 17x32 configurations. Each of the four mapped 8x8
netlists passed 6,450 scoreboard checks and all 27 manual coverage buckets.
The mapped tests use functional primitive models without routing delays.
