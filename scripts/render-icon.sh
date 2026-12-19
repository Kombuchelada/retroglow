#!/bin/bash
# Renders assets/icon.svg, with its transparent corners, to the pictures made from it:
#   assets/icon.png                 1024x1024, the source of the Mac and Windows icons
#   docs/images/icon.png            256x256, for the README and the site
#   linux/resources/retroglow.png   128x128, the Linux window's own icon
#   packaging/linux/icons/retroglow-<size>.png   16 to 256, what the Linux packages install
#   windows/App/Assets/Retroglow.ico  the Windows window's and program's icon, 16 to 256
# Run it after editing icon.svg and commit them all. Uses a headless Chrome or Chromium
# (set CHROME to choose one) to draw, and Python's Pillow to resize.
#   scripts/render-icon.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
chrome="${CHROME:-}"
for candidate in chromium chromium-browser google-chrome "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"; do
  [[ -n "$chrome" ]] && break
  command -v "$candidate" > /dev/null && chrome="$candidate"
done
if [[ -z "$chrome" ]]; then
  echo "No Chrome or Chromium found; set CHROME" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$root/assets/icon.svg" "$work/icon.svg"
cat > "$work/icon.html" << 'HTML'
<!doctype html>
<style>html, body { margin: 0; background: transparent } img { display: block; width: 1024px; height: 1024px }</style>
<img src="icon.svg">
HTML

"$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --default-background-color=00000000 --user-data-dir="$work/profile" --no-first-run \
  --allow-file-access-from-files --window-size=1024,1024 --screenshot="$work/icon.png" \
  "file://$work/icon.html" 2> /dev/null

python3 - "$work/icon.png" "$root" << 'PY'
import sys
from PIL import Image

source, root = sys.argv[1:]
icon = Image.open(source).convert("RGBA")
# The corners must stay transparent, or the icon sits on a square in a dock or a taskbar.
if icon.size != (1024, 1024) or icon.getpixel((4, 4))[3] != 0:
    sys.exit(f"{source}: expected 1024x1024 with transparent corners")
for size, path in ((1024, "assets/icon.png"), (256, "docs/images/icon.png"), (128, "linux/resources/retroglow.png")):
    icon.resize((size, size), Image.LANCZOS).save(f"{root}/{path}", optimize=True)
    print(f"Wrote {path}")
for size in (16, 32, 48, 64, 128, 256):
    path = f"packaging/linux/icons/retroglow-{size}.png"
    icon.resize((size, size), Image.LANCZOS).save(f"{root}/{path}", optimize=True)
    print(f"Wrote {path}")
ico = "windows/App/Assets/Retroglow.ico"
icon.save(f"{root}/{ico}", sizes=[(size, size) for size in (16, 20, 24, 32, 40, 48, 64, 256)])
print(f"Wrote {ico}")
PY
