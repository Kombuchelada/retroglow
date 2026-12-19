#!/bin/bash
# Tries a Windows build of Retroglow in a libvirt Windows guest: takes the build a CI run
# kept, puts it in the guest at C:\rg, runs it on the guest's desktop, and writes a picture
# of the guest's screen and what its processes are using.
#
#   scripts/windows-vm-try.sh <CI run id> [out.png] [engine line …]
#       (default out.png: build/windows-vm/screen.png)
#
# Given engine lines, the window gets a stand-in engine that says them and then listens, in
# place of the real one, and the picture is of the window alone: this is how the pictures of
# the Windows window in docs/images are made, with no mouse in the guest.
#
#   VM        the guest (default hadrian-win). It must be running with someone logged in.
#   VM_EXEC   the script that runs PowerShell in it through the QEMU guest agent
#             (default ~/Projects/server-windows-vm/scripts/windows-vm/vm-exec.sh)
#   VM_USER   who is logged in at its desktop (default daniel)
#
# The build goes over the guest's own network from this machine, served for that moment
# only, on the address of the bridge the guest is on. Needs gh, virsh, zip and Python's Pillow.
set -euo pipefail
trap 'echo "windows-vm-try.sh: stopped at line $LINENO" >&2' ERR

run="${1:?usage: scripts/windows-vm-try.sh <CI run id> [out.png] [engine line …]}"
root="$(cd "$(dirname "$0")/.." && pwd)"
picture="${2:-$root/build/windows-vm/screen.png}"
shift $(( $# > 2 ? 2 : $# ))
# What a stand-in engine is to say, as a PowerShell array, or empty for the real engine.
lines=""
for line in "$@"; do
  lines+="'${line//\'/\'\'}',"
done
lines="${lines%,}"
vm="${VM:-hadrian-win}"
vm_exec="${VM_EXEC:-$HOME/Projects/server-windows-vm/scripts/windows-vm/vm-exec.sh}"
user="${VM_USER:-daniel}"
port=8765

work="$(mktemp -d)"
server=""
trap '[[ -n "$server" ]] && kill "$server" 2> /dev/null; rm -rf "$work"' EXIT

gh run download "$run" --repo Kombuchelada/retroglow -n Retroglow-windows-x64-unsigned -D "$work/app"
# The artifact holds the one folder, named for the version.
folder="$(cd "$work/app" && echo Retroglow-*-x64)"
(cd "$work/app" && zip -qr ../rg.zip "$folder")
echo "Build: $folder, $(du -sh "$work/app/$folder" | cut -f1) in $(find "$work/app/$folder" -type f | wc -l) files, $(du -h "$work/rg.zip" | cut -f1) zipped"

# Each reads all of what virsh prints: ending early would stop virsh with a broken pipe,
# and with it this script.
bridge="$(virsh -c qemu:///system domiflist "$vm" | awk '($2 == "network" || $2 == "bridge") && !found { found = $3 } END { print found }')"
host="$(virsh -c qemu:///system net-dumpxml "$bridge" | awk -F"'" '/<ip address=/ && !found { found = $2 } END { print found }')"
python3 -m http.server --bind "$host" --directory "$work" "$port" > /dev/null 2>&1 &
server=$!
# Until it answers: the guest asks it once.
for _ in $(seq 50); do
  curl -fs -o /dev/null "http://$host:$port/" && break
  sleep 0.2
done

# The screen before the window opens, to find the window by afterwards.
"$vm_exec" "$vm" 'Get-Process Retroglow, retroglow-engine -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2' || true
virsh -c qemu:///system screenshot "$vm" "$work/before.ppm" > /dev/null

"$vm_exec" "$vm" "
  \$ProgressPreference = 'SilentlyContinue'
  Get-Process Retroglow, retroglow-engine -ErrorAction SilentlyContinue | Stop-Process -Force
  Remove-Item -Recurse -Force C:\\rg, \$env:SystemDrive\\Users\\$user\\AppData\\Local\\Temp\\retroglow-crash.log -ErrorAction SilentlyContinue
  New-Item -ItemType Directory C:\\rg | Out-Null
  Invoke-WebRequest http://$host:$port/rg.zip -OutFile C:\\rg\\rg.zip
  Expand-Archive C:\\rg\\rg.zip C:\\rg
  Remove-Item C:\\rg\\rg.zip
  \$said = @($lines)
  if (\$said.Count) {
    # A stand-in engine, compiled here by the .NET that Windows comes with.
    Remove-Item 'C:\\rg\\$folder\\retroglow-engine.exe'
    \$source = 'public static class StandIn { public static void Main() { ' +
      ((\$said | ForEach-Object { 'System.Console.Out.Write(\"' + \$_ + '\\n\");' }) -join ' ') +
      ' System.Console.Out.Flush(); while (System.Console.In.ReadLine() != null) { } } }'
    Add-Type -TypeDefinition \$source -OutputType ConsoleApplication -OutputAssembly 'C:\\rg\\$folder\\retroglow-engine.exe'
  }
  # The guest agent runs as the system, with no desktop. A task runs it on the user's.
  schtasks /create /tn RetroglowTry /tr 'C:\\rg\\$folder\\Retroglow.exe' /sc once /st 00:00 /ru $user /it /f 2>&1 | Out-Null
  schtasks /run /tn RetroglowTry | Out-Null
  Start-Sleep 8
  Get-Process Retroglow, retroglow-engine -ErrorAction SilentlyContinue |
    Select-Object Name, @{n='WorkingSet_MB';e={[int](\$_.WorkingSet64/1MB)}}, @{n='Private_MB';e={[int](\$_.PrivateMemorySize64/1MB)}} |
    Format-Table -AutoSize | Out-String -Width 200
  \$log = \"\$env:SystemDrive\\Users\\$user\\AppData\\Local\\Temp\\retroglow-crash.log\"
  if (Test-Path \$log) { 'The app wrote a crash log:'; Get-Content \$log | Select-Object -First 15 }
"

mkdir -p "$(dirname "$picture")"
shot() { virsh -c qemu:///system screenshot "$vm" "$1" > /dev/null; }
if [[ -z "$lines" ]]; then
  shot "$work/screen.ppm"
  python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$work/screen.ppm" "$picture"
else
  # The window alone: what is on the screen now that wasn't before the window opened,
  # leaving out the taskbar, which gains the window's button. A first start can take a
  # while, so this looks until the window is there and has stopped changing.
  python3 - "$work/before.ppm" "$picture" "$vm" << 'PY'
import subprocess, sys, tempfile, time
from PIL import Image, ImageChops

before, picture, vm = sys.argv[1:]
before = Image.open(before).convert("RGB")
above_taskbar = (0, 0, before.width, before.height - 64)

def screen():
    with tempfile.NamedTemporaryFile(suffix=".ppm") as file:
        subprocess.run(["virsh", "-c", "qemu:///system", "screenshot", vm, file.name], check=True, stdout=subprocess.DEVNULL)
        return Image.open(file.name).convert("RGB")

def window(changed):
    """What changed takes in the window's shadow. The window is the rows and columns of it
    that are mostly the window's own light or dark surface, not the wallpaper."""
    gray = changed.convert("L")
    width, height = gray.size
    pixels = gray.load()
    # The surface is the commonest brightness in the middle of what changed.
    middle = gray.crop((width // 4, height // 4, 3 * width // 4, 3 * height // 4)).histogram()
    surface = max(range(256), key=middle.__getitem__)
    near = lambda x, y: abs(pixels[x, y] - surface) <= 12
    rows = [y for y in range(height) if sum(near(x, y) for x in range(width)) > width // 2]
    columns = [x for x in range(width) if sum(near(x, y) for y in range(height)) > height // 2]
    return changed.crop((columns[0], rows[0], columns[-1] + 1, rows[-1] + 1))


last = None
for _ in range(20):
    now = screen()
    box = ImageChops.difference(before.crop(above_taskbar), now.crop(above_taskbar)).getbbox()
    if box and last is not None and ImageChops.difference(last, now).getbbox() is None:
        window(now.crop(box)).save(picture)
        sys.exit(0)
    last = now
    time.sleep(2)
sys.exit("No window appeared on the guest's screen and stayed as it was")
PY
fi
echo "Wrote $picture"
