# Builds and releases

[Bench builds](../.github/workflows/binaries.yml) runs on relevant pushes to main and via **Actions → Bench builds → Run workflow** on main. Both jobs use GitHub-hosted Ubuntu 24.04. Bench builds have read-only source access. Only the Pi package is uploaded by this workflow. Neither board credentials nor access to a device are needed. They do not publish releases or program devices.

| Archive | Contents | Validation |
| --- | --- | --- |
| pi.tar.gz | Python CLI and three static ARM64 helpers for a Pi 4B running 64-bit Linux | Native programmer tests and an ARM64 simulated install and restore under QEMU |
| esp32.tar.gz | Compile-only ESPHome test with disposable credentials, discarded after CI | ESPHome 2026.9.1 compile with two build workers |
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

The **ise** environment requires maintainer approval for each job, including preflight. Store all ISE secrets in that environment. Pull requests run simulations with read-only permissions. Review the exact source, workflow and dependencies before approving a deployment. Never approve an untrusted ref or run a fork with these credentials.

The [FPGA workflow](../.github/workflows/fpga.yml) runs manually on a disposable GitHub-hosted x64 Ubuntu VM. It requires no self-hosted runner. Review the main commit, including all workflow and build files, before running it. Restrict write access. Anyone who can modify workflows could attempt to extract repository secrets.

1. Select **Actions → FPGA bitstreams → Run workflow** on main and supply the full commit SHA. Keep preflight enabled to test disk space and build the Debian dependency container without accessing secrets.
2. For a full build, confirm your rights to install WebPACK on the hosted VM under the [ISE 14.7 terms](https://download.amd.com/docnav/documents/eula/end-user-license-agreement_14.7.pdf) and the bundled third-party terms. Store the applicable license file verbatim in the ise environment secret `ISE_WEBPACK_LICENSE`.
3. Keep a separate, stable high-entropy passphrase in the ise environment secret `ISE_NEXT_KEY`. Generate it once for a new setup with `openssl rand -hex 32 | gh secret set --env ise ISE_NEXT_KEY`. Rotating it makes the old cache unreadable.
4. Dispatch the reviewed SHA with preflight off and acceptance confirmed. Enable `cache_only` to seed or verify the installer without installing WebPACK or building bitstreams. Leave it off for a full build.

### Encrypted installer cache

Only the GnuPG AES-256 ciphertext of the Linux installer enters the [Actions cache](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching). The protected workflow checks the decrypted tar against the pinned SHA-256 before saving or extracting it. The passphrase, license, extracted files and installation stay out of the cache. Temporary runner files are removed after the job.

- **Cache hit** — no download link or transfer is needed. The job verifies the installer again and performs a fresh installation for a full build.
- **Cache miss** — obtain a fresh signed **Full Installer for Linux** URL from [AMD](https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/legacy-ise/v2012_4---14_7.html). Set `ISE_AMD_URL` as an ise environment secret and remove it after the run. An authorized one-time encrypted transfer can instead supply `ISE_TRANSFER_LINKS` as base64-encoded newline-terminated signed part URLs in order. Remove temporary links and storage after verifying the cache. Never enter sensitive URLs or keys in workflow inputs.
- **Verification failure** — stop and check the key and archive. Delete a bad entry from Actions → Caches before reseeding. Never bypass the digest check.

The encrypted archive occupies about 6.1 GiB. GitHub can evict it under storage pressure or after seven days without access. Check `gh cache list` for the current entry. Treat cached ciphertext as publicly readable. Never store plaintext installers, licenses or encryption keys in a cache. Only retain the encrypted installer where your license permits.

The job removes unused Android, .NET, Haskell and CodeQL SDKs on its disposable VM. It stops if insufficient space remains. See [GitHub runner specifications](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).

For a local build in a clean checkout, source the licensed settings64.sh in Bash and run `ci/binaries fpga`. Alternatively set `ISE_RUN` to an absolute path to a trusted wrapper accepting `bash -ec SCRIPT` from the prepared build directory. A container wrapper must expose that directory as its working directory. Use a fresh checkout to prevent mixing results.

The build targets XC6SLX9-2FTG256, uses placement cost table 3, checks the 6.667 ns fabric constraint and requires zero reported timing errors. It emits JtagClk for SRAM and CClk for flash. The packaged programmer's approved flash digest must match before upload. A different placement may fail this check even when timing passes. Never substitute the SRAM file for flash. Review the [hardware limitations](validation.md), including the RAM initialization warning. A successful build does not qualify a new board.

## Version tags

The [release workflow](../.github/workflows/release.yml) runs only for new version tags pushed to the upstream repository. Push a tag on a reviewed main commit only if authorized to run the licensed WebPACK installation. The maintainer must review the tag and applicable license terms before approving the ise deployment. A separate release approval gates publication. Restrict tag creation to trusted maintainers.

- `v0.1.0-alpha`, `v0.1.0-beta.2` and `v0.1.0-rc.1` produce prereleases.
- `v0.1.0` produces a stable release. Use this form only when ready.
- From a clean, updated main checkout, use `git tag -a v0.1.0-alpha.2 -m "Second alpha"` and `git push origin v0.1.0-alpha.2` with a new version.

The job runs simulations, rebuilds the Pi package and both FPGA images on GitHub-hosted runners, checks the package commits and checksums, and verifies the approved flash payload. Only the final publish job has write permission. It attaches the two BIT files, Pi archive, installation guide, timing summary and SHA256SUMS. ESP32 test binaries are excluded.

If the ISE cache has expired, seed it using the manual workflow before tagging. For a failed build, resolve missing inputs and rerun the failed jobs. Never move a published tag. Review partial drafts before retrying publication. Releases persist after Actions artifacts expire. Review all releases and private assets before switching visibility.
