# ESPHome bench configuration

Use ESPHome 2026.9.1 and an ESP32 MATRIX Voice. Keep example.yaml beside
esphome/components. Use a unique node name and a local, ignored secrets.yaml
with wifi_ssid, wifi_password and api_key. Generate a distinct API key with
`openssl rand -base64 32`. Validate with `esphome config firmware/example.yaml`.
The Start listening button starts one Assist session. Wake-word activation,
speaker playback and automatic TV suppression are omitted. The always-on
direction detector processes microphone frames even when Assist is idle.

| Beamforming | Prefer FPGA beamforming | Voice assistant input |
| --- | --- | --- |
| Off | Either | Centre microphone |
| On | Off (default) | Original ESP32 delay and sum |
| On | On | Verified FPGA mono when available, otherwise ESP32 delay and sum |

The diagnostic **FPGA beamforming active** reports recent hardware audio.
It expires after 250 ms without hardware frames plus a 100 ms off filter.
The preference alone does not indicate success. The log reports source
changes. Turning off the preference immediately restores software selection.
This does not reprogram or restore the FPGA.

## How it works

The supplied configuration enables direction estimation with eight channels,
512 samples at nominal 16 kHz. The ESP32 still reads all eight microphones,
estimates direction, computes steering, applies gain and runs the callbacks.
Only the delay and sum moves to the FPGA. The ESP32 must be the sole steering
writer. Leave the preference off with stock gateware.

- When enabled, probe word 0x5000 for 0xBF01. A missing signature suppresses
  further probes until reset or toggle. No steering writes occur on that path.
- Check metadata around the raw reads. Drop a frame if the counter changes
  across the raw buffer. Use software while acquiring three consecutive
  steering commands. Stage eight Q2.14 delays at 0x5010 and commit at 0x5005.
  After reading frame F, capture of F+1 is underway, so target F+2. This adds
  about 64 ms to steering changes relative to software applied to frame F.
- Verify the accepted, active and published tags, then read 512 signed words
  from 0x5200 and recheck metadata. Compare every sample on acquisition and
  every 64th sample thereafter with a fixed-point reference. Spot checks can
  miss corruption. Preserve previous raw samples and applied delays for fallback.
  A gap, bad tag, failed comparison or fault forces software and reacquisition.
  Loss of the microphone IRQ stops both paths.
- Hardware adds 1,024 mono bytes plus control traffic per frame to the 8,192
  raw bytes. Measure actual CPU, dropped frames, wake accuracy and moving
  speaker response on the board before drawing performance conclusions.


## Experimental automatic suppression

The optional TvLearning class requires two independently measured bearings.
The example leaves this controller disconnected. The following notes
describe the policy implemented in tv_learning.h.

TvLearning::label() reports the controller phase. At 16 kHz
each 512-sample frame lasts 32 ms.

- Waiting requires 12 consecutive fresh observations near the TV (within
  12 degrees for both instantaneous and smoothed estimates). The signal
  must clear the tracked background by 10 dB, pass both confidence checks,
  have no full-scale samples and show at least 0.996 phase agreement.
- Settling steers toward the seat and TV for four frames. Learning requests
  eight TV-reference updates (256 ms total). Fixed subtraction stays zero.
- Checking covers the two-frame command delay and the one-frame estimator
  delay. If a wake event, stale estimate or ambiguous sound interrupts
  acquisition, abandon the batch and discard the pending host pipeline.
- Frozen uses verified adaptive audio without updating weights. A wake
  or listening event keeps a completed filter frozen. Outside a turn,
  48 frames without reliable TV evidence release it. A stale estimate
  or a 30-second lifetime limit also releases it.
- Cooldown waits 1.2 seconds after an interruption or turn. Muting,
  disabling the feature or changing calibration discards pending learning.
  If the FPGA cannot be verified, use normal fallback and reacquire.

The controller infers TV-only periods from spatial coherence. It has no
independent TV feed or speaker identification. Someone beside the TV or
speech buried under much louder audio can still fool the gate. A reflective
room, stereo speakers or microphone mismatch may prevent learning entirely.
Synthetic tests with a TV at 30 cm passed with a 10% reflected amplitude and
stayed in Waiting at 40%. These thresholds are experimental. The adaptive
filter's modeled performance assumes successful acquisition.
