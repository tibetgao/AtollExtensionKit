# Codex Dashboard for Atoll

A macOS companion publishes a **Codex** tab to Atoll. It shows remaining quota and reset times, recent sessions, and updates for active tasks. Expand a history row to read its preview and timestamps. The quota strip opens the usage page. A question option copies an answer and opens its Codex task so you can review and submit it.

## Requirements

Use an official Atoll release with third-party notch experiences, extension tabs, the local RPC server and interactive extension web content enabled. Atoll 3.1.0 pins the same SDK revision as this project. Live data requires a local Codex CLI signed in to the account you want displayed. The standalone Swift package targets macOS 13 or later; the host has its own system requirements. The prebuilt archive targets Apple Silicon. Intel Macs can build the companion from source with Xcode’s Swift toolchain.

## Install or update

Extract the Apple Silicon ZIP. From its top-level directory run:

```sh
zsh ./install-background-companion.sh
```

From a source checkout, run `zsh Scripts/install-background-companion.sh`. The installer loads the companion as a per-user LaunchAgent and refreshes quota every 60 seconds. Running the installer again updates the same service. The release binary is ad-hoc signed. Source builds are available for users who require a locally built binary.

Open Atoll and approve the `com.tibetgao.CodexQuotaAtoll` extension. Select its **Codex** tab in the notch selector. The tab ID is `codex-dashboard`. The local WebSocket connection uses port 9020; the interactive view uses port 9031. Run one companion at a time per Mac. A successful launchd bootstrap verifies job registration. Check that the tab itself can load and display both windows when your account provides them.

To verify the installed host, LaunchAgent and extension registration from the same GUI account, see the [running companion check](RUNNING-COMPANION-CHECK.md).

Run the matching uninstall script from the extracted archive or `Scripts/` to stop the service and move the LaunchAgent plist to Trash. The binary, cached dashboard and preferences remain available for a subsequent install.

## Try synthetic data

Use a spare macOS account or test system with Atoll running and ports 9020/9031 available to the host and this companion. The fixture uses the same extension identity as normal operation. Start it in the foreground, authorize it in Atoll, then select its tab. Stop it with Control-C before starting the other fixture.

```sh
./codex-quota-atoll --fixture empty
./codex-quota-atoll --fixture populated
```

In a checkout, prefix the arguments with `swift run codex-quota-atoll`. The empty fixture shows **QUOTA UNAVAILABLE** and an empty session list. The populated fixture shows 75% and 20% remaining plus 15 synthetic history sessions. Both fixtures construct their snapshots in memory. They skip the Codex client, session monitoring, cache and preference store, and disable navigation, clipboard and settings actions. Atoll handles its own authorization and tab registration. Keep the companion running to exercise scrolling, close/reopen and switching across tabs.

## Live data

`swift run codex-quota-atoll` starts a foreground session using the normal five-minute quota refresh interval. `--interval 60` changes it; `--once` publishes one snapshot and exits. The interactive bridge is available while the process runs. Codex owns login. The companion queries the local app-server for rate limits and the thread index, then reads local session events for the displayed task details. It caches the latest successful live snapshot inside the current user’s Application Support directory. Dashboard content and logs can contain private work information.

The rate-limit API reports **used** percentage. The display calculates the remaining percentage and labels windows using their actual duration. Missing windows show an empty state. The compact strip sits above scrollable sessions. Atoll ultimately controls frame height, tab selection, hover gestures and WKWebView lifetime. The companion requests `.contentOnly` and retains its selector icon. Permissions and user settings determine whether the embedded content is interactive.

## Build and test

```sh
swift test
swift build -c release --disable-automatic-resolution
zsh Scripts/package-release.sh
```

Packaging creates an Apple Silicon installer ZIP, a source ZIP, and SHA256SUMS in `.build/dist`. The source distribution contains the plugin and the matching SDK source archive. Both manifests identify SDK commit `23d843ef1b715bb0c2b6debca8399ab9cee306d3`. Build and test from the directory containing Package.swift.

The host integration is documented in [Atoll #817](https://github.com/Ebullioscopic/Atoll/pull/817) and [AtollExtensionKit #18](https://github.com/Ebullioscopic/AtollExtensionKit/pull/18). See [release notes](RELEASE_NOTES.md) and the [license](LICENSE).
