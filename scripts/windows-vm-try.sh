#!/bin/bash
# Tries a Windows build of Retroglow in a libvirt Windows guest: takes the build a CI run
# kept, puts it in the guest at C:\rg, runs it on the guest's desktop, and writes a picture
# of the guest's screen and what its processes are using.
#
#   scripts/windows-vm-try.sh <CI run id> [out.png]   (default: build/windows-vm/screen.png)
#
#   VM        the guest (default hadrian-win). It must be running with someone logged in.
#   VM_EXEC   the script that runs PowerShell in it through the QEMU guest agent
#             (default ~/Projects/server-windows-vm/scripts/windows-vm/vm-exec.sh)
#   VM_USER   who is logged in at its desktop (default daniel)
#
# The build goes over the guest's own network from this machine, served for that moment
# only, on the address of the bridge the guest is on. Needs gh, virsh, zip and Python's Pillow.
set -euo pipefail

run="${1:?usage: scripts/windows-vm-try.sh <CI run id> [out.png]}"
root="$(cd "$(dirname "$0")/.." && pwd)"
picture="${2:-$root/build/windows-vm/screen.png}"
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

bridge="$(virsh -c qemu:///system domiflist "$vm" | awk '$2 == "network" || $2 == "bridge" { print $3; exit }')"
host="$(virsh -c qemu:///system net-dumpxml "$bridge" | sed -n "s/.*<ip address='\([^']*\)'.*/\1/p" | head -n 1)"
python3 -m http.server --bind "$host" --directory "$work" "$port" > /dev/null 2>&1 &
server=$!
sleep 1

"$vm_exec" "$vm" "
  \$ProgressPreference = 'SilentlyContinue'
  Get-Process Retroglow, retroglow-engine -ErrorAction SilentlyContinue | Stop-Process -Force
  Remove-Item -Recurse -Force C:\\rg, \$env:SystemDrive\\Users\\$user\\AppData\\Local\\Temp\\retroglow-crash.log -ErrorAction SilentlyContinue
  New-Item -ItemType Directory C:\\rg | Out-Null
  Invoke-WebRequest http://$host:$port/rg.zip -OutFile C:\\rg\\rg.zip
  Expand-Archive C:\\rg\\rg.zip C:\\rg
  Remove-Item C:\\rg\\rg.zip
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
virsh -c qemu:///system screenshot "$vm" "$work/screen.ppm" > /dev/null
python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$work/screen.ppm" "$picture"
echo "Wrote $picture"
