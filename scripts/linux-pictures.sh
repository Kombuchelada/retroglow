#!/bin/bash
# Takes the pictures of the Linux window that the README and the site show, as it looks on
# KDE Plasma: the window from the .rpm scripts/linux-packages.sh built, run in a Fedora
# container with Plasma's Breeze style, on a screen that exists only in memory.
#
#   ./scripts/linux-pictures.sh [packages-dir] [out-dir]
#       (defaults: build/linux-packages and docs/images)
#
# The engine behind each picture is a stand-in script that says what a real one would, so no
# mouse is needed and none is touched: a container has no hidraw nodes anyway. Needs docker.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
packages="$(realpath "${1:-$root/build/linux-packages}")"
out="${2:-$root/docs/images}"
mkdir -p "$out"
out="$(realpath "$out")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cat > "$work/inside.sh" <<'INSIDE'
set -euo pipefail
dnf install -y -q /packages/retroglow-*."$(uname -m)".rpm plasma-breeze xorg-x11-server-Xvfb ImageMagick \
  google-noto-sans-fonts > /dev/null 2>&1

Xvfb :7 -screen 0 1000x900x24 > /dev/null 2>&1 &
export DISPLAY=:7 QT_STYLE_OVERRIDE=breeze HOME=/tmp/home
mkdir -p "$HOME"
sleep 1

# picture <name> <engine line>…: the window with an engine that says those lines.
picture() {
  local name="$1" folder
  shift
  folder="$(mktemp -d)"
  cp /usr/bin/retroglow "$folder/"
  { echo '#!/bin/sh'; echo "cat <<'LINES'"; printf '%s\n' "$@"; echo LINES; echo 'exec cat > /dev/null'; } > "$folder/retroglow-engine"
  chmod +x "$folder/retroglow-engine"
  "$folder/retroglow" > /dev/null 2>&1 &
  local window=$!
  sleep 3
  # With no window manager the window sits at the corner of the screen, which is black
  # around it: trimming the black leaves the window.
  import -window root -trim +repage "/out/$name.png"
  kill "$window"
  wait "$window" 2> /dev/null || true
  echo "Wrote $name.png ($(identify -format '%wx%h' "/out/$name.png"))"
}

connected="status connected=yes firmware=V1.00.07 mode=breathe step=2 dpi=400,800,1200,1600,2400,3200,5000"
picture linux-window "settings custom=on color=00FFFF brightness=80 indicator=dpi helper=on" "$connected"
picture linux-window-modes "settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off" "$connected"
chown "$OWNER" /out/linux-window.png /out/linux-window-modes.png
INSIDE

docker run --rm --env "OWNER=$(id -u):$(id -g)" -v "$packages:/packages:ro" -v "$work/inside.sh:/inside.sh:ro" -v "$out:/out" \
  fedora:latest bash /inside.sh
