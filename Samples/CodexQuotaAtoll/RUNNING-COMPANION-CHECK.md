# Checking an already-running companion on macOS

Use a Terminal in the same signed-in GUI account as Atoll. The probe requires Swift from Xcode or the Command Line Tools. It works with the unmodified Atoll 3.1.0 release and the arm64 background companion installed by this project's installer. It leaves the running applications, launch services, preferences, accessibility permissions and clipboard alone.

From the project directory, run:

```sh
swift Scripts/verify-running-companion.swift status
```

A successful status record identifies the two loopback listeners. For Atoll on port 9020, it checks the publisher certificate requirement on the bundle, the official release executable's SHA-256, and the signature validity of the running process. It then matches the running process's code directory hash to a slice of the verified release. To perform just those host checks, run `swift Scripts/verify-running-companion.swift host`. For the companion on port 9031, it matches the PID to the current user's named LaunchAgent, the executable to the installer's path, and its loaded image to the archived release binary. The default companion version is `0.1.0-rc.2`. The probe obtains the version from that trusted release fingerprint without launching another copy of the program.

The status record also identifies the persisted `com.tibetgao.CodexQuotaAtoll` / `codex-dashboard` tab, its `contentOnly` layout and its original receipt time. The probe decodes a small set of fields from the Atoll extension snapshot. It does not visit Codex session logs, credentials, dashboard caches or the local HTTP bridge. Its output omits web content, unrelated extensions and the user's home path.

To observe a **new registration**, start this command while the official host is running, before the registration you expect:

```sh
swift Scripts/verify-running-companion.swift wait-new 90
```

A success requires a notification carrying the verified host PID, a corresponding disk snapshot, and a new receipt time after the probe started. A normal refresh can retain the old receipt time. The probe reports a timeout in that case. It takes no action to force a new receipt. Distributed notification sender PID is a field reported by Atoll. This probe is designed for compatibility checks in a cooperative local session.

For a different companion release, verify the downloaded archive against the release's checksum, then obtain the SHA-256 of the executable **inside** that archive. Supply the source release version alongside the resulting hash. For example, for a release named `0.1.0-rc.3`:

```sh
version=0.1.0-rc.3
name="CodexQuotaAtoll-${version}-macos-arm64"
# Run after verifying the ZIP's checksum.
digest=$(unzip -p "${name}.zip" "${name}/codex-quota-atoll" | shasum -a 256 | awk '{print $1}')
swift Scripts/verify-running-companion.swift status --expect-companion "$version" "$digest"
```

The same option works after `wait-new SECONDS`. The probe trusts the version and digest association supplied by the caller. For a source build, use a separately verified build fingerprint and record its provenance. The release host fingerprint remains pinned to the official 3.1.0 build.

The offline self-test exercises metadata projection and fresh-receipt criteria using synthetic values:

```sh
swift Scripts/verify-running-companion.swift --self-test
```

Status and new-registration checks return success or a nonzero exit with a short reason. Visual layout, scrolling, notifications to the user and the displayed quota values require separate UI observations. The host release and the extension storage rules are documented upstream. [Official host release](https://github.com/Ebullioscopic/Atoll/releases/tag/v3.1.0) · [Snapshot storage and notifications](https://github.com/Ebullioscopic/Atoll/blob/v3.1.0/DynamicIsland/managers/Extensions/ExtensionEventBridge.swift) · [Receipt timestamps on registration and update](https://github.com/Ebullioscopic/Atoll/blob/v3.1.0/DynamicIsland/managers/Extensions/ExtensionNotchExperienceManager.swift)
