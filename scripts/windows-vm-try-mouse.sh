#!/bin/bash
# Hands the Ducky Secret M Retro plugged into this machine to a libvirt Windows guest, works
# Retroglow's window there as a person would, and photographs the mouse with a webcam after
# each step, so that "it works on Windows" is something that was seen. The mouse comes back
# to this machine at the end, however the script ends.
#
#   scripts/windows-vm-try-mouse.sh [out-dir]       (default: build/windows-vm/mouse)
#
# First put a build in the guest: scripts/windows-vm-try.sh <CI run id>.
#
#   VM, VM_EXEC, VM_USER   as for windows-vm-try.sh
#   CAMERA   the webcam (default /dev/video0)
#   CROP     the part of its picture the mouse is in, as left,top,right,bottom (default: all
#            of it). Only that part of any picture is kept.
#   NO_MOUSE=1   stop before the mouse is handed over: a check that the window can be
#            started and worked in the guest.
#
# While this runs the mouse is the guest's, and does not move this machine's pointer. What
# the window is told to do is saved in the mouse as always; the lighting mode and the DPI
# step it had are put back at the end. Needs virsh, ffmpeg and Python's Pillow.
set -euo pipefail
trap 'echo "windows-vm-try-mouse.sh: stopped at line $LINENO" >&2' ERR

root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/windows-vm/mouse}"
vm="${VM:-hadrian-win}"
vm_exec="${VM_EXEC:-$HOME/Projects/server-windows-vm/scripts/windows-vm/vm-exec.sh}"
user="${VM_USER:-daniel}"
camera="${CAMERA:-/dev/video0}"
crop="${CROP:-}"
virsh=(virsh -c qemu:///system)

mice="$(lsusb -d 3233:000b | wc -l)"
if [[ "$mice" != 1 ]]; then
  echo "Expected one Ducky Secret M Retro plugged into this machine, found $mice" >&2
  exit 1
fi
mkdir -p "$out"
rm -f "$out"/*.jpg "$out"/window.png
work="$(mktemp -d)"
cat > "$work/mouse.xml" << 'XML'
<hostdev mode='subsystem' type='usb' managed='yes'>
  <source><vendor id='0x3233'/><product id='0x000b'/></source>
</hostdev>
XML

attached=""
give_back() {
  if [[ -n "$attached" ]]; then
    "${virsh[@]}" detach-device "$vm" "$work/mouse.xml" --live > /dev/null || echo "Could not take the mouse back from $vm: virsh detach-device $vm <the hostdev> --live" >&2
    attached=""
  fi
}
trap 'tell quit > /dev/null 2>&1 || true; give_back; rm -rf "$work"' EXIT

# What works the window, on the user's desktop in the guest: it takes one command at a time
# from a file and answers in another. The guest agent runs as the system and has no desktop.
cat > "$work/drive.ps1" << 'PS'
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$element = [System.Windows.Automation.AutomationElement]
$type = [System.Windows.Automation.ControlType]
$selection = [System.Windows.Automation.SelectionItemPattern]::Pattern
function Having($property, $value) { New-Object System.Windows.Automation.PropertyCondition($property, $value) }
function Retroglow { $element::RootElement.FindFirst('Children', (Having $element::NameProperty 'Retroglow')) }
function Every($kind) {
    $window = Retroglow
    if (-not $window) { throw 'Retroglow has no window' }
    @($window.FindAll('Descendants', (Having $element::ControlTypeProperty $kind)))
}
function State {
    $radios = Every $type::RadioButton
    $chosen = $radios | Where-Object { $_.GetCurrentPattern($selection).Current.IsSelected } | ForEach-Object { $_.Current.Name }
    $usable = $radios | Where-Object { $_.Current.IsEnabled } | ForEach-Object { $_.Current.Name }
    $slider = Every $type::Slider | Select-Object -First 1
    $brightness = $slider.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value
    'texts=' + ((Every $type::Text | ForEach-Object { $_.Current.Name } | Where-Object { $_ }) -join ' | ')
    'chosen=' + ($chosen -join ' | ')
    'usable=' + ($usable -join ' | ')
    "brightness=$brightness"
}
while ($true) {
    Start-Sleep -Milliseconds 200
    if (-not (Test-Path C:\rg\command.txt)) { continue }
    $command = (Get-Content C:\rg\command.txt -Raw).Trim()
    Remove-Item C:\rg\command.txt
    $verb, $rest = $command -split ' ', 2
    try {
        $answer = switch ($verb) {
            'state' { State }
            'choose' {
                $radio = Every $type::RadioButton | Where-Object { $_.Current.Name -eq $rest } | Select-Object -First 1
                if (-not $radio) { throw "no radio button called $rest" }
                $radio.GetCurrentPattern($selection).Select()
                "chose $rest"
            }
            'brightness' {
                $slider = Every $type::Slider | Select-Object -First 1
                $slider.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue([double]$rest)
                "brightness set to $rest"
            }
            'quit' { 'bye' }
            default { throw "unknown command $verb" }
        }
    }
    catch { $answer = "error=$_" }
    Set-Content C:\rg\answer.tmp $answer
    Move-Item -Force C:\rg\answer.tmp C:\rg\answer.txt
    if ($verb -eq 'quit') { break }
}
PS

# Sends the driver one command and prints its answer.
tell() {
  "$vm_exec" "$vm" "
    Remove-Item C:\\rg\\answer.txt -ErrorAction SilentlyContinue
    Set-Content C:\\rg\\command.tmp '$1'
    Move-Item -Force C:\\rg\\command.tmp C:\\rg\\command.txt
    foreach (\$try in 1..100) {
      if (Test-Path C:\\rg\\answer.txt) { Get-Content C:\\rg\\answer.txt; exit 0 }
      Start-Sleep -Milliseconds 200
    }
    'error=the driver did not answer'
  " | tr -d '\r'
}
# One line of the window's state: texts, chosen, usable or brightness.
state() { tell state | sed -n "s/^$1=//p"; }

# Photographs the mouse: `shots` pictures half a second apart, cut to the crop, and how
# bright the brightest hundredth of each is (0 to 255). After the one called "off", also
# how many points of each are clearly brighter than in that one.
look() {
  local name="$1" shots="${2:-1}"
  ffmpeg -hide_banner -loglevel error -y -f v4l2 -input_format mjpeg -video_size 1280x720 -i "$camera" \
    -vf "select=gte(n\,12),fps=2" -frames:v "$shots" "$work/frame-%02d.jpg"
  python3 - "$work" "$out" "$name" "$crop" << 'PY'
import glob, os, sys
from PIL import Image

work, out, name, crop = sys.argv[1:]
levels, lit = [], []
# Once there is a picture of the mouse with its lights off, the others are held against it.
off = os.path.join(out, "off.jpg")
dark = Image.open(off).convert("L") if os.path.exists(off) and name != "off" else None
frames = sorted(glob.glob(os.path.join(work, "frame-*.jpg")))
for index, path in enumerate(frames, 1):
    image = Image.open(path).convert("RGB")
    if crop:
        image = image.crop(tuple(int(edge) for edge in crop.split(",")))
    image.save(os.path.join(out, f"{name}-{index:02d}.jpg" if len(frames) > 1 else f"{name}.jpg"), quality=90)
    luma = sorted(image.convert("L").getdata())
    top = luma[-max(1, len(luma) // 100):]
    levels.append(round(sum(top) / len(top)))
    if dark:
        lit.append(sum(1 for now, then in zip(image.convert("L").getdata(), dark.getdata()) if now - then >= 40))
    os.remove(path)
print(f"{name:<20} brightest hundredth: {' '.join(str(level) for level in levels)}")
if lit:
    print(f"{'':<20} points brighter than with the lights off: {' '.join(str(count) for count in lit)}")
PY
}

echo "== Before: the mouse on this machine"
look before

# The window starts again with the settings it comes with, so that a mouse it is handed is
# left as it is until the window is told otherwise.
"$vm_exec" "$vm" "
  \$app = Get-Item 'C:\\rg\\Retroglow-*-x64\\Retroglow.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not \$app) { 'No build of Retroglow in the guest: run scripts/windows-vm-try.sh first'; exit 1 }
  Get-Process Retroglow, retroglow-engine -ErrorAction SilentlyContinue | Stop-Process -Force
  # A driver left by a run that was stopped. This script's own text names the file too.
  Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" |
    Where-Object { \$_.ProcessId -ne \$PID -and \$_.CommandLine -match '-File C:\\\\rg\\\\drive\\.ps1' } |
    ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }
  Start-Sleep 1
  Remove-Item \"\$env:SystemDrive\\Users\\$user\\AppData\\Roaming\\Retroglow\\settings.conf\" -ErrorAction SilentlyContinue
  icacls C:\\rg /grant '${user}:(OI)(CI)F' | Out-Null
  Remove-Item C:\\rg\\command.txt, C:\\rg\\answer.txt -ErrorAction SilentlyContinue
  \$ErrorActionPreference = 'Continue'
  schtasks /create /tn RetroglowTry /tr \$app.FullName /sc once /st 00:00 /ru $user /it /f 2>&1 | Out-Null
  schtasks /run /tn RetroglowTry | Out-Null
  \$ErrorActionPreference = 'Stop'
  [IO.File]::WriteAllBytes('C:\\rg\\drive.ps1', [Convert]::FromBase64String('$(base64 -w0 "$work/drive.ps1")'))
  \$ErrorActionPreference = 'Continue'
  schtasks /create /tn RetroglowDrive /tr 'powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File C:\\rg\\drive.ps1' /sc once /st 00:00 /ru $user /it /f 2>&1 | Out-Null
  schtasks /run /tn RetroglowDrive | Out-Null
"
# The guest's screen may be asleep.
"${virsh[@]}" send-key "$vm" KEY_LEFTSHIFT > /dev/null
echo "== The window before it has a mouse"
for _ in $(seq 30); do
  sleep 2
  state texts | grep -q "No mouse connected" && break
done
tell state
if [[ -n "${NO_MOUSE:-}" ]]; then
  exit 0
fi

echo "== Handing the mouse to $vm"
"${virsh[@]}" attach-device "$vm" "$work/mouse.xml" --live > /dev/null
attached=yes
connected=""
for _ in $(seq 30); do
  sleep 2
  if state texts | grep -q "Mouse connected"; then
    connected=yes
    break
  fi
done
tell state
if [[ -z "$connected" ]]; then
  echo "FAIL  the window never said a mouse was connected" >&2
  "$vm_exec" "$vm" "Get-PnpDevice -PresentOnly | Where-Object { \$_.InstanceId -match 'VID_3233' } | Format-Table -AutoSize Status, FriendlyName, InstanceId | Out-String -Width 200" || true
  exit 1
fi

lightings="Color cycle|On click|Off|Breathe|Steady|Custom color"
was_lighting="$(state chosen | tr '|' '\n' | sed 's/^ *//; s/ *$//' | grep -Ex "$lightings" | head -1)"
was_step="$(state chosen | tr '|' '\n' | sed 's/^ *//; s/ *$//' | grep -Evx "$lightings" | head -1)"
echo "The mouse came with lighting \"$was_lighting\" and DPI step \"$was_step\""

step() {
  echo "== $1"
  tell "$2"
  sleep 3
}
step "Off" "choose Off"
look off
step "Steady" "choose Steady"
look steady
step "Breathe" "choose Breathe"
look breathe 12
step "Custom color, brightness 100" "choose Custom color"
tell "brightness 100" > /dev/null
sleep 2
look custom-100
step "Custom color, brightness 20" "brightness 20"
look custom-20
step "Custom color, brightness 100 again" "brightness 100"
look custom-100-again

other_step="$(state usable | tr '|' '\n' | sed 's/^ *//; s/ *$//' | grep -Evx "$lightings" | grep -vx "$was_step" | head -1)"
step "DPI step $other_step" "choose $other_step"
echo "Step in use now: $(state chosen | tr '|' '\n' | sed 's/^ *//; s/ *$//' | grep -Evx "$lightings" | head -1)"

"${virsh[@]}" screenshot "$vm" "$work/screen.ppm" > /dev/null
python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$work/screen.ppm" "$out/window.png"

echo "== Putting back what the mouse came with"
tell "choose $was_step"
sleep 2
tell "choose $was_lighting"
sleep 3
tell state
look restored

"$vm_exec" "$vm" "
  Get-Process Retroglow, retroglow-engine -ErrorAction SilentlyContinue |
    Select-Object Name, @{n='WorkingSet_MB';e={[int](\$_.WorkingSet64/1MB)}}, @{n='Private_MB';e={[int](\$_.PrivateMemorySize64/1MB)}} |
    Format-Table -AutoSize | Out-String -Width 200
  \$log = \"\$env:SystemDrive\\Users\\$user\\AppData\\Local\\Temp\\retroglow-crash.log\"
  if (Test-Path \$log) { 'The app wrote a crash log:'; Get-Content \$log | Select-Object -First 15 }
"
tell quit > /dev/null
"$vm_exec" "$vm" "\$ErrorActionPreference = 'Continue'; schtasks /delete /tn RetroglowDrive /f 2>&1 | Out-Null" || true

echo "== Taking the mouse back"
give_back
for _ in $(seq 20); do
  sleep 1
  if grep -qs "HID_ID=0003:00003233:0000000B" /sys/class/hidraw/*/device/uevent; then
    echo "The mouse is this machine's again"
    break
  fi
done
sleep 2
look after
echo "Pictures and the window are in $out"
