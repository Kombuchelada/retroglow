#!/bin/bash
# Renders docs/images/social-preview.png (1280x640): the picture the site names as its
# og:image, and the one to upload as the repository's social preview. It is drawn from the
# page below with the icon, the Linux window's picture and the site's font, by a headless
# Chrome or Chromium (set CHROME to choose one). Run it after changing any of those, or the
# words here, and commit the result. pngquant, if it's installed, shrinks the picture.
#   scripts/render-social-preview.sh [out.png]   default: docs/images/social-preview.png
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/docs/images/social-preview.png}"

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
cp "$root/assets/icon.svg" "$root/docs/images/linux-window.png" "$root/site/kit/fonts/archivo-latin.woff2" "$work/"
cat > "$work/preview.html" << 'HTML'
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<style>
  @font-face {
    font-family: "Archivo";
    src: url("archivo-latin.woff2") format("woff2");
    font-weight: 100 900;
    font-stretch: 62% 125%;
  }
  html, body { margin: 0; width: 1280px; height: 640px; overflow: hidden; }
  body {
    position: relative;
    background: linear-gradient(180deg, #2b2d3e 0%, #13141c 100%);
    color: #ffffff;
    font-family: "Archivo", sans-serif;
  }
  .text { position: absolute; left: 80px; top: 112px; width: 580px; }
  .name { display: flex; align-items: center; gap: 22px; font-size: 68px; font-weight: 850; font-stretch: 115%; line-height: 1; }
  /* icon.svg has a transparent margin around its tile; the negative margin cancels it so
     the tile lines up with the text. */
  .name img { width: 140px; height: 140px; margin: -14px; }
  .tagline { margin: 48px 0 0; font-size: 43px; font-weight: 760; font-stretch: 108%; line-height: 1.14; }
  .sub { margin: 26px 0 0; font-size: 27px; line-height: 1.35; color: #cdd2d9; }
  .window { position: absolute; right: 72px; top: 96px; width: 504px; border-radius: 8px; box-shadow: 0 24px 60px rgb(0 0 0 / 0.6); }
  /* Decorative only: the light under the mouse. */
  .glow { position: absolute; left: 0; right: 0; bottom: 0; height: 14px; background: #ff7a2a; }
</style>
<div class="text">
  <div class="name"><img src="icon.svg" alt="">Retroglow</div>
  <p class="tagline">Lighting and DPI control for the Ducky Secret M Retro mouse</p>
  <p class="sub">A small native app for Linux, macOS and Windows. Free and open source.</p>
</div>
<img class="window" src="linux-window.png" alt="">
<div class="glow"></div>
</html>
HTML

"$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --user-data-dir="$work/profile" --no-first-run --allow-file-access-from-files \
  --virtual-time-budget=5000 --window-size=1280,640 --screenshot="$work/preview.png" \
  "file://$work/preview.html" 2> /dev/null

if command -v pngquant > /dev/null; then
  pngquant --force --skip-if-larger --quality 80-100 --output "$work/preview.png" -- "$work/preview.png" || true
fi

# A PNG's width and height are the two four-byte numbers that follow its 16-byte start.
size="$(od -An -tu1 -j16 -N8 "$work/preview.png" | awk '{ print $1 * 16777216 + $2 * 65536 + $3 * 256 + $4, $5 * 16777216 + $6 * 65536 + $7 * 256 + $8 }')"
if [[ "$size" != "1280 640" ]]; then
  echo "Expected 1280x640, got $size" >&2
  exit 1
fi
mkdir -p "$(dirname "$out")"
cp "$work/preview.png" "$out"
echo "Wrote $out ($(($(wc -c < "$out") / 1024)) KB)"
