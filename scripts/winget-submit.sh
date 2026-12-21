#!/bin/bash
# Sends a published release's winget manifest to microsoft/winget-pkgs: downloads the
# release's Windows zip, writes the manifest with scripts/winget-manifest.sh, puts it on a
# branch of your fork of winget-pkgs (gh makes the fork if you have none) and opens the pull
# request. Run it once the release is public.
#
#   scripts/winget-submit.sh <version> [--dry-run]
#
# --dry-run stops before pushing and shows the commit it would send. Nothing here runs
# winget: on Windows, `winget validate --manifest` and `winget install --manifest` on the
# folder it prints check the manifest first. winget-pkgs' own pipeline does both too.
set -euo pipefail

usage="usage: winget-submit.sh <version> [--dry-run]"
version="${1:?$usage}"
dry_run=""
[[ "${2:-}" == "--dry-run" ]] && dry_run=1
root="$(cd "$(dirname "$0")/.." && pwd)"
zip="Retroglow-$version-x64.zip"
id="Kombuchelada.Retroglow"
upstream="microsoft/winget-pkgs"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

gh release download "v$version" --repo Kombuchelada/retroglow --pattern "$zip" --dir "$work"
# The manifest names the program at this path inside the zip.
# The listing is read whole first: grep -q stopping early would fail the pipe.
listing="$(unzip -Z1 "$work/$zip")"
if ! grep -qx "Retroglow-$version-x64/Retroglow.exe" <<< "$listing"; then
  echo "$zip has no Retroglow-$version-x64/Retroglow.exe, which the manifest points to" >&2
  exit 1
fi
"$root/scripts/winget-manifest.sh" "$version" "$work/$zip" "$work/out"

me="$(gh api user --jq .login)"
gh repo view "$me/winget-pkgs" > /dev/null 2>&1 ||
  gh repo fork "$upstream" --clone=false --default-branch-only
gh repo sync "$me/winget-pkgs" --source "$upstream"

# winget-pkgs is large: take only its newest commit, and only this publisher's folder.
git clone --quiet --depth 1 --filter=blob:none --sparse "https://github.com/$me/winget-pkgs" "$work/pkgs"
cd "$work/pkgs"
git sparse-checkout set manifests/k/Kombuchelada
folder="manifests/k/Kombuchelada/Retroglow"
if [[ -d "$folder/$version" ]]; then
  echo "$upstream already has $id $version" >&2
  exit 1
fi
if [[ -d "$folder" ]]; then
  title="Update: $id to $version"
else
  title="New package: $id version $version"
fi
branch="$id-$version"
git checkout --quiet -b "$branch"
mkdir -p "$folder"
cp -r "$work/out/$folder/$version" "$folder/"
git add "$folder"
git commit --quiet -m "$title"

if [[ -n "$dry_run" ]]; then
  git show HEAD
  echo "Dry run: not pushed."
  exit 0
fi

git push --quiet origin "$branch"
gh pr create --repo "$upstream" --head "$me:$branch" --base master --title "$title" --body "$(cat <<BODY
## 📖 Description

$title: Retroglow, lighting and DPI control for the Ducky Secret M Retro mouse. Open source (MIT): https://github.com/Kombuchelada/retroglow

The installer is the release's x64 zip, installed as a portable program. The folder holds the self-contained .NET and Windows App SDK runtime beside \`Retroglow.exe\`, so the manifest sets \`ArchiveBinariesDependOnPath: true\` and puts the folder on the PATH, with the command alias \`retroglow\`.

## ✅ Checklist

- [x] Signed the [Contributor License Agreement](https://cla.opensource.microsoft.com)
- [ ] Linked to an issue (if applicable)

## 📦 Manifest Checklist

- [x] Checked that there aren't other open [pull requests](https://github.com/microsoft/winget-pkgs/pulls) for the same manifest update/change
- [x] This PR only modifies one (1) manifest
- [ ] Validated manifest locally with \`winget validate --manifest <path>\`
- [ ] Tested manifest locally with \`winget install --manifest <path>\`
- [ ] Manifest conforms to the [1.28 schema](https://github.com/microsoft/winget-pkgs/tree/master/doc/manifest/schema/1.28.0): it is written to the 1.10.0 schema
BODY
)"
