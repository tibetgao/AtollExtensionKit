# Codex Dashboard for Atoll

This independent macOS companion publishes a **Codex** tab to Atoll. Release candidate `0.1.0-rc.4` shows remaining quota, active tasks, recent failures and session history. Expand a history row to see its preview and exact local time. Select the quota strip to open the account usage page.

## Requirements

Use official Atoll 3.1.0 with third-party notch experiences, extension tabs, its local RPC server and interactive extension web content enabled. Live data requires a local Codex CLI signed in to the account you want displayed. The standalone package targets macOS 13 and later. Check the host's own system requirements. The prebuilt archive targets Apple Silicon. Intel users can build from source with Xcode’s Swift toolchain. [Official Atoll 3.1.0 release](https://github.com/Ebullioscopic/Atoll/releases/tag/v3.1.0)

## Install or update

Extract the Apple Silicon ZIP and run the installer from its top-level directory.

```sh
zsh ./install-background-companion.sh
```

From a source checkout, run `zsh Scripts/install-background-companion.sh`. The installer loads the companion as a per-user LaunchAgent and refreshes quota every 60 seconds. Running the installer again updates the same service. The release binary is ad-hoc signed. Source builds are available for users who require a locally built binary.

Open Atoll and approve the `com.tibetgao.CodexQuotaAtoll` extension. Select its **Codex** tab in the notch selector. The tab ID is `codex-dashboard`. Atoll listens on loopback port 9020 for extension RPC. The companion serves the interactive tab on loopback port 9031. Run one companion at a time per Mac. A successful launchd bootstrap verifies job registration. Check that the tab itself can load and display both windows when your account provides them.

Check the installed host, LaunchAgent and version recorded by Atoll from the same GUI account. [Running companion check](RUNNING-COMPANION-CHECK.md)

Run the matching uninstall script from the extracted archive or `Scripts/` to stop the service and move the LaunchAgent plist to Trash. The binary, cached dashboard and preferences remain available for a subsequent install.

Upgrading from rc.3 also fixes a missing tab on stock Atoll 3.1.0. That candidate’s embedded dashboard exceeded the host’s 20,000-byte HTML limit. Run the rc.4 installer, then check for a receipt with `descriptorCompanionVersion` equal to `0.1.0-rc.4`. [Running companion check](RUNNING-COMPANION-CHECK.md)

## Display and task controls

Open the display controls in the Codex tab to enable quota on the collapsed notch, the macOS menu bar, or both. Both switches start off. At 20% or less, the indicators show the window with the least quota left. A reported limit takes priority. When quota becomes unavailable the menu shows a dash and the collapsed reading disappears. Task alerts take precedence on the notch.

Session cards show the task name, parent or subtask, agent, model and reasoning level when Codex supplies them. The output speed switch controls the current turn's estimated tokens per second when enough usage samples are available. Failed and cancelled turns have distinct states. A recent failure can trigger a warning and an optional sound. The preview setting controls Atoll sneak peeks for both approvals and questions.

Use **Review in Codex** to open the thread. For a question, choose **Open in Codex to answer**, or select a suggested option to copy its text and open the conversation. Submit the answer or approval in the Codex session that owns it. This release supports local Codex monitoring and thread links. Native two-way approval for terminal and SSH sessions is a separate Vibe Island feature that its v1.0.57 release specifies for Codex 0.159 or later. The same release directs desktop questions back to Codex. [Vibe Island changelog](https://vibeisland.app/changelog/)

## Try synthetic data

Use a spare macOS account or test system with Atoll running and ports 9020/9031 available to the host and this companion. The fixture uses the same extension identity as normal operation. Start it in the foreground, authorize it in Atoll, then select its tab. Stop it with Control-C before starting another fixture.

```sh
./codex-quota-atoll --fixture empty
./codex-quota-atoll --fixture populated
./codex-quota-atoll --fixture showcase --fixture-option menuBarUsage
```

In a checkout, use `swift run codex-quota-atoll` with the same arguments.

| Fixture | What to look for |
| --- | --- |
| `empty` | **QUOTA UNAVAILABLE** and an empty session list |
| `populated` | 75% and 20% remaining, plus 15 synthetic sessions for scrolling and pagination |
| `showcase` | **Review release** with its child **Check installation**, an 18.5 tok/s sample, and separate entries for **Package build failed**, **Cancelled experiment** and **Verified release** |

Each fixture constructs its snapshot in memory. Display switches work for this run only. The fixtures skip account and session data, saved preferences and cache files, and disable external navigation and clipboard actions. Atoll manages its own extension authorization and registration. Keep the companion running while you check the tab, switch to another one or reopen the notch.

## Live data

`swift run codex-quota-atoll` starts a foreground session using the normal five-minute quota refresh interval. Use `--interval 60` for a one-minute interval or `--once` to publish one snapshot and exit. The interactive bridge is available while the process runs. Codex owns login. The companion queries the local app-server for rate limits and the thread index, then reads local session events for the displayed task details. It caches the latest successful live snapshot inside the current user’s Application Support directory. Dashboard content and logs can contain private work information.

The rate-limit API reports **used** percentage. The companion shows the percentage remaining and labels windows by duration when available. It drops a window at its reported reset time. After two consecutive quota refresh failures, or ten minutes since the last success, it hides quota figures and keeps the session history. A successful refresh restores the available windows. The compact strip sits above scrollable sessions. Atoll ultimately controls frame height, tab selection, hover gestures and WKWebView lifetime. The companion requests `.contentOnly` and retains its selector icon. Permissions and user settings determine whether the embedded content is interactive.

## Build and test

```sh
swift test
swift build -c release --disable-automatic-resolution
zsh Scripts/package-release.sh
```

Packaging creates an Apple Silicon installer ZIP, a source ZIP, and SHA256SUMS in `.build/dist`. The source distribution contains the plugin and the matching SDK source archive. Both manifests identify SDK commit `23d843ef1b715bb0c2b6debca8399ab9cee306d3`. Build and test from the directory containing Package.swift.

The host integration is documented in [Atoll #817](https://github.com/Ebullioscopic/Atoll/pull/817) and [AtollExtensionKit #18](https://github.com/Ebullioscopic/AtollExtensionKit/pull/18). See [release notes](RELEASE_NOTES.md) and the [license](LICENSE).
