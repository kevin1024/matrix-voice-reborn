# Private bench packages

[Private binaries](../.github/workflows/binaries.yml) runs on relevant pushes to main and via **Actions → Private binaries → Run workflow** on main. Both jobs use GitHub-hosted Ubuntu 24.04. The workflows require a private repository and read-only source access. Neither board credentials nor access to a device are needed. They do not publish releases or program devices.

| Archive | Contents | Validation |
| --- | --- | --- |
| pi.tar.gz | Python CLI and three static ARM64 helpers for a Pi 4B running 64-bit Linux | Native programmer tests and an ARM64 simulated install and restore under QEMU |
| esp32.tar.gz | ESPHome factory and OTA images of the example with disposable credentials | ESPHome 2026.9.1 compile with two build workers |
| fpga.tar.gz | Separate SRAM and flash BIT files from the manual ISE workflow | Timing, BitGen and approved flash payload checks |

**Do not install the ESP32 test binaries.** The disposable credentials cannot connect to your installation. Build with your own ignored secrets using the [ESPHome instructions](../firmware/README.md). The package includes no real Wi-Fi settings or API key for your network.

## Inspect a package

Select a successful job's artifact named for its target and full commit. Extract the ZIP. For example, in a new directory containing the Pi archive, run

```sh
tar xzf pi.tar.gz
cd package-pi
cat COMMIT
sha256sum -c SHA256SUMS
python3 programmer/voice.py --help
```

Compare COMMIT with the reviewed workflow run. Each package includes the tracked source at that commit, license notices, tool version and file checksums. Checksums detect corruption and do not authenticate the publisher. Download within three days. Remove private artifacts and review logs before changing repository visibility.

The prebuilt Pi helpers replace the native compilation step only. Read the [Pi guide](../programmer/README.md) for dependencies, backup and recovery. The vendor bridge and original stock dump are separate inputs.

## FPGA builds

The [FPGA workflow](../.github/workflows/fpga.yml) runs manually on a disposable GitHub-hosted x64 Ubuntu VM. It requires no self-hosted runner. Review the main commit, including all workflow and build files, before running it. Restrict write access. Anyone who can modify workflows could attempt to extract repository secrets.

1. Select **Actions → Private FPGA bitstreams → Run workflow** on main and supply the full commit SHA. Keep preflight enabled to test disk space and build the Debian dependency container without accessing secrets.
2. For a full build, confirm your rights to install WebPACK on the hosted VM under the [ISE 14.7 terms](https://download.amd.com/docnav/documents/eula/end-user-license-agreement_14.7.pdf) and the bundled third-party terms. Store the applicable license file verbatim in the Actions secret `ISE_WEBPACK_LICENSE`.
3. Obtain a fresh signed **Full Installer for Linux** link from the [AMD download page](https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/legacy-ise/v2012_4---14_7.html). Set `ISE_AMD_URL` as an Actions secret. Never enter the URL in a workflow input. The link expires.
4. Dispatch the reviewed SHA again with preflight off and acceptance confirmed. Delete the URL secret after the run. The workflow checks the Linux archive digest before extraction, installs WebPACK in a network-isolated container and removes the temporary installation and license. It uploads only the project package. No vendor toolchain is cached.

The job removes unused Android, .NET, Haskell and CodeQL SDKs on its disposable VM. It stops if insufficient space remains. See [GitHub runner specifications](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).

For a local build in a clean checkout, source the licensed settings64.sh in Bash and run `ci/binaries fpga`. Alternatively set `ISE_RUN` to an absolute path to a trusted wrapper accepting `bash -ec SCRIPT` from the prepared build directory. A container wrapper must expose that directory as its working directory. Use a fresh checkout to prevent mixing results.

The build targets XC6SLX9-2FTG256, uses placement cost table 3, checks the 6.667 ns fabric constraint and requires zero reported timing errors. It emits JtagClk for SRAM and CClk for flash. The packaged programmer's approved flash digest must match before upload. A different placement may fail this check even when timing passes. Never substitute the SRAM file for flash. Review the [hardware limitations](validation.md), including the RAM initialization warning. A successful build does not qualify a new board.
