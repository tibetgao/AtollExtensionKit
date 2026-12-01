# 0.1.0-rc.4

Fixes dashboard registration on stock Atoll 3.1.0. With default display settings, rc.3 generated 22,984 bytes of inline HTML. The pinned SDK accepts up to 20,000 UTF-8 bytes, so the host rejected the tab with RPC error `-32004` and the message `Missing mandatory fields`. The same measurement for rc.2 was 18,832 bytes. The limit applies to the HTML string inside the descriptor. [SDK HTML validation](https://github.com/Ebullioscopic/AtollExtensionKit/blob/23d843ef1b715bb0c2b6debca8399ab9cee306d3/Sources/AtollExtensionKit/Models/AtollLockScreenWidgetDescriptor.swift#L494-L496) · [Atoll 3.1.0 descriptor validation](https://github.com/Ebullioscopic/Atoll/blob/v3.1.0/DynamicIsland/managers/Extensions/ExtensionDescriptorValidator.swift#L52-L54)

The dashboard uses a smaller registration descriptor and loads its static assets through the companion’s existing loopback bridge. Install rc.4 with the regular per-user installer to obtain the quota displays, session cards and alerts introduced in rc.3. The read-only probe checks for an rc.4 executable and a matching version in the host receipt. [Running companion check](RUNNING-COMPANION-CHECK.md)

# 0.1.0-rc.3

This candidate exceeded the HTML limit in the official host and could not register its dashboard. Use rc.4 to access the following changes.

- Show remaining Codex quota in the collapsed notch or the macOS menu bar. Enable either display independently in the Codex tab. At 20% remaining or lower, the indicators select the tightest window.
- Hide expired quota windows and withhold readings after repeated refresh failures or ten minutes without a successful refresh. Existing session history stays readable.
- Show parent and child tasks, model, reasoning level and estimated per-turn output speed when Codex supplies enough data. Older app-servers can fall back to their supported thread list. History remains compatible with earlier dashboard caches.
- Distinguish failed, cancelled and completed turns. Choose whether to preview approval and question alerts and whether new failures play a sound. Submit approval decisions in the originating Codex session. Terminal and SSH approval synchronization described in Vibe Island v1.0.57 belongs to Vibe Island. [Official changelog](https://vibeisland.app/changelog/)
- Try `--fixture showcase` for task relationships and outcomes or `--fixture populated --fixture-option collapsedUsage` for the compact quota display. Fixture display switches last for the foreground run. The normal installer retains the existing extension ID, background service and preferences.
- The external tab now includes its companion version in Atoll’s registration metadata. The read-only probe compares that version with the verified running executable. [Running companion check](RUNNING-COMPANION-CHECK.md)

# 0.1.0-rc.2

The installed rc.1 companion could crash when the Codex app-server closed its output while its process was still running. The client now handles that close as a transport failure, waits to read the exit status until the process has exited, and can start a fresh connection on the next request. If an explicitly configured Codex executable cannot run, the client reports the error to the caller.

If the first live refresh fails and there is no local cache, the background service still publishes its tab. It shows QUOTA UNAVAILABLE and WAITING FOR SYNC until a refresh succeeds. The service keeps retrying on its normal interval and saves the first successful response. With an existing cache, the last successful timestamp and dashboard stay available. A foreground `--once` run with no data still reports the error and exits.

Regression tests use local synthetic processes for early exit, a closed output stream followed by reconnection, and an unavailable explicit executable. The extension identity, SDK revision, host requirements and installation method carry forward from rc.1.

# 0.1.0-rc.1

Standalone release candidate derived from the local dashboard and the public 0.1.0-preview.1. The package pins the official AtollExtensionKit revision used by Atoll 3.1.0. The original extension identity, selector icon, expandable history, per-user service and preference keys carry forward.

- Try `--fixture empty` or `--fixture populated` to inspect the normal tab without account data.
- A compact empty state appears when quota windows are unavailable.
- The bridge checks the ephemeral per-run token, loopback host and web origin. Fixture mode serves read-only dashboard and session data.
- The prebuilt installer updates the per-user service. Each source archive includes the matching SDK source.
- Atoll 3.1.0 controls scroll handoff for content-only tabs. Without DOM overflow, the host can still reserve the wheel gesture over that tab. On reopening a web view, its transient page state can reset.

# Codex Dashboard for Atoll 0.1.0-preview.1

First public preview of the independent Codex companion for Atoll.

- Account quota remaining and reset times.
- Active tasks, recent completion details and paginated history.
- One expanded history item, clipped preview text and a 0.5-second expansion.
- Relative last-activity time in rows and exact local time in details.
- Loopback-only, per-process-token-protected navigation bridge.
- Optional per-user background service with uninstall instructions.

## Install

Download the source archive and open `Samples/CodexQuotaAtoll/README.md`.
With Xcode's Swift toolchain installed, enter `Samples/CodexQuotaAtoll` and run
`swift run codex-quota-atoll`. Atoll must be running with its RPC server enabled;
approve the companion in Atoll and allow interactive extension web content.
For login startup, run `zsh Scripts/install-background-companion.sh`.

An Apple Silicon archive, when attached, includes `codex-quota-atoll` and a
`source` directory containing the complete matching source, LGPL-3.0 license
and build scripts. Run `./codex-quota-atoll --interval 60` for foreground use.
The binary has no Developer ID signature or notarization. Building from the
included source is supported; Intel users must build from source.

## Compatibility and limitations

Use the official Atoll application. This release neither bundles nor modifies
the host. On existing official hosts the extension header remains visible and
scrolling can trigger Atoll's close/blur gesture. Header-free layout and scoped
scroll protection depend on upstream host support, not just installing this
companion. SDK proposal: https://github.com/Ebullioscopic/AtollExtensionKit/pull/18.
Host proposal (dependent draft): https://github.com/Ebullioscopic/Atoll/pull/817.

Question buttons copy an answer and open Codex; they do not submit it. Task
details depend on Codex's local event format and may change with Codex updates.
This preview is not an official Atoll/OpenAI release or an endorsed integration.
