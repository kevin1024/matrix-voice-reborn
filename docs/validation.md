# What has been measured

## Simulation

| Check | Result from the development build |
| --- | --- |
| Fixed-point model vs RTL | 7,168 matching samples |
| RTL vs host floating-point delay and sum | 2 PCM counts peak difference, 0.4935 RMS |
| Adaptive mixer | 8,192 matching outputs, indices and coefficient triples |
| Host selection | 5,632 checked samples across frame-counter wrap, plus fallback and recovery |
| System integration | Four frames of 512 mono samples across the two SPI ports |

All input vectors are synthetic. The host comparison compiles the baseline function from the pinned firmware snapshot. It does not reproduce ESP32 scheduling or prove a recognition improvement.

## One MATRIX Voice ESP32 board

A tuned AD01 placement met the 150 MHz fabric constraint with 0.033 ns setup slack in ISE 14.7. It used 3,302 of 5,720 slice LUTs, 1,076 of 1,430 slices and six of sixteen DSP blocks. Other placements missed timing. A RAM initialization warning remains. The adaptive design writes defaults explicitly and reads ID and clock parameters from constants.

Three temporary loads passed startup checks and 11,328 total sample comparisons. A flash-boot variant passed full readback and two configuration reloads. These tests used a development configuration. The simplified example in this repository has been compile-tested only.

## Reliability and open questions

An earlier idle test measured 49 fallback events and 26 dropped frames in 43,615 seconds, with no resets. Three later incidents showed the ESP32 starting a read 19.8–23.0 ms after an interrupt. The combined wait and transfer exceeded one 31.9 ms frame period. A change now wakes the ESPHome loop directly from the interrupt. A short trial saw no further fallback across 21,186 post-startup hardware frames. Startup drops remain possible. This sample is too short to establish long-term reliability.

The optional TV suppressor uses spatial estimates and requires separate source and listener bearings. It has no direct playback feed. Reflections, simultaneous speech and sources on the same bearing can defeat it. It stays disabled in the example.
