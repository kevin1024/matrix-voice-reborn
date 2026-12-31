# Security and privacy

This is experimental hardware software. Security fixes target the current main branch. There are no maintained binary releases.

## Report a problem privately

Use **Security → Report a vulnerability** if GitHub offers it for this repository. Otherwise use the maintainer's public contact on [GitHub](https://github.com/kevin1024). If neither route is available, open an issue asking for a private contact without disclosing details. Include the commit, affected component, board revision and a minimal synthetic reproducer. Keep sensitive details out of public issues, pull requests and CI logs.

## Protect the bench

- Run reviewed code on a dedicated Pi with trusted local tools and a trusted PATH. Use an unprivileged account with device access. GPIO control resets attached hardware. Stop other serial and GPIO users.
- Protect the original stock backup and its manifest outside the checkout. The manifest contains a device identifier. Hash checks identify approved bytes. The MAC check helps catch board mix-ups and is not authentication.
- Use a distinct ESPHome API encryption key for each node. Keep network credentials in a local secrets.yaml. The example continuously processes microphone samples for direction estimation. Starting Assist sends audio to the configured pipeline.
- Share synthetic inputs and aggregate counters. Exclude recordings, raw logs, IP and MAC addresses, hostnames, dumps, license files for proprietary tools and real credentials. If a credential escapes, revoke or rotate it first.

## Before publishing a branch or release

Check all refs, commit identities, GitHub Actions logs, artifacts and releases. Run these commands with Gitleaks v8.24.3 from the repository root. Use a full clone and review every finding privately.

```sh
git fetch --all --tags
gitleaks git --redact=100 --log-opts=--all .
git ls-files
git log --all --format='%an <%ae> %cn <%ce>' | sort -u
```

Download workflow logs into a private temporary directory outside Git. Run `gitleaks dir --redact=100 /path/to/logs` and review for device identifiers and household details separately. A clean scan can miss sensitive data. Ignore rules do not remove previously committed files.

## Maintainer approvals

Review the exact commit and workflow files before approving an **ise** job. That environment holds the WebPACK license and installer decryption key. The cache contains ciphertext that contributors may be able to read. Never cache unencrypted installers, secrets or license files.

The **release** environment controls the final upload to GitHub Releases. Verify the tag and inspect the staged files and checksums before approving. Reject unexpected approvals. Pull requests must not request either environment.
