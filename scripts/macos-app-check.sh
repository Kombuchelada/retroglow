#!/bin/zsh
# Checks a Retroglow.app built by scripts/macos-app.sh without running it: its three
# programs are there and universal, each is sandboxed with the entitlements it needs and
# no others, the login helper's launch agent points at the helper, the versions are the
# engine's, and the signatures pass `codesign --verify --strict`.
#
#   ./scripts/macos-app-check.sh [--adhoc] [path to Retroglow.app]
#
#   --adhoc   also require an ad-hoc signature (a build with no SIGN_IDENTITY)
#
# The app defaults to build/macos/Retroglow.app.
set -euo pipefail

root="${0:A:h:h}"
adhoc=false
if [[ "${1:-}" == --adhoc ]]; then
  adhoc=true
  shift
fi
app="${1:-$root/build/macos/Retroglow.app}"
if [[ ! -d "$app" ]]; then
  echo "No app bundle at $app; build one with scripts/macos-app.sh" >&2
  exit 2
fi
window="$app/Contents/MacOS/Retroglow"
engine="$app/Contents/MacOS/retroglow-engine"
helper_app="$app/Contents/Library/LoginItems/RetroglowHelper.app"
helper="$helper_app/Contents/MacOS/retroglow-helper"
agent="$app/Contents/Library/LaunchAgents/io.github.kombuchelada.retroglow.helper.plist"
group="2TFBMSU6TP.io.github.kombuchelada.retroglow"
sandbox=com.apple.security.app-sandbox

failed=false
# check <description> <command…>: runs the command and reports ok or FAIL with its output.
check() {
  local what=$1 out
  shift
  if out="$("$@" 2>&1)"; then
    echo "ok    $what"
  else
    echo "FAIL  $what"
    [[ -n "$out" ]] && print -r -- "$out" | sed 's/^/      /'
    failed=true
  fi
}

# lipo takes one architecture per -verify_arch.
is_universal() {
  local arch
  for arch in arm64 x86_64; do
    lipo "$1" -verify_arch "$arch" || {
      echo "architectures: $(lipo -archs "$1")"
      return 1
    }
  done
}
# Reads the whole output: grep -q would quit early and fail the pipe under pipefail.
is_adhoc() { codesign --display --verbose=2 "$1" 2>&1 | grep -x 'Signature=adhoc' >/dev/null; }

# entitled <program> <key…>: the program's signature carries exactly these entitlements.
entitled() {
  local program=$1 plist has wanted
  shift
  plist="$(mktemp)"
  codesign --display --entitlements - --xml "$program" 2>/dev/null >"$plist"
  has="$(plutil -convert json -o - "$plist" | python3 -c 'import json,sys; print(" ".join(sorted(json.load(sys.stdin))))')"
  rm -f "$plist"
  wanted="${(j: :)${(o)@}}"
  [[ "$has" == "$wanted" ]] || {
    echo "has:    $has"
    echo "wanted: $wanted"
    return 1
  }
}
# The value at a key path of a property list.
value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1"; }
is() {
  [[ "$1" == "$2" ]] || {
    echo "is $1, not $2"
    return 1
  }
}
in_group() {
  local plist
  plist="$(mktemp)"
  codesign --display --entitlements - --xml "$1" 2>/dev/null >"$plist"
  is "$(value "$plist" com.apple.security.application-groups:0)" "$group"
}

version="$(sed -n 's/^version = "\(.*\)"$/\1/p' "$root/engine/Cargo.toml" | head -1)"

check "window is universal (arm64 + x86_64)" is_universal "$window"
check "engine is universal (arm64 + x86_64)" is_universal "$engine"
check "helper is universal (arm64 + x86_64)" is_universal "$helper"
check "app version is the engine's" is "$(value "$app/Contents/Info.plist" CFBundleShortVersionString)" "$version"
check "helper version is the engine's" is "$(value "$helper_app/Contents/Info.plist" CFBundleShortVersionString)" "$version"
check "launch agent starts the helper" test -x "$app/$(value "$agent" BundleProgram)" -a \
  "$app/$(value "$agent" BundleProgram)" -ef "$helper"
check "window is registered under the agent's file name" grep -q "$(basename "$agent")" "$window"
check "window: sandbox, USB and the app group, nothing else" entitled "$window" \
  $sandbox com.apple.security.application-groups com.apple.security.device.usb
check "window's app group is $group" in_group "$window"
check "helper: sandbox, USB and the app group, nothing else" entitled "$helper" \
  $sandbox com.apple.security.application-groups com.apple.security.device.usb
check "helper's app group is $group" in_group "$helper"
# A program run by a sandboxed app inherits its sandbox only with exactly these two.
check "engine: sandbox and inherit, nothing else" entitled "$engine" $sandbox com.apple.security.inherit
check "app signature verifies (--strict --deep)" codesign --verify --strict --deep "$app"
if $adhoc; then
  check "app signature is ad-hoc" is_adhoc "$app"
  check "engine signature is ad-hoc" is_adhoc "$engine"
  check "helper signature is ad-hoc" is_adhoc "$helper_app"
fi

if $failed; then
  echo "$app failed its checks" >&2
  exit 1
fi
echo "$app passed its checks"
