#!/bin/bash
# Writes the winget manifest of a release: the three files in packaging/winget with the
# version and the checksum of the Windows zip filled in, in the folder layout that
# microsoft/winget-pkgs keeps them in.
#
#   scripts/winget-manifest.sh <version> <Retroglow-<version>-x64.zip> <out-dir>
#
# The result is <out-dir>/manifests/k/Kombuchelada/Retroglow/<version>/. On Windows,
# `winget validate --manifest` on that folder checks it. docs/RELEASING.md says what to do
# with it.
set -euo pipefail

usage="usage: winget-manifest.sh <version> <zip> <out-dir>"
version="${1:?$usage}"
zip="${2:?$usage}"
out="${3:?$usage}"
root="$(cd "$(dirname "$0")/.." && pwd)"

[[ -f "$zip" ]] || { echo "No file at $zip" >&2; exit 1; }
if command -v sha256sum > /dev/null; then
  sum="$(sha256sum "$zip" | cut -d' ' -f1)"
else
  sum="$(shasum -a 256 "$zip" | cut -d' ' -f1)"
fi
# winget writes checksums in capitals.
sum="$(tr 'a-f' 'A-F' <<< "$sum")"

folder="$out/manifests/k/Kombuchelada/Retroglow/$version"
mkdir -p "$folder"
for template in "$root"/packaging/winget/*.yaml; do
  sed -e "s/@VERSION@/$version/g" -e "s/@SHA256@/$sum/g" "$template" > "$folder/$(basename "$template")"
done
if grep -l '@[A-Z0-9]*@' "$folder"/*.yaml; then
  echo "Something in the manifest was left unfilled" >&2
  exit 1
fi
echo "Wrote $folder"
