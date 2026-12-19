#!/bin/bash
# Prints the GitHub release notes for <version>: its CHANGELOG.md section, install steps and
# the SHA-256 of each asset given. Fails if CHANGELOG.md has no section for the version, so
# the release workflow stops before building anything.
#
#   ./scripts/release-notes.sh <version> [asset …]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="${1:?usage: ./scripts/release-notes.sh <version> [asset …]}"
shift

# The lines after "## [<version>]" up to the next heading of that level or the link
# references at the bottom, without leading blank lines.
section="$(awk -v heading="## [$version]" '
  index($0, heading) == 1 { found = 1; next }
  found && (/^## / || /^\[[^]]+\]: /) { exit }
  found { print }
' "$root/CHANGELOG.md" | sed -e '/./,$!d')"
if [[ -z "$section" ]]; then
  echo "CHANGELOG.md has no \"## [$version]\" section with notes" >&2
  exit 1
fi

for asset in "$@"; do
  [[ -f "$asset" ]] || { echo "No asset at $asset" >&2; exit 1; }
done

# GitHub shows every newline in release notes as a line break, so paragraphs stay on one line.
printf '%s\n' "$section"
cat <<NOTES

## Install

**Linux:** add the [package repository](https://kombuchelada.github.io/packages/) for apt, dnf or pacman once and install \`retroglow\`: it then updates with the rest of your system. Or download the .deb, the .rpm or the Arch package below, for x86-64 (\`amd64\`, \`x86_64\`) or 64-bit ARM (\`arm64\`, \`aarch64\`).

**macOS:** \`brew install --cask kombuchelada/tap/retroglow\`, once the cask has been updated to $version, which can be a little while after this release. Or download **Retroglow-$version.zip** below, unzip it and move Retroglow to Applications. macOS 14 or later.

**Windows:** download **Retroglow-$version-x64.zip** below, unzip it anywhere and run Retroglow.exe in it. It isn't signed, so Windows asks before running it the first time: choose More info, then Run anyway. Windows 10 version 2004 or later.
NOTES

if (( $# )); then
  printf '\n## SHA-256\n\n'
  for asset in "$@"; do
    printf -- '- `%s`: `%s`\n' "$(basename "$asset")" "$(sha256sum "$asset" | cut -d' ' -f1)"
  done
fi
