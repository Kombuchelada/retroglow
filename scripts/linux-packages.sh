#!/bin/bash
# Builds Retroglow's Linux packages for this machine's architecture: a .deb, an .rpm and an
# Arch package, all holding the same window and engine.
#
#   ./scripts/linux-packages.sh [out-dir]   (default: build/linux-packages)
#
# The build runs in Docker (packaging/linux/Dockerfile), against an old C library and the
# oldest Qt 6 in use, so the programs run on old and new distributions alike. The window's
# tests run as part of it. Nothing is installed and nothing touches a mouse. Needs docker
# with buildx.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/linux-packages}"

# The one place the version is written.
version="$(sed -n 's/^version = "\(.*\)"$/\1/p' "$root/engine/Cargo.toml" | head -n 1)"
[[ -n "$version" ]] || { echo "No version in engine/Cargo.toml" >&2; exit 1; }

# The toolchain CI lints and tests with.
toolchain="$(sed -n 's/^  RUST_TOOLCHAIN: *//p' "$root/.github/workflows/ci.yml")"
[[ -n "$toolchain" ]] || { echo "No RUST_TOOLCHAIN in .github/workflows/ci.yml" >&2; exit 1; }

mkdir -p "$out"
# Packages from an earlier version would otherwise sit next to this one's.
find "$out" -maxdepth 1 -type f \( -name '*.deb' -o -name '*.rpm' -o -name '*.pkg.tar.zst' \) -delete

docker buildx build "$root" --file "$root/packaging/linux/Dockerfile" \
  --build-arg "RUST_TOOLCHAIN=$toolchain" --build-arg "VERSION=$version" \
  --output "type=local,dest=$out"

echo
echo "Retroglow $version packages in $out:"
ls -1 "$out"
