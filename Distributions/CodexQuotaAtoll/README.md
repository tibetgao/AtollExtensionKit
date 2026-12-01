# Codex Dashboard for Atoll 0.1.0-rc.2

Use `CodexQuotaAtoll-0.1.0-rc.2-macos-arm64.zip` for an Apple Silicon Mac. Verify both downloads with `shasum -a 256 -c SHA256SUMS` from this directory. Extract the installer ZIP, then run `zsh ./install-background-companion.sh` inside its top-level directory. In the same directory, `./codex-quota-atoll --version` reports `0.1.0-rc.2`.

`CodexQuotaAtoll-0.1.0-rc.2-source.zip` contains the same plugin source, scripts and tests included with the installer. The vendor directory includes the corresponding public SDK source at commit `23d843ef1b715bb0c2b6debca8399ab9cee306d3`. Full installation instructions, fixture commands and the rc.2 change history are in the enclosed README and release notes.

The arm64 binary uses an ad-hoc signature. The release was built with Xcode 16.4. All 15 Swift package tests passed, including synthetic app-server termination, reconnection and first-refresh failure coverage.
