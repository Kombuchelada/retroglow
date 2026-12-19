#!/bin/zsh
# Builds a universal (Apple silicon + Intel) Retroglow.app into ./build/macos. Runs on a Mac
# with Xcode's Swift and rustup.
#   --install   also copy it to ~/Applications
#   --zip       also write build/macos/Retroglow-<version>.zip for a GitHub release
#   --notarize  notarize the app with Apple and staple the ticket before zipping (implies --zip)
#
# The app is three programs: the window (Swift, macos/), the engine it runs (Rust, engine/),
# and the engine again under its helper name as the login helper. All three are sandboxed,
# each with its own entitlements from macos/Resources.
#
# Signing is ad-hoc by default, which is enough to check the bundle but not to use it: the
# three share a folder as an app group, which macOS grants only to programs signed by the
# group's team. Set SIGN_IDENTITY to a "Developer ID Application: …" certificate in your
# keychain. For --notarize, set either NOTARY_PROFILE to credentials saved with
# `xcrun notarytool store-credentials`, or an App Store Connect API key: NOTARY_KEY (path to
# the AuthKey_….p8 file), NOTARY_KEY_ID and NOTARY_ISSUER. The release workflow uses the key.
#
# ENGINE names a universal engine already built (scripts/macos-engine.sh) to use as it is.
set -euo pipefail

root="${0:A:h:h}"
out="$root/build/macos"
app="$out/Retroglow.app"
resources="$root/macos/Resources"

install=false zip=false notarize=false
for flag in "$@"; do
  case "$flag" in
    --install) install=true ;;
    --zip) zip=true ;;
    --notarize) notarize=true zip=true ;;
    *)
      echo "Unknown option $flag" >&2
      exit 2
      ;;
  esac
done
# notarytool credentials, read only with --notarize: a keychain profile, or an App Store
# Connect API key.
notary=()
if $notarize; then
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    notary=(--keychain-profile "$NOTARY_PROFILE")
  elif [[ -n "${NOTARY_KEY:-}${NOTARY_KEY_ID:-}${NOTARY_ISSUER:-}" ]]; then
    if [[ -z "${NOTARY_KEY:-}" || -z "${NOTARY_KEY_ID:-}" || -z "${NOTARY_ISSUER:-}" ]]; then
      echo "An API key needs all of NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER" >&2
      exit 2
    fi
    notary=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
  fi
  if [[ -z "${SIGN_IDENTITY:-}" || ${#notary} -eq 0 ]]; then
    echo "--notarize needs SIGN_IDENTITY, and NOTARY_PROFILE or NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER" >&2
    exit 2
  fi
fi

# The one place the version is written.
version="$(sed -n 's/^version = "\(.*\)"$/\1/p' "$root/engine/Cargo.toml" | head -1)"
if [[ -z "$version" ]]; then
  echo "No version in engine/Cargo.toml" >&2
  exit 1
fi

# Builds <product> once per architecture and merges the slices with lipo, printing the
# universal binary's path. Each architecture gets its own scratch path: the Swift Build
# engine (the default from Swift 6.4) puts every triple's products in the same folder, so
# the second slice would overwrite the first.
universal() {
  local product=$1 slices=() arch
  for arch in arm64 x86_64; do
    local build=(swift build --package-path "$root/macos" --scratch-path "$root/macos/.build/release-$arch"
      -c release --triple "$arch-apple-macosx14.0")
    "${build[@]}" --product "$product" >&2
    slices+=("$("${build[@]}" --show-bin-path)/$product")
  done
  mkdir -p "$out/universal"
  lipo -create "${slices[@]}" -output "$out/universal/$product"
  echo "$out/universal/$product"
}

window_bin="$(universal RetroglowApp)"
engine_bin="${ENGINE:-}"
if [[ -z "$engine_bin" ]]; then
  engine_bin="$out/universal/retroglow-engine"
  "$root/scripts/macos-engine.sh" "$engine_bin" >&2
fi

helper="$app/Contents/Library/LoginItems/RetroglowHelper.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Library/LaunchAgents" "$helper/Contents/MacOS"
# The window's target is RetroglowApp so that its program doesn't collide with a retroglow
# file on case-insensitive file systems.
cp "$window_bin" "$app/Contents/MacOS/Retroglow"
cp "$engine_bin" "$app/Contents/MacOS/retroglow-engine"
# The helper is the engine by another name, in a bundle of its own: a sandboxed program that
# the system starts needs its own identifier, and this is where it gets one.
cp "$engine_bin" "$helper/Contents/MacOS/retroglow-helper"
cp "$resources/Info.plist" "$app/Contents/Info.plist"
cp "$resources/Helper-Info.plist" "$helper/Contents/Info.plist"
cp "$resources/io.github.kombuchelada.retroglow.helper.plist" "$app/Contents/Library/LaunchAgents/"
for plist in "$app/Contents/Info.plist" "$helper/Contents/Info.plist"; do
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" \
    -c "Set :CFBundleVersion ${BUILD_NUMBER:-$version}" "$plist"
done

# App icon from assets/icon.png, the render of assets/icon.svg (scripts/render-icon.sh)
work="$(mktemp -d)"
iconset="$work/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z $size $size "$root/assets/icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$root/assets/icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
rm -rf "$work"

# Developer ID signatures get the hardened runtime and a secure timestamp, which
# notarization requires. Inside out: the engine and the helper, then the app around them.
identity="${SIGN_IDENTITY:--}"
sign=(codesign --force --sign "$identity")
[[ "$identity" != "-" ]] && sign+=(--options runtime --timestamp)
"${sign[@]}" --identifier io.github.kombuchelada.retroglow.engine --entitlements "$resources/Engine.entitlements" \
  "$app/Contents/MacOS/retroglow-engine"
"${sign[@]}" --entitlements "$resources/Helper.entitlements" "$helper"
"${sign[@]}" --entitlements "$resources/Retroglow.entitlements" "$app"
codesign --verify --strict --deep "$app"
echo "Built $app $version ($(lipo -archs "$app/Contents/MacOS/Retroglow"), signed with ${SIGN_IDENTITY:-an ad-hoc signature})"

if $zip; then
  archive="$out/Retroglow-$version.zip"
  rm -f "$archive"
  ditto -c -k --keepParent "$app" "$archive"
  if $notarize; then
    echo "Submitting to Apple for notarization (usually a few minutes)…"
    xcrun notarytool submit "$archive" "${notary[@]}" --wait
    # Attach the ticket to the app so it opens offline too, then zip it again.
    xcrun stapler staple "$app"
    spctl --assess --type execute --verbose=2 "$app"
    rm -f "$archive"
    ditto -c -k --keepParent "$app" "$archive"
  fi
  echo "Wrote $archive"
  # Values for Casks/retroglow.rb in github.com/Kombuchelada/homebrew-tap, after uploading
  # this zip to the v$version release.
  echo "Cask: version \"$version\""
  echo "      sha256 \"$(shasum -a 256 "$archive" | cut -d' ' -f1)\""
fi

if $install; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Retroglow.app"
  cp -R "$app" "$HOME/Applications/"
  echo "Installed to $HOME/Applications/Retroglow.app"
fi
