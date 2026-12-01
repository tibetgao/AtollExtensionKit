# Codex Dashboard for Atoll 0.1.0-rc.4

On an Apple Silicon Mac running the official Atoll 3.1.0 release, download the macOS arm64 ZIP and SHA256SUMS. Check the ZIP against its SHA-256 entry before extracting it. Inside the extracted directory run:

```sh
./codex-quota-atoll --version
zsh ./install-background-companion.sh
```

The executable is ad-hoc signed and reports 0.1.0-rc.4. Its SHA-256 is `e48cb0c86bce5a985a4973c74ffe514fcbeae5097f8ba01df02005cde70b5c70`. Existing installations use the same per-user LaunchAgent and extension ID. To check an installation, follow RUNNING-COMPANION-CHECK.md in the ZIP.

This release adds independent collapsed-notch and menu bar quota displays, stale-reading expiry, parent/subtask cards, per-turn output speed, failure alerts and configurable previews. Local Codex handles answers and approvals. With synthetic data the same executable can display a populated, empty, or showcase dashboard. The stock host accepted the rc.4 tab during a synthetic fixture run and registered the quota activity. The static stylesheet loads from the companion on loopback to stay within the SDK’s 20,000-byte inline HTML limit. The source archive includes the matching public SDK at `23d843ef1b715bb0c2b6debca8399ab9cee306d3`. Source and installer were built and checked using Xcode 16.4. The plugin suite passed 32 tests including two real WebKit interaction tests and a descriptor contract test, and the SDK passed five tests.

[Plugin source and installation guide](https://github.com/tibetgao/AtollExtensionKit/tree/abbf9b8c1a8848ddd1e9359516f3faae9d2a4a3f/Samples/CodexQuotaAtoll) · [Official Atoll release](https://github.com/Ebullioscopic/Atoll/releases/tag/v3.1.0) · [Feature reference](https://vibeisland.app/changelog/)
