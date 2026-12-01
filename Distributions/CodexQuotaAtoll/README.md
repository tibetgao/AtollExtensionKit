# Codex Dashboard for Atoll 0.1.0-rc.3

On an Apple Silicon Mac running the official Atoll 3.1.0 release, download the macOS arm64 ZIP and SHA256SUMS. Check the ZIP against its SHA-256 entry before extracting it. Inside the extracted directory run:

```sh
./codex-quota-atoll --version
zsh ./install-background-companion.sh
```

The executable is ad-hoc signed and reports 0.1.0-rc.3. Its SHA-256 is `e97a87d9439e966e333226fa1ac14c8fb0430af6c0b4a4699d3713060571123f`. Existing installations use the same per-user LaunchAgent and extension ID. To check an installation, follow RUNNING-COMPANION-CHECK.md in the ZIP.

This release adds independent collapsed-notch and menu bar quota displays, stale-reading expiry, parent/subtask cards, per-turn output speed, failure alerts and configurable previews. Local Codex handles answers and approvals. With synthetic data the same executable can display a populated, empty, or showcase dashboard. The source archive includes the matching public SDK at `23d843ef1b715bb0c2b6debca8399ab9cee306d3`. Source and installer were built and checked using Xcode 16.4. The plugin suite passed 31 tests including two real WebKit tests, and the SDK passed five tests.

[Plugin source and installation guide](https://github.com/tibetgao/AtollExtensionKit/tree/ffedc0822dc05e37c23ab64020d1c618532afcef/Samples/CodexQuotaAtoll) · [Official Atoll release](https://github.com/Ebullioscopic/Atoll/releases/tag/v3.1.0) · [Feature reference](https://vibeisland.app/changelog/)
