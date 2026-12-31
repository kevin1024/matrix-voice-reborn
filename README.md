# MATRIX Voice Reborn

Experimental eight-channel beamforming for the **MATRIX Voice ESP32** with a Spartan-6 XC6SLX9. The FPGA steers and sums the microphone channels. The ESP32 estimates sound direction, sends steering commands and checks the returned audio against a software reference. Home Assistant receives a mono microphone stream through ESPHome.

This is an independent development project. The repository contains source, simulations and a bench configuration. The experimental Pi 4B programmer [restored stock and reinstalled the custom image](docs/validation.md#physical-fpga-round-trip) on one spare board. Supply your own verified images.

## Start with the simulator

On Linux, install GNU Make, Bash, Python 3.10+, a C++17 compiler, GNU patch and Icarus Verilog with SystemVerilog support. The source snapshots under `third_party` let the simulations run offline. No device, Xilinx installation or Home Assistant instance is needed.

```sh
make test
make adaptive-system
```

The first command checks the fixed-point datapath, the original floating-point implementation, startup, steering, host fallback and the learning policy. The second exercises full-system SPI transfers with synthetic frames. To run the longer microphone front-end simulation, use `make pdm VARIANT=adaptive SIM_FLAGS="-DTEST_DUAL -DTEST_ADAPTIVE"`.

## Choose a starting point

| Goal | Entry point |
| --- | --- |
| Understand the fractional delay and sum | [Beamformer RTL](beamformer.v) |
| Inspect the SPI registers, timing and simulation model | [FPGA integration](full/README.md) |
| Compile a generic Assist microphone | [ESPHome example](firmware/README.md) |
| Back up, install or recover the FPGA | [Pi programmer](programmer/README.md) |
| Evaluate the evidence and limitations | [Bench results](docs/validation.md) |
| Check imports and distribution status | [Source provenance](NOTICE.md) |

For full implementation, supply a licensed ISE 14.7 environment and source its settings in Bash. Run `full/flow adaptive` from this directory. This stops after timing analysis. Verify timing for **each** placement. Neither a signature match nor successful synthesis establishes safe flash boot.

## Before a public release

- Test the generic example on a second board and verify the pinout and board revision.
- Validate the interrupt scheduling change under sustained Assist traffic and playback.
- Compare recognition at fixed distance and noise levels, with software and hardware steering.
- Verify the packaged backup command and cold boot on a spare.
- Review upstream notices, new-code licensing and redistribution of any proposed artifacts.

Keep credentials, recordings, raw serial logs, device dumps and proprietary tools out of commits and issue reports. Report test conditions and aggregate counters instead.
