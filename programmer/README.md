# MATRIX Voice ESP32 FPGA programmer

Experimental, for a dedicated Raspberry Pi 4B and a matching stock board only. The packaged CLI [restored stock and reinstalled the approved custom image](../docs/validation.md#physical-fpga-round-trip) on one spare using an imported backup. Automatic rollback after a failed write has only been tested in simulation. Validate on a spare before considering production use. A power loss can leave the FPGA unable to boot.

## Test without hardware

From the repository root, use Python 3.10+, GNU Make and a C compiler on Linux.

```sh
make programmer-test
python3 programmer/voice.py inspect /path/to/voice-flash.bit
```

The tests use synthetic data and file-backed NOR with the same reverse block update loop as the device. They mock the hardware checks. The optional inspect command parses a Xilinx BIT, checks the part and length, and checks the SHA-256 of the physical 8 MiB image. BIT timestamps may differ. There is no override for an unknown payload.

| Required input | SHA-256 |
| --- | --- |
| Stock raw flash | `dc3cd1455cc16d086e75e197ad785f2b700d92b4213f3d87ce0a11b2ee98d232` |
| Custom flash, raw 341160-byte CCLK payload padded with FF to 8 MiB | `73f6df737a1dd11f8d0a4b780565c98ee5bb858d1e3cfbda4a0b82537a406015` |
| [MATRIX v0.4.17 bridge](https://github.com/matrix-io/matrix-creator-init/blob/v0.4.17/blob/bscan_spi_s6lx9_ftg256.bit), whole BIT file | `1da8e1a063b494e942447894da53a35986e3c52b948ddbc39483e169f25ed51a` |

Obtain the files separately. Only the previously bench-tested custom payload is accepted. A new ISE placement may produce a different hash. Qualifying another build requires timing review, SRAM testing, a separate CCLK flash build and bench validation. Never use the JTAG startup image for flash.

## Prepare a dedicated Pi

- Power down before attaching the board. Use stable dedicated power. Stop UART monitors, serial consoles, MATRIX init services and other GPIO users. Check that JTAG lines are free inputs with pull-downs. The advisory lock coordinates instances of this utility only.
- Use the Pi 4B BCM2711 GPIO mapping. JTAG uses BCM 23/22/27/17 for TDI/TDO/TCK/TMS, FPGA reload uses 26, SPI uses 8–11 and ESP32 boot/reset use 24/25. The primary UART must be ttyAMA0. Other Pi models and wiring are unsupported.
- Provide pinctrl, vcgencmd, gpiodetect, fuser, esptool.py (v4 interface) and openFPGALoader with libgpiod support on PATH. Check access to gpiochip0, gpiomem and serial0. Run `make programmer` on the Pi. Use the Python entry point only. The internal helpers depend on its checks.
- Allow at least 64 MiB of temporary space and keep backups outside Git. Run locally with uninterrupted power. Even identify resets the ESP32. No command programs ESP32 flash. During hardware operations the CLI ignores interrupt, hangup and termination signals to reduce the risk of partial writes.

## Back up first

Run from the repository root in Bash. Check the printed ROM MAC against the intended board before setting DEVICE. Use a new backup directory.

```bash
voice=(python3 programmer/voice.py)
"${voice[@]}" identify
DEVICE='replace-with-verified-mac'
BACKUP="$HOME/voice-stock-$DEVICE"
BRIDGE="$HOME/bscan_spi_s6lx9_ftg256.bit"
board=(--device "$DEVICE" --backup "$BACKUP" --bridge "$BRIDGE")
"${voice[@]}" backup "${board[@]}"
```

The bridge runs from SRAM. Backup requires stock version 0001000b, reads the entire flash twice with different chunk sizes, reloads stock twice, and checks both reads against the stock digest. Copy flash.bin and manifest.json together to a second safe location before proceeding. Keep the MAC private.

For legacy dumps only, the offline command below accepts a directory containing first.bin and second.bin. Both must match the known stock hash. Associate the board manually using the original bench record. The bytes alone cannot identify the board.

```bash
"${voice[@]}" import-backup --device "$DEVICE" --backup "$BACKUP" /path/to/dumps
```

## Install or recover

Install requires the live stock version and an exact full flash match to the backup. It refuses an already modified board.

```bash
"${voice[@]}" install "${board[@]}" --image "$HOME/voice-flash.bit" --write
```

Both write modes check the ROM MAC, XC6SLX9 ID and MX25L JEDEC response c2 20 17 c2. They check the untouched tail, replace differing 64 KiB blocks from block 5 down to 0, verify erased bytes and programmed blocks, and compare the full 8 MiB. Two GPIO26 configuration reloads must pass. Custom boot checks BF01, DB01, AD01, status and frame progress. Reloads do not test a cold power cycle.

A failed install after the write marker triggers a stock recovery attempt with a fresh power check and bridge load. The install still exits with failure. If power was lost, recovery failed or the process stopped, stabilize the Pi first. Recheck the board identity and use the saved backup and bridge. Restore can overwrite **any** contents within the first six blocks if the rest matches stock. It needs no running FPGA design, custom image or marker.

```bash
"${voice[@]}" restore "${board[@]}" --write
```

Require full verification and two stock boots. If the flash tail, chip identity or backup fails verification, stop and investigate. Preserve the dumps. Do not chip erase. Check the ESP32 application separately after release. This utility does not change ESPHome settings.
