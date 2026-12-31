# Contributing

Start with the [offline setup](README.md#start-with-the-simulator). Use a topic branch and run the following from the repository root before submitting changes.

```sh
make test adaptive-system programmer-test
git diff --check
```

- Keep upstream snapshots unchanged. Update the patch or preparation scripts and record the upstream revision, terms and dated changes in [NOTICE.md](NOTICE.md).
- For DSP changes, provide synthetic vectors, expected output and an error bound. For firmware changes, run `firmware/verify-build` with ESPHome 2026.9.1 and OpenSSL on PATH. It generates temporary test credentials and compiles without flashing.
- For programmer changes, add a simulated refusal or failure case. Hardware testing is optional. Never interrupt a real flash write to exercise a failure path.
- Describe what changed, the commands run and any untested assumptions. Distinguish simulation, synthesis, physical reloads and cold power cycles. Include board revision and tool versions for hardware results.
- Follow the [privacy instructions](SECURITY.md). Review staged changes with `git diff --cached`. Use the private reporting process for vulnerabilities.

Submit only code you have permission to contribute under the applicable [project and upstream licenses](NOTICE.md).
