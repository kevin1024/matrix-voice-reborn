# Licensing and provenance

Original MATRIX Voice Reborn contributions are distributed under [GNU GPL version 3 only](LICENSE) (`GPL-3.0-only`), including the standalone beamformer, programmer, tests, build scripts and documentation. The combined FPGA work is distributed under GPLv3. Files taken from other projects retain their own notices and permissions. Keep those notices with copies.

## FPGA

[third_party/matrix-fpga](third_party/matrix-fpga) contains selected unmodified files from [MATRIX Labs d9091b1](https://github.com/matrix-io/matrix-voice-fpga/tree/d9091b13153d0967be3b075b0a93c66ee02a51a5). See the [upstream license](third_party/matrix-fpga/LICENSE). Many HDL headers specify GPL-3.0-or-later. Two Milkymist modules have distinct notices.

- [conbus.v](third_party/matrix-fpga/voice_core/rtl/wb_conbus/conbus.v) credits Sebastien Bourdeauducq and Johny Chi. Preserve its copyright and disclaimer. See [LGPL 2.1 or later](LICENSES/LGPL-2.1-or-later.txt).
- [conbus_arb.v](third_party/matrix-fpga/voice_core/rtl/wb_conbus/conbus_arb.v) credits Sebastien Bourdeauducq and specifies GPL-3.0-only.

**Changes dated 2026-12-31** apply to disposable build copies. [voice.patch](full/voice.patch) adds the beamformer bus interface in system.v and conbus.v, taps PCM in mic_array.v and wb_mic_array.v, and pipelines fir.v. [startup.py](full/startup.py) modifies bram.v and voice.ucf for initialization and timing. The upstream snapshot stays intact.

## ESPHome

[third_party/matrix-fw](third_party/matrix-fw) contains the unmodified microphone comparison source and [license](third_party/matrix-fw/LICENSE) from [b4cedev/esphome_matrixio 754096c](https://github.com/b4cedev/esphome_matrixio/tree/754096c22c1e8c1bb471b8d02a472041cf871fc0). The [ESPHome component](firmware/esphome/components/matrixio) uses the same base. Its [upstream license](firmware/LICENSE) specifies GPLv3 for C++ runtime code and MIT for Python and other upstream material.

**Changes dated 2026-12-31** modify direction_estimator.cpp/.h, microphone_array.cpp/.h and wishbone.h for steering, frame selection, interrupt handling and control. The new fpga_beam.h and tv_learning.h implement host checks and suppression control.

The [FIR table](firmware/esphome/components/matrixio/microphone_fir.h) credits [MATRIX ESP32 HAL](https://github.com/matrix-io/matrixio_hal_esp32). All 1,163 integers in FIR_default, including sample rates, match the [MATRIX Creator HAL table at 5eeac6a](https://github.com/matrix-io/matrix-creator-hal/blob/5eeac6a91687d56891fa421bf1e7a4132d9bd659/cpp/driver/microphone_core_fir.h) in order. See that revision's [GPLv3 license](https://github.com/matrix-io/matrix-creator-hal/blob/5eeac6a91687d56891fa421bf1e7a4132d9bd659/LICENSE).

## Programmer and external artifacts

The [Pi programmer](programmer) uses GPIO assignments and USER1 framing documented by [MATRIX xc3sprog f4bebd0](https://github.com/matrix-io/xc3sprog/tree/f4bebd014da3e7e8f6b04dbe41de089b256a9a1b) (iomatrixvoice.cpp, iowiringpi.cpp and progalgspiflash.cpp). No xc3sprog binary or MATRIX bridge is bundled.

The alpha includes project-generated FPGA bitstreams for the Xilinx XC6SLX9 and a Pi utility with its build source. Use the bitstreams only to program the intended Xilinx device. See [release assets](https://github.com/kevin1024/matrix-voice-reborn/releases/tag/v0.1.0-alpha) for build commits and the [ISE 14.7 agreement](https://download.amd.com/docnav/documents/eula/end-user-license-agreement_14.7.pdf) for Xilinx terms. Xilinx tools, vendor bridge, vendor programming images and device dumps are excluded. Review artifact permissions and corresponding source requirements separately before distributing binaries.

## Alpha Pi package

The three ARM64 helpers in v0.1.0-alpha statically link GNU libc from Ubuntu's `libc6-dev-arm64-cross` 2.39-0ubuntu8cross1. See the [Ubuntu build record](https://launchpad.net/ubuntu/+source/cross-toolchain-base/68ubuntu5/+build/28057768), [cross-toolchain sources](https://launchpad.net/ubuntu/+source/cross-toolchain-base/68ubuntu5), [glibc sources and patches](https://launchpad.net/ubuntu/+source/glibc/2.39-0ubuntu8) and [LGPL 2.1](LICENSES/LGPL-2.1-or-later.txt). GNU libc is copyright Free Software Foundation, Inc. and contributors. Individual library files carry their own notices.

The package includes the helper sources and build script in `source.tar.gz`. To rebuild or relink with a modified compatible libc, extract that archive, enter `source` and use an ARM64 cross compiler and sysroot containing your library. The compilation flags are in [ci/binaries](ci/binaries). Replace the helpers under `package-pi/build/programmer` in your working copy only after verifying the original package. The original checksums will no longer match a local rebuild.
