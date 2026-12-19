#!/bin/bash
# Builds the engine for macOS as one program for both Apple silicon and Intel, the way the
# Mac app carries it. Runs on a Mac with rustup.
#
#   ./scripts/macos-engine.sh [out-file]   (default: build/macos/retroglow-engine)
#
# RETROGLOW_APP_GROUP names the app group whose folder the engine keeps its files in, which
# the sandboxed app and its login helper share. It has to be the group in the app's
# entitlements (macos/Resources/Retroglow.entitlements).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/macos/retroglow-engine}"
export RETROGLOW_APP_GROUP="${RETROGLOW_APP_GROUP:-2TFBMSU6TP.io.github.kombuchelada.retroglow}"
# The oldest macOS the app runs on.
export MACOSX_DEPLOYMENT_TARGET=13.0

# Homebrew's rustup is not put on PATH by itself.
command -v rustup > /dev/null || PATH="/opt/homebrew/opt/rustup/bin:$PATH"

cd "$root/engine"
built=()
for target in aarch64-apple-darwin x86_64-apple-darwin; do
  rustup target add "$target" > /dev/null
  cargo build --release --locked --target "$target"
  built+=("target/$target/release/retroglow-engine")
done
mkdir -p "$(dirname "$out")"
lipo -create "${built[@]}" -output "$out"
lipo -info "$out"
