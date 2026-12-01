# Superseded by 0.1.0-rc.2

Use [0.1.0-rc.2](https://github.com/tibetgao/AtollExtensionKit/tree/fab5d7a2875bf60a7cd4a4d9989700bfb9def2b2/Distributions/CodexQuotaAtoll) for Atoll 3.1.0. It fixes an rc.1 crash when the Codex app-server closes its output and supports the first launch with unavailable quota.

# Codex Dashboard for Atoll 0.1.0-rc.1

This Apple Silicon build adds an external Codex tab to Atoll. The installer and matching source are in the macOS ZIP. The source ZIP also supports an Intel build with the Swift toolchain.

1. Download the macOS ZIP and SHA256SUMS. In the download directory, verify the macOS entry with `shasum -a 256 CodexQuotaAtoll-0.1.0-rc.1-macos-arm64.zip` and compare it to SHA256SUMS.
2. Extract the macOS ZIP. With Atoll open, run `./codex-quota-atoll --fixture populated` inside the extracted directory to try an example dashboard. Quit the foreground sample with Control-C before starting another companion.
3. For a signed-in local Codex account, run `zsh ./install-background-companion.sh` to install the background service. Use the adjacent uninstall script to remove the login service.

The executable is ad-hoc signed. The archives, source and installation instructions are offered by the companion author. [Exact source for this build](https://github.com/tibetgao/AtollExtensionKit/tree/5c2dfc4f74c390e4b6a1e482914e3ff48ee097f0/Samples/CodexQuotaAtoll).
