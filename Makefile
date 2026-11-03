BUILD := build
IVERILOG ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator

.PHONY: basic lint clean synth uvm-questa

basic:
	mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_sync_fifo -o $(BUILD)/sync_fifo_basic.vvp \
		rtl/sync_fifo.sv tb/basic/tb_sync_fifo.sv
	$(VVP) $(BUILD)/sync_fifo_basic.vvp

lint:
	$(VERILATOR) --lint-only -Wall rtl/sync_fifo.sv

synth:
	mkdir -p $(BUILD)
	yosys -s synth/sync_fifo.ys

# Commercial simulator target. Set UVM_HOME to your UVM source directory.
uvm-questa:
	@test -n "$(UVM_HOME)" || (echo "Set UVM_HOME first" && exit 1)
	mkdir -p $(BUILD)/questa
	cd $(BUILD)/questa && vlib work
	cd $(BUILD)/questa && vlog -sv +incdir+../../tb/uvm +incdir+$(UVM_HOME)/src \
		$(UVM_HOME)/src/uvm_pkg.sv \
		../../rtl/sync_fifo.sv \
		../../tb/uvm/sync_fifo_if.sv \
		../../tb/uvm/sync_fifo_pkg.sv \
		../../tb/sva/sync_fifo_sva.sv \
		../../tb/sva/sync_fifo_bind.sv \
		../../tb/uvm/tb_sync_fifo_uvm.sv
	cd $(BUILD)/questa && vsim -c tb_sync_fifo_uvm -do "run -all; quit -f"

clean:
	rm -rf $(BUILD) *.vcd transcript work

DEPTH ?= 8
WIDTH ?= 8
SEED ?= 42
FIFO_FLAGS ?=
OBJ := $(abspath $(BUILD))/verilator-$(DEPTH)x$(WIDTH)$(if $(FIFO_FLAGS),-registered)
.PHONY: cpp matrix route
cpp:
	mkdir -p $(OBJ)
	$(VERILATOR) $(FIFO_FLAGS) --cc --exe --build -j 2 --top-module sync_fifo --Mdir $(OBJ) \
		-GDEPTH=$(DEPTH) -GDATA_WIDTH=$(WIDTH) \
		-CFLAGS "-DTEST_DEPTH=$(DEPTH) -DTEST_WIDTH=$(WIDTH)" \
		rtl/sync_fifo.sv $(abspath tb/cpp/fifo_test.cpp)
	$(OBJ)/Vsync_fifo $(SEED)

matrix:
	$(MAKE) cpp DEPTH=1 WIDTH=1
	$(MAKE) cpp DEPTH=3 WIDTH=13
	$(MAKE) cpp DEPTH=8 WIDTH=8
	$(MAKE) cpp DEPTH=17 WIDTH=32

route:
	mkdir -p $(BUILD)
	yosys -q -p 'read_verilog -sv rtl/sync_fifo.sv; synth_ice40 -top sync_fifo -json $(BUILD)/fifo.json'
	nextpnr-ice40 --hx8k --package ct256 --json $(BUILD)/fifo.json \
		--freq 100 --seed 1 --pcf-allow-unconstrained --report $(BUILD)/timing.json \
		--log $(BUILD)/route.log

.PHONY: optimized benchmark
optimized:
	$(VERILATOR) --lint-only -Wall -DFIFO_REGISTER_FLAGS -DFIFO_BLOCK_RAM rtl/sync_fifo.sv
	$(MAKE) matrix FIFO_FLAGS="-DFIFO_REGISTER_FLAGS -DFIFO_BLOCK_RAM"

benchmark:
	python3 scripts/benchmark.py

.PHONY: formal
formal:
	mkdir -p $(BUILD)
	@set -e; for mode in baseline optimized; do \
		defs=""; if [ "$$mode" = optimized ]; then defs="-DFIFO_REGISTER_FLAGS -DFIFO_BLOCK_RAM"; fi; \
		yosys -q -l $(BUILD)/formal-$$mode.log -p "read_verilog -formal -sv -DSYNTHESIS $$defs rtl/sync_fifo.sv formal/fifo_formal.sv; prep -top fifo_formal -flatten; memory_map; opt; sat -seq 12 -set-assumes -prove-asserts -verify -show-ports"; \
		echo "PASS: $$mode FIFO (2x4, 12 steps)"; \
	done
