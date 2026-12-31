# MATRIX Voice integration

The patch adds one Wishbone slave to the public MATRIX Voice system, targeting
XC6SLX9-2FTG256. It retains the two SPI masters, arbitration, GPIO, DAC,
Everloop, configuration registers, PDM filters, raw buffer and both IRQ pins.
The beamformer is a parallel consumer of the FIR write strobe, PCM word and
interleaved write address. It cannot stall the microphones. The only new
address range is 0x5000–0x5fff. Probe the signature before relying on it.
The ID and version values alone do not identify this build. Probe the
capability words described below.

## Reproduce offline

Run from the repository root. The included source snapshots are sufficient.
The HDL source baseline is matrix-io/matrix-voice-fpga d9091b1. See the [license map](../NOTICE.md) for per-file exceptions.
Keep its license and notices when distributing combined sources.

- `full/prepare` prints the path of a fresh build directory containing the
  complete patched design. It copies the upstream sources, applies voice.patch
  and adds beamformer.v and wb_beam.v. No upstream files are edited.
- `make integrated` runs the fixed-point/host checks, targeted bus tests and
  four accelerated frames through system.v. Test PCM substitutes for FIR
  writes. The actual raw bank counter, SPI shift logic and bus are exercised.
  The two masters take turns staging and reading, with all 512 mono samples
  and both endpoints of each raw channel checked per frame.
- `make pdm` runs a separate system simulation with synthetic PDM, 128 actual
  FIR coefficient writes via ESP SPI, 4,096 raw word reads via Pi SPI, and
  512 mono reads via ESP SPI. It compares samples 144–511 to an independent
  zero-steer average delayed four samples. The first 144 allow FIR warmup.
- In both tests a fabric clock substitutes for the DCM. SPI runs at one
  bit per 15 fabric clocks on the Pi port (mode 0). The ESP32 port uses
  the firmware clock ratio of 8 MHz to 150 MHz in mode 3. sim_compat.py only reorders declarations and
  removes redundant net declarations for Icarus in disposable simulation
  copies. It does not modify the ISE design. Physical SPI margins, simultaneous
  contention, peripheral function and audio quality need bench validation.
- `full/flow baseline` builds pristine public HDL. `full/flow` builds the
  integrated system. Both run XST, NGDBuild, MAP, PAR and TRCE using the
  original voice.ucf and DCM. The 20 ns input clock is multiplied by three.
  Inspect flow.log, mapped.mrp, routed.par and timing.twr in each output
  directory. The scripts do not call BitGen or a programmer.

## SPI contract

Use existing little-endian 16-bit Wishbone words. The header is
`(word_address << 1) | read`. Hold select low across a burst. One host should
own steering. Do not let both hosts interleave target writes.

| Word address | Access | Meaning |
| --- | --- | --- |
| 0x5000 | R | Signature and protocol version 0xBF01 |
| 0x5001 | R | Bit 0 published and healthy, 1 sticky fault, 2 update pending, 3 last commit rejected |
| 0x5002 | R | Completed frame counter, modulo 65536, first publication 1 |
| 0x5003 | R | Steering tag used for published audio |
| 0x5004 | R | Steering tag currently in capture |
| 0x5005 | R/W | Write a tag to commit, read last accepted tag |
| 0x5010–0x5017 | W | Staging words, channels 0 through 7, signed Q2.14 delays |
| 0x5200–0x53FF | R | Published 512 signed PCM words, 1,024 bytes, zero before valid or after fault |

Reserved reads return zero. Writes elsewhere in the window are ignored.
The tap uses a single clock domain with the bus. The first frame defaults to
zero steering. Commit all eight targets together after writing the staging
words. A queued set is immutable. A second commit while pending is rejected
unless it coincides with frame start, when the old set is consumed and the
new one queued. Bit 3 clears on the next accepted commit. On a missed update,
the core holds the previous steering. Tag 0 is the reset default.

The public FIR originally sent the coefficient RAM output straight through
the multiplier to the truncation register. This path failed 150 MHz in both
the original and initially integrated builds. The patch registers each operand twice
and the full product and delays accumulator clear and write-enable by the same
three cycles. It leaves tap order, truncation, IRQ polarity and frame cadence
unchanged. Both raw IRQ edges shift three fabric cycles later relative to PDM.
The PDM test instantiates the unmodified FIR alongside the new one and compares
the coefficient addresses, every write strobe and the aligned sample values.

The raw IRQ changes first. One registered tap cycle, ten processing cycles
and one buffer write cycle later (12 clocks, 80 ns at 150 MHz), the final
word and completed frame metadata are published together. Do not assume a
new mono frame exists at the IRQ edge.

1. Wait for a healthy status and a changed frame counter. Reject a timeout.
2. Read the published tag and 1,024 bytes at 0x5200. Recheck the counter and
   status. Discard the audio if the counter changed or the status is unhealthy.
3. Allow the raw FIR to settle after startup or coefficient changes. Discard
   at least the first frame after configuration. The valid bit describes
   transport completeness, not filter warmup or usable sound.
4. Keep direction estimation, gain and software fallback on ESP32. Submit
   targets for a future frame. Match frame and steering tags when comparing
   FPGA and software audio. Raw words at 0x2000–0x2fff stay available.
5. On fault or unsupported rate fall back to raw audio. A reset clears the
   sticky fault and queued updates. No beam control write can reset the board.

## Verification on the complete public design

The default ISE 14.7 speed build uses the upstream pin and timing constraints.
The unmodified reference had 16 failing endpoints on the generated fabric
clock. The first integrated build had the same 16. Two extra FIR stages left
a setup violation of 0.138 ns, with three other placements also missing timing.
The delivered three-stage change meets the original 150 MHz constraint.
No timing exceptions were added. A different placement or RTL change needs
a fresh check because the margin is small.

| MAP / PAR metric | Upstream | Integrated |
| --- | ---: | ---: |
| Worst fabric setup slack | -1.941 ns | +0.155 ns |
| Slice LUTs | 2,056 | 3,220 |
| Slice registers | 1,370 | 2,142 |
| Occupied slices | 759 | 1,088 |
| RAMB16BWER / RAMB8BWER | 13 / 3 | 14 / 3 |
| DSP48A1 | 1 | 2 |

The final simulation verified all 2,048 mono words in four injected frames
against the tested core, plus a separate synthetic PDM run with 5,064 aligned
FIR writes. Unknown startup words may match as unknown during warmup. The
test requires known values after warmup. Separate checks exercise power-up,
a simultaneous commit and frame boundary, overrun and reset.

Review the ten unused history RAM outputs reported by PAR and the baseline
MAP warning 2410 about initial contents of 9 Kb RAM. Load all FIR taps before
using audio. The supplied UCF does not specify external setup/hold requirements
or constrain every GPIO-derived clock. A passing period check does not validate
all external interfaces, asynchronous inputs, pin safety or stock audio parity.
The HDL package excludes firmware and programming images.

## Experimental dual beam (DB01)

The default build stays single beam. Use `make dual` for a signed mixer
test, control and fault injection, then four frames via both SPI ports.
`make pdm VARIANT=dual SIM_FLAGS=-DTEST_DUAL` tests the original zero-steer
path from PDM. `make dual-synth` estimates the isolated Wishbone peripheral
with Yosys. `full/flow dual` runs the complete ISE build through timing only.
The baseline timing numbers above do not apply to this variant.

Both cores consume the same eight PCM channels and have independent delay
histories. A fault in either or a mismatch in result valid/index disables
the published buffer until reset. Only one mixed stream is published.
Publication moves from 12 to 15 clocks after raw IRQ (100 ns at 150 MHz).
All BF01 addresses still work. Check both BF01 and DB01 before using the
extra words. Never operate a second SPI controller during host steering.

| Word | Access | Dual build |
| --- | --- | --- |
| 0x5006 | R | 0xDB01 extension signature |
| 0x5007 | W | Stage bit 2 to hold the previous speaker target, bits 1:0 for reference gain in quarters |
| 0x5007 | R | Controls in capture, not the last published frame |
| 0x5018–0x501F | W | Eight signed Q2.14 reference delays |

Stage speaker, reference and control before the usual single tag write to
0x5005. A hold discards the staged speaker target for that commit. Acquire
a good speaker bearing with hold clear before asserting hold. If the commit
coincides with frame start, the queued command goes into capture and hold
preserves its target for the following frame. Release with a fresh target
and controls zero. Commands persist until updated or reset. There is no
automatic wake detection, speaker identification or timeout in the FPGA.
The host must set and release hold. Reference gain changes in a step.
Keep gain zero during acquisition. The delay ramp takes a frame to settle.

The mixer computes saturate16(floor((4*speaker - k*reference)/4)).
Reset clears hold and gain. The lab FpgaBeam::finish method accepts an optional Dual command and
tracks both target histories and gain by frame tag. It checks DB01 before
extension writes, clears staged controls after committing, and verifies
mixed PCM using the same sampling policy as the single-beam path.
Run `make dual-host` for its mock-bus test. The host library supports
the AD01 controller described in ../firmware/README.md.
A reboot of the ESP32 alone does not reset FPGA controls.

### Acoustic experiment

`make acoustic` writes build/acoustics.csv. The integer model used to
check the SPI stream runs separate equal-power plane-wave sweeps through
the settled delay filters. Both sources use the same 15 tones from 312.5
to 3375 Hz. Ratios compare against the same fixed speaker beam with zero
subtraction. These are direct-path estimates without room reflections,
gain control, near-field effects, motion or recognition.

At 90 degrees and quarter gain, speech falls 0.96 dB and the interference
falls 2.63 dB. At three-quarter gain the ratio worsens by 1.29 dB.
At zero separation both sources attenuate equally. Fixed subtraction can
damage speech. Keep it disabled for uncertain or overlapping directions.
This experiment does not implement adaptive cancellation or guarantee a null.

For a nearby source, `make acoustic` also saves build/near.csv. The example
places a point source 0.30 m from the centre and the talker 4.572 m away.
It models spherical propagation distance and inverse-distance pressure for
each microphone. Use `python3 full/acoustics.py --tv-metres 0.5` to vary it.
The selected distance is illustrative. Stereo speakers and reflections
need a separate test. Quarter gain at 90 degrees improves the modeled
ratio by 1.63 dB here. A source on the talker's bearing gets no useful
separation.

## Adaptive TV reference (experimental AD01)

Run `make adaptive-host` for the integer model, standalone RTL test and C++
mock host. Run `make adaptive-system` for the complete two-port SPI simulation,
`make adaptive-synth` for Yosys estimates of the peripheral alone, and
`full/flow adaptive` for the ISE speed build. These commands do not flash
the board. The standard and DB01 builds omit adaptive logic.

The filter models TV leakage into the primary beam with three signed
coefficients. The reference features are TV[n-4], the average of TV[n-2]
and TV[n-6], and the average of TV[n] and TV[n-8]. Each average rounds
down. The prediction is the weighted sum shifted right ten bits. Subtract
it from speaker[n-4] and saturate to signed PCM. The symmetric taps model
frequency-dependent leakage with limited phase flexibility. In particular,
they cannot reproduce arbitrary reflected paths.

During TV-only training the sign-sign LMS update changes each coefficient
by one count toward the sign of error times feature. The three magnitude
limits are 256, 384 and 256 counts. Updates require absolute error at least
16 and peak absolute feature at least 256. Ignore individual features below
64. Frozen operation performs no updates. The filter assumes at least eight
clocks per sample. The integrated path has at least 88. The mixed bank is
published 19 clocks after raw IRQ. Frozen audio has four extra sample periods
of group delay (0.25 ms). Switch modes outside speech to avoid a discontinuity.

| Word | Behavior |
| --- | --- |
| 0x5008 | Read 0xAD01 after BF01 and DB01 checks |
| 0x5009 | Write staged mode, read current capture mode |
| 0x500A–C | Read three sign-extended weights at end of published frame |
| 0x500D | Read published mode |

Mode 0 outputs the existing fixed mix and clears weights. Mode 1 learns
while outputting the fixed mix. Mode 2 freezes weights and outputs adaptive
audio. Reserved mode 3 behaves like 0. A successful 0x5005 commit clears
the staged mode. Re-arm every frame. Without another commit, the next
frame returns to mode 0, retaining the ordinary DB01 fixed controls.
Set fixed gain to zero for a clean bypass. Read coefficients and audio
inside the same stable frame-counter checks. The final weights of a
learning frame must match the following frozen frame.

The example leaves automatic control disabled.
Set Dual.adaptive to 1 only during independently identified TV-only audio
with settled bearings, then 2 before the command. Account for the two-frame
command queue. The host refuses adaptive requests when no microphone delay
differs by at least one sample between targets. An untrusted or changed
bearing, lost sync, end of turn or timeout should cause a return to zero
and reacquisition. The host verifies coefficients and PCM, but cannot know
whether the supplied bearing actually belongs to the user. The optional controller uses two calibrated bearings and a conservative acoustic test.
Validate this policy in the intended room before relying on it.

### Reproducible acoustic check

build/adaptive.csv uses the same 30 cm TV and 4.572 m speaker geometry as
the nearby-source sweep. Train for 4096 samples (256 ms) on a repeated
15-tone synthetic TV signal. Evaluate frozen weights on different frequency
bins using separate speech-direction and TV-direction test signals. Compare
with quarter-gain fixed subtraction and a steered speaker beam alone. The
reflection case adds one image per source at +105 degrees and 40% amplitude.
This tests spatial separation, not word accuracy. It excludes stereo TVs,
real room responses, clipping of simultaneous sources and detection errors.

## Tuned AD01 startup and adaptation

Earlier measurements above describe the original integration. The adaptive
variant now runs startup.py in the isolated build directory to modify the
configuration RAM controller. It repeats the first word during a 1023-clock
startup interval and writes all 13 defaults in address order. Bus requests
wait for initialization. The controller explicitly starts the configuration
output update cycle even if external reset never pulses. Reads of words 0 through 5
return the design parameters directly. Writes to these words are ignored.
Words 6 through 12 stay configurable. Addresses above 12 retain upstream
behavior. Both SPI chip selects have weak pull-ups for undriven masters.

Run `make startup-test` to exercise cold boot without reset and three
reset cases with deliberately corrupted register contents. Run
`make adaptive-system adaptive-host` and
`make pdm VARIANT=adaptive SIM_FLAGS="-DTEST_DUAL -DTEST_ADAPTIVE"`
for the integrated signal path and software reference.

The adaptive update now substitutes a one-count step toward zero for a
gradient step when a coefficient is near its limit. This applies only on
eligible learning samples. The threshold is (56 + phase)/64 times the
original bound. Phase is the three low sample-index bits in reverse order.
This spreads the correction across each eight samples without changing
the multiplier scale, frozen calculation, ABI or number of DSP blocks.
The absolute safety bounds remain 256, 384, 256. In frozen mode the weights
do not decay.

`make tuning-test` writes build/tuning.csv comparing the old and new rules
on the same 24 modeled cases (four supported angles, three bearing errors,
with and without a reflection). Each case has 4096 learning samples.
The old rule spent 78,203 of 98,304 samples at one or more bounds, the new
one zero. The tradeoff is lower cancellation with slightly less target
attenuation. For a 90-degree direct path with no bearing error the modeled
ratio improvement changed from 6.93 to 5.85 dB and target attenuation
from 1.88 to 1.74 dB. These are isolated signal tests, not wake accuracy.

Run `full/flow adaptive` with ISE 14.7 on PATH. Check TS_dcm_clkfx at
6.667 ns in timing.twr. To try another placement, run `full/route BUILD_DIR 3`
using the directory printed by full/flow after translation succeeds.
See [bench results](../docs/validation.md) for the tested placement.
