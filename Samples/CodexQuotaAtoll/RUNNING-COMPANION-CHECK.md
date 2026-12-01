# Checking an already-running companion on macOS

Use a Terminal in the same signed-in GUI account as Atoll. The probe requires Swift from Xcode or the Command Line Tools. It works with the unmodified Atoll 3.1.0 release and the arm64 background companion installed by this project's installer. It leaves the running applications, launch services, preferences, accessibility permissions and clipboard alone.

Run the status check from the project directory. In the extracted installer ZIP, enter its `source` directory first.

```sh
swift Scripts/verify-running-companion.swift status
```

A successful status record identifies the two loopback listeners. For Atoll on port 9020, it checks the publisher certificate requirement on the bundle, the official release executable's SHA-256, and the signature validity of the running process. It then matches the running process's code directory hash to a slice of the verified release. To perform just those host checks, run `swift Scripts/verify-running-companion.swift host`. For the companion on port 9031, it matches the PID to the current user's named LaunchAgent, the executable to the installer's path, and its loaded image to the archived release binary. The default companion is `0.1.0-rc.4`. The script pins the SHA-256 of its packaged executable. It inspects the running process without launching another copy.

The status record identifies the persisted `com.tibetgao.CodexQuotaAtoll` / `codex-dashboard` tab, its `contentOnly` layout and its original receipt time. Starting with rc.3, the probe requires `descriptor.metadata.companionVersion` to match the expected release. On success, `companionVersion` identifies the release associated with the verified binary and `descriptorCompanionVersion` identifies the version accepted by Atoll. An older receipt after an upgrade can fail this check until Atoll registers the upgraded companion.

Stock Atoll 3.1.0 rejects the oversized rc.3 dashboard before it can issue a new registration receipt. Install rc.4 to verify the new dashboard on that host. A previous rc.2 receipt can survive that failed registration.

The probe reads a small projection of the Atoll extension snapshot. Its only descriptor metadata field is `companionVersion`. Output excludes web content, other metadata, unrelated extensions and the user’s home path. The probe works independently of Codex session logs, credentials, dashboard caches and the local HTTP bridge.

To observe a **new registration**, start this command while the official host is running, before the registration you expect.

```sh
swift Scripts/verify-running-companion.swift wait-new 90
```

A success requires a notification carrying the verified host PID and a new receipt time after observation began. The receipt time and companion version must agree with the host’s disk snapshot. A normal refresh can retain the old receipt time. The probe reports a timeout in that case. It takes no action to force a new receipt. Distributed notification sender PID is a field reported by Atoll. This probe is designed for compatibility checks in a cooperative local session.

For the archived `0.1.0-rc.2` binary, use its published executable fingerprint explicitly.

```sh
swift Scripts/verify-running-companion.swift status --expect-companion 0.1.0-rc.2 b84c849c9e08bf8aa56cc30a1f1cc664641268bdc6b855ffaf7ccbf0c1e28f55
```

The same option works after `wait-new SECONDS`. The preview, rc.1 and rc.2 descriptors can omit a version. In that case the report identifies the executable release by its digest and omits `descriptorCompanionVersion`. The host receipt alone cannot establish the legacy publisher version.

For a different build, verify the downloaded archive against its release checksum, then use the SHA-256 of the executable inside that archive. Here is an example from a source checkout with the verified ZIP in the current directory.

```sh
version=0.1.0-rc.4
name="CodexQuotaAtoll-${version}-macos-arm64"
digest=$(unzip -p "${name}.zip" "${name}/codex-quota-atoll" | shasum -a 256 | awk '{print $1}')
swift Scripts/verify-running-companion.swift status --expect-companion "$version" "$digest"
```

The probe trusts the caller’s association between the expected release and digest. For a source build, record the provenance of its separately verified fingerprint. The release host fingerprint remains pinned to the official 3.1.0 build.

Run the offline self-test for synthetic legacy and rc.4 receipts, mismatched or missing versions, layout requirements and fresh-receipt checks.

```sh
swift Scripts/verify-running-companion.swift --self-test
```

Status and new-registration checks return success or a nonzero exit with a short reason. Visual layout, scrolling, notifications to the user and the displayed quota values require separate UI observations. The host release and the extension storage rules are documented upstream. [Official host release](https://github.com/Ebullioscopic/Atoll/releases/tag/v3.1.0) · [Snapshot storage and notifications](https://github.com/Ebullioscopic/Atoll/blob/v3.1.0/DynamicIsland/managers/Extensions/ExtensionEventBridge.swift) · [Receipt timestamps on registration and update](https://github.com/Ebullioscopic/Atoll/blob/v3.1.0/DynamicIsland/managers/Extensions/ExtensionNotchExperienceManager.swift)
