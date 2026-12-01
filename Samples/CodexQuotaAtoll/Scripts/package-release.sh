#!/bin/zsh
# Create the Apple Silicon release zip, its digest and the corresponding source archive.
set -euo pipefail
umask 022
project_dir=${0:A:h:h}
out_dir=${1:-"$project_dir/.build/dist"}
mkdir -p "$out_dir"
out_dir=${out_dir:A}
stage=$(mktemp -d "$out_dir/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
cd "$project_dir"
args=(--disable-automatic-resolution --disable-keychain --disable-netrc --arch arm64 -c release)
swift build "${args[@]}" -Xswiftc -file-prefix-map -Xswiftc "$project_dir=." -Xswiftc -debug-prefix-map -Xswiftc "$project_dir=."
product_dir=$(swift build "${args[@]}" --show-bin-path)
version=$("$product_dir/codex-quota-atoll" --version)
[[ "$version" == [0-9]* && "$version" != *[^a-zA-Z0-9.-]* ]] || exit 1
name="CodexQuotaAtoll-$version-macos-arm64"
release="$stage/$name"
mkdir -p "$release/source" "$release/source/vendor"
/usr/bin/install -m 0755 "$product_dir/codex-quota-atoll" "$release/codex-quota-atoll"
/usr/bin/strip -S -x "$release/codex-quota-atoll"
/usr/bin/codesign --force --sign - "$release/codex-quota-atoll"
/usr/bin/codesign --verify "$release/codex-quota-atoll"
[[ "$(/usr/bin/lipo -archs "$release/codex-quota-atoll")" == "arm64" ]]
[[ "$("$release/codex-quota-atoll" --version)" == "$version" ]]
cp Scripts/{install,uninstall}-background-companion.sh README.md RELEASE_NOTES.md RUNNING-COMPANION-CHECK.md LICENSE "$release/"
cp -R Package.swift Package.resolved Sources Scripts Tests README.md RELEASE_NOTES.md RUNNING-COMPANION-CHECK.md LICENSE "$release/source/"
sdk_checkout=".build/checkouts/AtollExtensionKit"
sdk_pin=$(/usr/bin/plutil -extract pins.0.state.revision raw Package.resolved)
[[ "$(git -C "$sdk_checkout" rev-parse HEAD)" == "$sdk_pin" ]]
git -C "$sdk_checkout" archive --format=tar.gz --prefix="AtollExtensionKit-$sdk_pin/" -o "$release/source/vendor/AtollExtensionKit-$sdk_pin.tar.gz" "$sdk_pin" Package.swift Sources Tests LICENSE
# Pass an explicit allowlist above. No launch state, cached dashboards, logs, or local build trees belong in the archive.
(cd "$stage" && COPYFILE_DISABLE=1 /usr/bin/zip -X -q -r "$name.zip" "$name")
(cd "$release" && COPYFILE_DISABLE=1 /usr/bin/zip -X -q -r "$stage/CodexQuotaAtoll-$version-source.zip" source)
mv -f "$stage/$name.zip" "$stage/CodexQuotaAtoll-$version-source.zip" "$out_dir/"
(cd "$out_dir" && /usr/bin/shasum -a 256 "$name.zip" "CodexQuotaAtoll-$version-source.zip" > SHA256SUMS)
print "$out_dir/$name.zip"
