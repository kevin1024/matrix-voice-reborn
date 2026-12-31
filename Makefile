SRC ?= $(CURDIR)/third_party
MIC = $(SRC)/matrix-fpga/voice_core/rtl/wb_mic_array
FW = firmware/esphome/components/matrixio
YOSYS ?= yosys
.PHONY: test compare upstream synth
test: adaptive-host learning-test startup-test
build:
	mkdir -p build
compare: | build
	python3 vectors.py third_party/matrix-fw
	$(CXX) -std=c++17 -ffp-contract=off -O2 build/reference.cpp -o build/reference
	build/reference < build/input.txt > build/float.txt
	iverilog -g2012 -s tb -o build/test beamformer.v tb.sv
	vvp build/test
	python3 check.py
upstream: | build
	python3 vectors.py $(FW) coeff
	iverilog -g2012 -s smoke -o build/smoke beamformer.v smoke.sv $(MIC)/*.v
	vvp build/smoke
synth: | build
	rm -f build/net.json
	$(YOSYS) -p 'read_verilog beamformer.v; synth_xilinx -family xc6s -top beamformer -noiopad -noclkbuf; check -assert; stat; write_json build/net.json' > build/synth.log
	python3 resources.py

.PHONY: integrated pdm
pdm: | build
	python3 vectors.py $(FW) coeff
	$(MAKE) system-sim SIM_ARGS=+pdm
.PHONY: system-sim
integrated: compare boundary
	$(MAKE) system-sim
system-sim: | build
	@set -e; d=$$(SRC="$(SRC)" full/prepare $(VARIANT)); \
	sed 's/module mic_fir /module mic_fir_original /' "$(MIC)/fir.v" > "$$d/original.v"; \
	python3 full/sim_compat.py "$$d"; \
	iverilog -g2012 $(SIM_FLAGS) -s system_test -o "$$d/test" full/system_tb.sv "$$d"/original.v "$$d"/system.v "$$d"/beamformer.v "$$d"/wb_beam.v "$$d"/rtl/*/*.v; \
	vvp "$$d/test" $(SIM_ARGS)

.PHONY: boundary
boundary: | build
	iverilog -g2012 -s boundary_test -o build/boundary beamformer.v full/wb_beam.v full/boundary_tb.sv
	vvp build/boundary

.PHONY: firmware-test firmware-build
firmware-test: compare
	$(CXX) -std=c++17 -Wall -Wextra -Werror -O2 firmware/tests/beam.cpp -o build/firmware-test
	build/firmware-test
firmware-build:
	firmware/verify-build

.PHONY: dual
dual: mixer dual-boundary | build
	python3 full/dual.py
	$(MAKE) system-sim VARIANT=dual SIM_FLAGS=-DTEST_DUAL

.PHONY: dual-synth acoustic
dual-synth: | build
	rm -f build/dual.json
	$(YOSYS) -p 'read_verilog -DDUAL_BEAM beamformer.v full/beam_mix.v full/wb_beam.v; synth_xilinx -family xc6s -top wb_beam -flatten -noiopad -noclkbuf; check -assert; stat; write_json build/dual.json' > build/dual-synth.log
	test -s build/dual.json
	python3 resources.py dual
acoustic: | build
	python3 full/acoustics.py >build/acoustics.csv
	python3 full/acoustics.py --tv-metres 0.30 >build/near.csv
	cat build/acoustics.csv

.PHONY: mixer
mixer: | build
	iverilog -g2012 -s mix_test -o build/mixer full/beam_mix.v full/mix_tb.sv
	vvp build/mixer

.PHONY: dual-boundary
dual-boundary: | build
	iverilog -g2012 -DDUAL_BEAM -s boundary_test -o build/dual-boundary beamformer.v full/beam_mix.v full/wb_beam.v full/boundary_tb.sv
	vvp build/dual-boundary

.PHONY: dual-host
dual-host: compare
	python3 full/dual.py
	$(CXX) -std=c++17 -Wall -Wextra -Werror -O2 firmware/tests/beam.cpp -o build/dual-host
	build/dual-host dual

.PHONY: adaptive
adaptive: adaptive-boundary | build
	python3 full/adaptive.py > build/adaptive.csv
	iverilog -g2012 -s adaptive_test -o build/adaptive full/beam_mix.v full/adaptive_mix.v full/adaptive_tb.sv
	vvp build/adaptive

.PHONY: adaptive-system adaptive-synth
adaptive-system: adaptive
	$(MAKE) system-sim VARIANT=adaptive SIM_FLAGS="-DTEST_DUAL -DTEST_ADAPTIVE"
adaptive-synth: | build
	rm -f build/adaptive.json
	$(YOSYS) -p 'read_verilog -DDUAL_BEAM -DADAPTIVE_BEAM beamformer.v full/beam_mix.v full/adaptive_mix.v full/wb_beam.v; synth_xilinx -family xc6s -top wb_beam -flatten -noiopad -noclkbuf; check -assert; stat; write_json build/adaptive.json' > build/adaptive-synth.log
	python3 resources.py adaptive

.PHONY: adaptive-host
adaptive-host: compare adaptive
	$(CXX) -std=c++17 -Wall -Wextra -Werror -O2 firmware/tests/beam.cpp -o build/adaptive-host
	build/adaptive-host dual adaptive

.PHONY: adaptive-boundary
adaptive-boundary: | build
	iverilog -g2012 -DDUAL_BEAM -DADAPTIVE_BEAM -s boundary_test -o build/adaptive-boundary beamformer.v full/beam_mix.v full/adaptive_mix.v full/wb_beam.v full/boundary_tb.sv
	vvp build/adaptive-boundary

.PHONY: learning-test
learning-test: | build
	$(CXX) -std=c++17 -O2 -Wall -Wextra -Werror firmware/tests/learning.cpp firmware/esphome/components/matrixio/microphone/direction_estimator.cpp -o build/learning-test
	build/learning-test

.PHONY: startup-test
startup-test: | build
	@set -e; d=$$(SRC="$(SRC)" full/prepare adaptive); \
	iverilog -g2012 -s startup_test -o build/startup-test full/startup_tb.sv "$$d"/rtl/wb_bram/bram.v; \
	vvp build/startup-test

.PHONY: tuning-test
tuning-test: | build
	python3 full/tuning_test.py

.PHONY: programmer programmer-test
programmer: build/programmer/flash build/programmer/version build/programmer/boot
build/programmer/%: programmer/%.c
	mkdir -p build/programmer
	$(CC) $(CFLAGS) -Wall -Wextra -Werror -O2 $< -o $@
programmer-test: programmer
	$(CC) -Wall -Wextra -Werror -O2 -DSIM programmer/flash.c -o build/programmer/sim
	python3 -m unittest discover -s programmer -v
