# MATRIX Voice Reborn

[![Simulation](https://github.com/kevin1024/matrix-voice-reborn/actions/workflows/simulation.yml/badge.svg?branch=main)](https://github.com/kevin1024/matrix-voice-reborn/actions/workflows/simulation.yml)
[![Bench builds](https://github.com/kevin1024/matrix-voice-reborn/actions/workflows/binaries.yml/badge.svg?branch=main)](https://github.com/kevin1024/matrix-voice-reborn/actions/workflows/binaries.yml)

Experimental eight-channel beamforming for the **MATRIX Voice ESP32** with a Spartan-6 XC6SLX9. The FPGA steers and sums the microphone channels. The ESP32 estimates sound direction, sends steering commands and checks the returned audio against a software reference. Home Assistant receives a mono microphone stream through ESPHome.

## Try the alpha

[Download v0.1.0-alpha](https://github.com/kevin1024/matrix-voice-reborn/releases/tag/v0.1.0-alpha) · [Installation and recovery](programmer/README.md) · [Hardware test results](docs/validation.md#physical-fpga-round-trip)

This independent project is experimental. We restored stock and reinstalled the custom FPGA image on **one spare board**. Use a dedicated Raspberry Pi 4B with 64-bit Linux and keep a verified stock backup before writing.

1. Download the six release assets into an empty directory and run `sha256sum -c SHA256SUMS`. Read `INSTALL.md` before connecting hardware. Obtain the separate MATRIX JTAG bridge listed there.
2. Use `voice-flash.bit` for persistent installation. **Never flash** `voice-sram.bit`. It uses the JTAG startup clock. The programmer accepts only the tested flash payload.
3. Build the [ESPHome example](firmware/README.md) with your own credentials. The FPGA image alone does not enable beamforming in ESPHome.

To explore the design without hardware, [run the simulator](#start-with-the-simulator). Recognition improvements have yet to be measured under controlled conditions.

## How audio reaches Assist

```mermaid
flowchart LR
    Mic["8 PDM microphones"] --> Filter["FPGA filters and PCM buffer"]
    Filter --> Sum["FPGA delay and sum"]
    Filter -->|8 raw channels| Host["ESP32 direction and software beam"]
    Host -->|Steering via SPI| Sum
    Sum -->|Mono and frame tags| Select["ESP32 frame checks"]
    Host -->|Software fallback| Select
    Select -->|Selected mono| HA["Home Assistant Assist"]
```

The ESP32 reads 512 samples per channel at a nominal 16 kHz. It estimates direction locally and can fall back to a software beam if hardware data is unavailable. The example starts an Assist session on demand. Direction estimation keeps running while Assist is idle.

## Compatibility

| Task | Tested setup | Scope |
| --- | --- | --- |
| Offline tests | Linux, Icarus Verilog, GCC, Python | Synthetic input and simulated flash |
| FPGA implementation | Xilinx ISE 14.7, XC6SLX9-2FTG256 | Timing depends on placement |
| ESPHome example | ESPHome 2026.9.1, ESP-IDF | Compile-tested. Physical trials used a development configuration |
| Flash and recovery | Dedicated Pi 4B with one MATRIX Voice ESP32 | Verified explicit restore and reinstall with an imported backup |

## Start with the simulator

On Linux, install GNU Make, Bash, Python 3.10+, C and C++17 compilers, GNU patch and Icarus Verilog with SystemVerilog support. The source snapshots under `third_party` let the simulations run offline. No device, Xilinx installation or Home Assistant instance is needed.

```sh
git clone https://github.com/kevin1024/matrix-voice-reborn.git
cd matrix-voice-reborn
make test
make adaptive-system
make programmer-test
```

The first Make target checks the fixed-point datapath, the original floating-point implementation, startup, steering, host fallback and the learning policy. The second exercises full-system SPI transfers with synthetic frames. The third runs the programmer tests against simulated flash. All three should exit successfully. To run the longer microphone front-end simulation, use `make pdm VARIANT=adaptive SIM_FLAGS="-DTEST_DUAL -DTEST_ADAPTIVE"`.

## Choose a starting point

| Goal | Entry point |
| --- | --- |
| Understand the fractional delay and sum | [Beamformer RTL](beamformer.v) |
| Inspect the SPI registers, timing and simulation model | [FPGA integration](full/README.md) |
| Compile a generic Assist microphone | [ESPHome example](firmware/README.md) |
| Inspect build artifacts | [Binary workflows](docs/binaries.md) |
| Back up, install or recover the FPGA | [Pi programmer](programmer/README.md) |
| Evaluate the evidence and limitations | [Bench results](docs/validation.md) |
| Check imports and distribution status | [Source provenance](NOTICE.md) |

For full implementation, supply a licensed ISE 14.7 environment and source its settings in Bash. Run `full/flow adaptive` from this directory. This stops after timing analysis. Verify timing for **each** placement. Neither a signature match nor successful synthesis establishes safe flash boot.

## Troubleshooting

| Symptom | First check |
| --- | --- |
| Missing iverilog or vvp | Install Icarus Verilog and check that both tools are on PATH. |
| ESPHome cannot find secrets | Use `firmware/verify-build` for a disposable compile or follow the [local configuration guide](firmware/README.md). |
| FPGA preferred but inactive | Check the active sensor and BF01 probe. Stock firmware uses the software path. See [selection checks](firmware/README.md#how-it-works). |
| Installer rejects the BIT file | Check the [approved digests](programmer/README.md#test-without-hardware). A JTAG-only build is unsuitable for flash. |
| Flash verification fails | Preserve the backup, stabilize power and follow [stock recovery](programmer/README.md#install-or-recover). |

## Remaining hardware validation

- Test the generic example on a second board and verify the pinout and board revision.
- Validate the interrupt scheduling change under sustained Assist traffic and playback.
- Compare recognition at fixed distance and noise levels, with software and hardware steering.
- Verify the packaged backup command and cold boot on a spare.

## License and participation

Original contributions use [GPLv3 only](LICENSE). See the [license map](NOTICE.md) for upstream exceptions and attributions. Read [contributing](CONTRIBUTING.md) for testing instructions and the [security policy](SECURITY.md) for private reporting.

Keep credentials, recordings, raw serial logs, device dumps and proprietary tools out of commits and issue reports. Report test conditions and aggregate counters instead.
