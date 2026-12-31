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

## Physical FPGA round trip

On 2026-12-31, a Raspberry Pi 4B ran the [programmer](../programmer/README.md) from commit `516cc83` on one MATRIX Voice ESP32. All ten offline tests passed on the Pi first. The board started with the AD01 image installed. We used a stock backup imported from two matching flash reads and left the ESP32 firmware unchanged.

| Operation | FPGA version | Configuration reloads | Hardware frames | Software frames | Drops | Skipped direction updates |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Restore stock | `0001000b` | 2 passed | 0 | 479 | 0 | 34 |
| Reinstall AD01 | `0001000a` | 2 passed | 472 | 8 | 2 | 35 |

Both operations replaced six 64 KiB blocks and verified all 8,388,608 bytes against the intended image. Before reinstalling AD01, the installer independently matched the entire flash to the stock backup. Both custom reloads returned BF01, DB01 and AD01 with advancing frame counters.

The table shows cumulative counters at the end of each 16-second observation. With FPGA preference enabled throughout, ESPHome selected software on stock and switched back to hardware automatically on AD01. The first AD01 report already showed eight software frames and two drops. Both counts stayed flat as hardware frames rose from 24 to 472.

This run exercised explicit restore and install. It did not exercise the packaged backup command, a cold power cycle or recovery after an interrupted physical write. Automatic rollback after write or boot failure has passed in simulation only.

## Reliability and open questions

An earlier idle test measured 49 fallback events and 26 dropped frames in 43,615 seconds, with no resets. Three later incidents showed the ESP32 starting a read 19.8–23.0 ms after an interrupt. The combined wait and transfer exceeded one 31.9 ms frame period. A change now wakes the ESPHome loop directly from the interrupt. A short trial saw no further fallback across 21,186 post-startup hardware frames. Startup drops remain possible. This sample is too short to establish long-term reliability.

A subsequent idle run with the interrupt change recorded one fallback, three software frames and one drop in 11,163 seconds before the planned round trip. Monitoring restarted afterward. The two segments are separate, and the startup counts above are excluded from the resumed run's deltas.

The optional TV suppressor uses spatial estimates and requires separate source and listener bearings. It has no direct playback feed. Reflections, simultaneous speech and sources on the same bearing can defeat it. It stays disabled in the example.
