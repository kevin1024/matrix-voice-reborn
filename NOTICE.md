# Source provenance and release status

This private development snapshot preserves upstream source notices. No blanket license has been chosen for original contributions. Resolve the project license and source-distribution obligations before making this repository public or distributing images.

| Path | Origin and changes |
| --- | --- |
| [third_party/matrix-fpga](third_party/matrix-fpga) | Selected unmodified Voice HDL, constraints and support files from [MATRIX Labs, d9091b1](https://github.com/matrix-io/matrix-voice-fpga/tree/d9091b13153d0967be3b075b0a93c66ee02a51a5). See [license](third_party/matrix-fpga/LICENSE) and individual file notices. |
| [programmer](programmer) | Local Pi programming tools. GPIO assignments and USER1 framing follow MATRIX xc3sprog (f4bebd014da3e7e8f6b04dbe41de089b256a9a1b). The external MATRIX bridge is excluded. |
| [full/voice.patch](full/voice.patch) and [startup.py](full/startup.py) | Local modifications to the above design applied to disposable build copies. |
| [third_party/matrix-fw](third_party/matrix-fw) | Unmodified microphone reference from [b4cedev/esphome_matrixio, 754096c](https://github.com/b4cedev/esphome_matrixio/tree/754096c22c1e8c1bb471b8d02a472041cf871fc0). Used only for the simulation comparison. |
| [firmware/esphome](firmware/esphome) | Based on the same ESPHome fork with local beamforming, direction and control changes. The [upstream license](firmware/LICENSE) distinguishes runtime and Python sources. The FIR coefficient file credits MATRIX HAL. |

Review per-file provenance, including FIR coefficients and third-party notices, before release. Xilinx tools, licenses, implementation reports and bitstreams are excluded.
