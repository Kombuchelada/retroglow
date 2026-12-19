#!/bin/bash
# Packs a built window and engine as a .deb, an .rpm and an Arch package. The Dockerfile
# next to it runs this in its `pack` stage, from the repository root:
#
#   packaging/linux/pack.sh <window> <engine> <version> <out-dir>
#
# Needs nfpm, objdump and desktop-file-validate.
set -euo pipefail

window="$1" engine="$2" version="$3" out="$4"
mkdir -p "$out"
out="$(cd "$out" && pwd)"

# Debian's name for the architecture, which is nfpm's too.
case "$(uname -m)" in
  x86_64) package_arch=amd64 ;;
  aarch64) package_arch=arm64 ;;
  *) echo "No packages are built for $(uname -m)" >&2; exit 1 ;;
esac

# The newest version of <library's symbol prefix> that <program> asks for, as in GLIBC_2.34.
newest() { # <program> <prefix>
  objdump -T "$1" | grep -oE "\b$2_[0-9]+(\.[0-9]+)*" | sed "s/^$2_//" | sort -uV | tail -n 1
}
# Fails unless <program> runs with <library> at <version>: nfpm.yaml promises that it does.
needs_at_most() { # <program> <prefix> <version>
  local asks
  asks="$(newest "$1" "$2")"
  [[ -n "$asks" ]] || { echo "$1 asks for no $2 version at all, so the check has stopped working" >&2; exit 1; }
  if [[ "$(printf '%s\n' "$asks" "$3" | sort -V | tail -n 1)" != "$3" ]]; then
    echo "$1 needs $2 $asks, newer than the $3 that packaging/linux/nfpm.yaml asks for" >&2
    exit 1
  fi
  echo "ok    $(basename "$1") needs $2 $asks (packages ask for $3)"
}
needs_at_most "$engine" GLIBC 2.28
needs_at_most "$window" GLIBC 2.34
# GCC 11's libstdc++, which is what `libstdc++6 (>= 11)` means.
needs_at_most "$window" GLIBCXX 3.4.29
# The window may link to Qt's public libraries only: their private parts change between
# Qt's releases, and a window that used them would run with one Qt and not the next.
if objdump -T "$window" | grep -q 'Qt_6_PRIVATE_API'; then
  echo "$window uses Qt's private API" >&2
  exit 1
fi
echo "ok    $(basename "$window") uses none of Qt's private API"

# nfpm.yaml names the files prepared here.
stage=build/linux-stage
rm -rf "$stage"
mkdir -p "$stage"
trap 'rm -rf "$stage"' EXIT
install -m 755 "$window" "$stage/retroglow"
install -m 755 "$engine" "$stage/retroglow-engine"
desktop-file-validate packaging/linux/retroglow.desktop

for packager in deb rpm archlinux; do
  PACKAGE_ARCH="$package_arch" PACKAGE_VERSION="$version" \
    nfpm package --config packaging/linux/nfpm.yaml --packager "$packager" --target "$out/"
done

ls -l "$out"
