#!/bin/bash
# Installs each package scripts/linux-packages.sh built in a clean container of a
# distribution that uses it, the way that distribution's users would, and checks what ends
# up on the system: the version, the files, that the package manager brought every library
# the two programs need, that the window opens there and runs the engine, and that removing
# the package takes it away again.
#
#   ./scripts/linux-packages-check.sh [packages-dir]   (default: build/linux-packages)
#
# It stays off USB by construction: a container has a /dev of its own with no hidraw nodes,
# so the engine finds no mouse. The window opens on no screen (Qt's offscreen platform).
# Needs docker.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
packages="$(realpath "${1:-$root/build/linux-packages}")"
version="$(sed -n 's/^version = "\(.*\)"$/\1/p' "$root/engine/Cargo.toml" | head -n 1)"
machine="$(uname -m)"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cat > "$work/inside.sh" <<'INSIDE'
set -euo pipefail
kind="$1" version="$2"
ok() { echo "ok    $1"; }
fail() { echo "FAIL: $1" >&2; exit 1; }
if compgen -G '/dev/hidraw*' > /dev/null; then
  fail "device nodes are visible in the container; not running Retroglow"
fi

case "$kind" in
  deb)
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    # Without the recommended packages, so what is checked is what the package requires.
    apt-get install -y -qq --no-install-recommends /packages/retroglow_"$version"-*.deb > /dev/null
    installed="$(dpkg-query -W -f '${Version}' retroglow)"
    license=/usr/share/doc/retroglow/copyright
    remove() { apt-get remove -y -qq retroglow > /dev/null; }
    ;;
  rpm)
    # RHEL's kin have Qt 6 in EPEL, which their users add for desktop software.
    if grep -q 'platform:el' /etc/os-release; then dnf install -y -q epel-release > /dev/null 2>&1; fi
    dnf install -y -q --setopt=install_weak_deps=False /packages/retroglow-"$version"-*.rpm > /dev/null 2>&1 \
      || fail "dnf could not install the package: $(dnf install -y --setopt=install_weak_deps=False /packages/retroglow-"$version"-*.rpm 2>&1 | tail -n 5)"
    installed="$(rpm -q --qf '%{VERSION}-%{RELEASE}' retroglow)"
    license=/usr/share/licenses/retroglow/LICENSE
    remove() { dnf remove -y -q retroglow > /dev/null 2>&1; }
    ;;
  zypper)
    zypper --non-interactive --quiet install --no-recommends --allow-unsigned-rpm /packages/retroglow-"$version"-*.rpm > /dev/null
    installed="$(rpm -q --qf '%{VERSION}-%{RELEASE}' retroglow)"
    license=/usr/share/licenses/retroglow/LICENSE
    remove() { zypper --non-interactive --quiet remove retroglow > /dev/null; }
    ;;
  arch)
    package="$(echo /packages/retroglow-"$version"-*.pkg.tar.zst)"
    pacman -Syu --noconfirm > /dev/null
    pacman -U --noconfirm "$package" > /dev/null
    # pacman installs no optional dependencies. Asking it about each by name shows that
    # each one is the name of a package.
    bsdtar -xOf "$package" .PKGINFO | sed -n 's/^optdepend = \([^:]*\):.*/\1/p' | xargs pacman -Si > /dev/null
    ok "every optional dependency is a package"
    installed="$(pacman -Q retroglow | cut -d' ' -f2)"
    license=/usr/share/licenses/retroglow/LICENSE
    remove() { pacman -R --noconfirm retroglow > /dev/null; }
    ;;
esac

[ "$installed" = "$version-1" ] || fail "installed version is $installed, not $version-1"
ok "installed retroglow $installed"

files=(
  /usr/bin/retroglow
  /usr/bin/retroglow-engine
  /usr/share/applications/retroglow.desktop
  /usr/share/icons/hicolor/16x16/apps/retroglow.png
  /usr/share/icons/hicolor/32x32/apps/retroglow.png
  /usr/share/icons/hicolor/48x48/apps/retroglow.png
  /usr/share/icons/hicolor/64x64/apps/retroglow.png
  /usr/share/icons/hicolor/128x128/apps/retroglow.png
  /usr/share/icons/hicolor/256x256/apps/retroglow.png
  /usr/lib/udev/rules.d/70-retroglow.rules
  "$license"
)
for file in "${files[@]}"; do
  [ -f "$file" ] || fail "$file is missing"
  [ "$(stat -c '%U:%G' "$file")" = root:root ] || fail "$file doesn't belong to root"
  mode="$(stat -c '%a' "$file")"
  case "$file" in /usr/bin/*) expected=755 ;; *) expected=644 ;; esac
  [ "$mode" = "$expected" ] || fail "$file has mode $mode, not $expected"
done
ok "its ${#files[@]} files are in place"

# Fedora's /usr/sbin is a link to /usr/bin and comes first on root's PATH.
[ "$(readlink -f "$(command -v retroglow)")" = /usr/bin/retroglow ] || fail "retroglow isn't on the PATH, where the desktop entry expects it"
[ "$(retroglow-engine --version)" = "retroglow-engine $version" ] || fail "the engine didn't say its version"
ok "the engine runs here"

for program in /usr/bin/retroglow /usr/bin/retroglow-engine; do
  missing="$(ldd "$program" | grep 'not found' || true)"
  [ -z "$missing" ] || fail "$program needs libraries the package didn't bring: $missing"
done
ok "every library the two programs need is installed"

export QT_QPA_PLATFORM=offscreen HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config
mkdir -p "$HOME"
said="$(retroglow --version)" || fail "the window didn't start: $said"
grep -q "$version" <<< "$said" || fail "the window said its version is \"$said\""
# Opened for a moment: it finds the engine beside it and runs it, and the engine makes its
# settings folder. With no mouse here that is all it does.
status=0
timeout 3 retroglow > /tmp/window.log 2>&1 || status=$?
[ "$status" = 124 ] || fail "the window ended by itself (status $status): $(cat /tmp/window.log)"
[ -e "$XDG_CONFIG_HOME/retroglow/window.lock" ] || fail "the window didn't run the engine: $(cat /tmp/window.log)"
ok "the window opens and runs the engine"

remove
for file in "${files[@]}"; do
  [ ! -e "$file" ] || fail "$file is still there after removing the package"
done
ok "removing the package removes its files"
INSIDE

# <kind> <image>
check() {
  echo "== $1 on $2"
  docker run --rm -v "$packages:/packages:ro" -v "$work/inside.sh:/inside.sh:ro" "$2" \
    bash /inside.sh "$1" "$version"
}

# The oldest of each family that has Qt 6.2, and the newest.
check deb ubuntu:22.04
check deb debian:12
check deb ubuntu:24.04
check deb debian:13
check rpm almalinux:9
check rpm fedora:latest
check zypper opensuse/tumbleweed
if [[ "$machine" == x86_64 ]]; then
  check arch archlinux:latest
else
  echo "== arch: skipped, Arch's container image is x86_64 only"
fi
echo "All package checks passed."
