"""Compare four 8x8 FIFO implementations on the same HX8K and routing seeds."""
import csv
import json
import os
import statistics
import subprocess
from pathlib import Path

OUT = Path("build/benchmark")
CELLS = os.environ.get("ICE40_CELLS", "/usr/share/yosys/ice40/cells_sim.v")
FLAGS = "-DFIFO_REGISTER_FLAGS"
RAM = "-DFIFO_BLOCK_RAM"


def run(log, *args):
    with log.open("w") as stream:
        subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT, check=True)


def benchmark(name, defines):
    dest = OUT / name
    dest.mkdir(parents=True, exist_ok=True)
    run(dest / "synth.log", "yosys", "-p",
        f"read_verilog -sv {defines} rtl/sync_fifo.sv; "
        f"synth_ice40 -top sync_fifo -json {dest}/fifo.json; "
        f"write_verilog -noattr {dest}/netlist.v")
    run(dest / "compile.log", "iverilog", "-g2012", "-DFIFO_NETLIST",
        "-DNO_ICE40_DEFAULT_ASSIGNMENTS", "-s", "tb_sync_fifo",
        "-o", dest / "sim.vvp", CELLS, dest / "netlist.v", "tb/basic/tb_sync_fifo.sv")
    run(dest / "sim.log", "vvp", dest / "sim.vvp")
    if "FINAL RESULT: TEST PASSED" not in (dest / "sim.log").read_text():
        raise RuntimeError(f"Netlist simulation failed: {dest}/sim.log")

    rows = []
    for seed in range(1, 11):
        report = dest / f"seed{seed}.json"
        run(report.with_suffix(".log"), "nextpnr-ice40", "--hx8k", "--package",
            "ct256", "--freq", "100", "--seed", str(seed), "--pcf-allow-unconstrained",
            "--json", dest / "fifo.json", "--report", report)
        data = json.loads(report.read_text())
        util = data["utilization"]
        clock, = data["fmax"].values()
        path = next(p["path"] for p in data["critical_paths"]
                    if p["from"] == p["to"] and p["from"].startswith("posedge"))
        routing = sum(x["delay"] for x in path if x["type"] == "routing")
        rows.append(dict(variant=name, seed=seed, lc=util["ICESTORM_LC"]["used"],
                         ram=util["ICESTORM_RAM"]["used"], mhz=round(clock["achieved"], 3),
                         delay_ns=round(sum(x["delay"] for x in path), 3),
                         routing_ns=round(routing, 3), start=path[0]["from"]["cell"],
                         end=path[-1]["to"]["cell"]))
    freq = [r["mhz"] for r in rows]
    print(name, rows[0]["lc"], rows[0]["ram"], min(freq),
          statistics.median(freq), max(freq), flush=True)
    return rows


if __name__ == "__main__":
    print("variant LC RAM min_MHz median_MHz max_MHz")
    results = []
    for variant, options in [("baseline", ""), ("flags", FLAGS), ("ram", RAM),
                             ("combined", FLAGS + " " + RAM)]:
        results.extend(benchmark(variant, options))
    with (OUT / "results.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=results[0], lineterminator="\n")
        writer.writeheader()
        writer.writerows(results)
