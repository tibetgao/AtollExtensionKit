#!/bin/zsh
# Installs the SwiftPM build from a checkout or the binary next to this release script.
set -euo pipefail
umask 077
script_dir=${0:A:h}
project_dir=${script_dir:h}
label="com.tibetgao.CodexQuotaAtoll"
install_dir="$HOME/Library/Application Support/CodexQuotaAtoll"
agents_dir="$HOME/Library/LaunchAgents"
binary="$install_dir/codex-quota-atoll"
plist="$agents_dir/$label.plist"
domain="gui/$UID"

if [[ -x "$script_dir/codex-quota-atoll" ]]; then
    source_binary="$script_dir/codex-quota-atoll"
elif [[ -f "$project_dir/Package.swift" ]]; then
    swift build --package-path "$project_dir" -c release --disable-automatic-resolution
    product_dir=$(swift build --package-path "$project_dir" -c release --show-bin-path)
    source_binary="$product_dir/codex-quota-atoll"
else
    print -u2 "Run this script inside the extracted release or the source checkout."
    exit 1
fi

mkdir -p "$install_dir" "$agents_dir"
zmodload zsh/system
: >> "$install_dir/.install.lock"
zsystem flock -t 15 -f lock_fd "$install_dir/.install.lock"
stage=$(mktemp -d "$install_dir/.install.XXXXXX")
plist_stage=$(mktemp -d "$agents_dir/.$label.XXXXXX")
trap 'rm -rf "$stage" "$plist_stage"' EXIT
/usr/bin/install -m 0755 "$source_binary" "$stage/new"
new_plist="$plist_stage/new.plist"
/usr/bin/plutil -create xml1 "$new_plist"
/usr/bin/plutil -insert Label -string "$label" "$new_plist"
/usr/bin/plutil -insert ProgramArguments -xml '<array/>' "$new_plist"
/usr/bin/plutil -insert ProgramArguments.0 -string "$binary" "$new_plist"
/usr/bin/plutil -insert ProgramArguments.1 -xml '<string>--interval</string>' "$new_plist"
/usr/bin/plutil -insert ProgramArguments.2 -string "60" "$new_plist"
/usr/bin/plutil -insert RunAtLoad -bool true "$new_plist"
/usr/bin/plutil -insert KeepAlive -bool true "$new_plist"
/usr/bin/plutil -insert ProcessType -string Background "$new_plist"
/usr/bin/plutil -insert ThrottleInterval -integer 10 "$new_plist"
/usr/bin/plutil -insert StandardOutPath -string "$install_dir/companion.log" "$new_plist"
/usr/bin/plutil -insert StandardErrorPath -string "$install_dir/companion-error.log" "$new_plist"
/usr/bin/plutil -lint "$new_plist" >/dev/null

was_loaded=false
if launchctl print "$domain/$label" >/dev/null 2>&1; then was_loaded=true; fi
if [[ -e "$binary" ]]; then cp -p "$binary" "$stage/old"; fi
if [[ -e "$plist" ]]; then cp -p "$plist" "$plist_stage/old.plist"; fi
if $was_loaded; then launchctl bootout "$domain/$label"; fi
if mv -f "$stage/new" "$binary" && mv -f "$new_plist" "$plist" && launchctl bootstrap "$domain" "$plist"; then
    print "Installed $binary and loaded $label."
else
    if [[ -f "$stage/old" ]]; then mv -f "$stage/old" "$binary"; else rm -f "$binary"; fi
    if [[ -f "$plist_stage/old.plist" ]]; then mv -f "$plist_stage/old.plist" "$plist"; else rm -f "$plist"; fi
    if $was_loaded && [[ -f "$plist" ]]; then launchctl bootstrap "$domain" "$plist"; fi
    print -u2 "Installation failed. Restored the previous installation state."
    exit 1
fi
