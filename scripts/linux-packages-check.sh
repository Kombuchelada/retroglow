#!/bin/bash
# Installs each package scripts/linux-packages.sh built in a clean container of a
# distribution that uses it, the way that distribution's users would, and checks what ends
# up on the system: the version, the files, that the package manager brought every library
# the two programs need, that the window opens there and runs the engine, and that removing
# the package takes it away again. It also has that distribution's udev read the package's rule
# against a recording of the mouse (packaging/linux/fixtures), to see that the rule gives the
# person logged in the command interface and nothing else.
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

# The udev rule, as this distribution's udev reads it. umockdev puts a recording of the mouse
# where udev looks for devices, so no mouse is needed and none here is touched. udev's syntax
# check is not enough: 0.1.0's rule was valid and matched nothing on udev 257 and older.
mock=yes
case "$kind" in
  deb) apt-get install -y -qq --no-install-recommends udev umockdev > /dev/null ;;
  rpm)
    if grep -q 'platform:el' /etc/os-release; then
      mock=no # RHEL 9's kin have no umockdev. Debian 12 has the same udev, 252.
    else
      dnf install -y -q systemd-udev umockdev > /dev/null 2>&1
    fi
    ;;
  zypper) zypper --non-interactive --quiet install --no-recommends udev umockdev libumockdev-preload0 > /dev/null ;;
  arch) pacman -S --noconfirm umockdev > /dev/null ;;
esac
if [ "$mock" = yes ]; then
  mouse() { umockdev-run -d /mouse.umockdev -- "$@"; }
  # <node>: the interface number it belongs to, then the tags udev's rules give it.
  node() {
    echo "$(mouse cat "/sys/class/hidraw/$1/device/../bInterfaceNumber")" \
      "$(mouse udevadm test "/sys/class/hidraw/$1" 2>&1 | sed -n 's/^ *CURRENT_TAGS=//p')"
  }
  [ "$(mouse ls /sys/class/hidraw | xargs)" = "hidraw1 hidraw2 hidraw3" ] \
    || fail "udev isn't looking at the recorded mouse: it sees $(mouse ls /sys/class/hidraw | xargs)"
  [[ "$(node hidraw2)" == "01 "*:uaccess:* ]] \
    || fail "the udev rule doesn't give the person logged in the command interface (udev $(udevadm --version): $(node hidraw2))"
  for other in hidraw1 hidraw3; do
    [[ "$(node "$other")" != *:uaccess:* ]] || fail "the udev rule also opens the mouse's interface $(node "$other")"
  done
  ok "udev $(udevadm --version) gives the person logged in the command interface, and only that"
else
  echo "skip  the udev rule: no umockdev for this distribution"
fi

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
  docker run --rm -v "$packages:/packages:ro" -v "$work/inside.sh:/inside.sh:ro" \
    -v "$root/packaging/linux/fixtures/ducky-secret-m-retro.umockdev:/mouse.umockdev:ro" "$2" \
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
