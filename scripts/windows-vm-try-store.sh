#!/bin/bash
# Tries the Microsoft Store package of Retroglow in a libvirt Windows guest, as far as it
# can be tried without the Store: takes the .msix a CI run kept, unpacks it in the guest at
# C:\rg-store, registers it for the logged-in user as a package (which needs no signature,
# and needs Windows' developer mode, which this turns on in the guest), starts it from the
# Start menu's entry, and through the window's own checkbox turns the login helper's startup
# task on and off again. It prints what happened and writes a picture of the guest's screen.
#
#   scripts/windows-vm-try-store.sh <CI run id> [out.png]
#       (default out.png: build/windows-vm/store.png)
#
# The window gets a stand-in engine that says a mouse is there, so the checkbox can be
# used with no mouse in the guest. The engine itself is run once under the helper's name,
# outside the package, to see that it takes that name to mean "be the helper".
#
#   VM, VM_EXEC, VM_USER   as for scripts/windows-vm-try.sh
#
# What it looks for, and fails without:
#   - the package registers, and its window opens as that package's program
#   - the startup task is off at first, on after the checkbox is ticked, off after it is cleared
#   - the engine, run as retroglow-helper.exe with no settings, waits a few seconds as a
#     helper does before it finds it isn't wanted, where the engine by its own name prints
#     its help and ends at once
# Needs gh, virsh, curl and Python's Pillow.
set -euo pipefail
trap 'echo "windows-vm-try-store.sh: stopped at line $LINENO" >&2' ERR

run="${1:?usage: scripts/windows-vm-try-store.sh <CI run id> [out.png]}"
root="$(cd "$(dirname "$0")/.." && pwd)"
picture="${2:-$root/build/windows-vm/store.png}"
vm="${VM:-hadrian-win}"
vm_exec="${VM_EXEC:-$HOME/Projects/server-windows-vm/scripts/windows-vm/vm-exec.sh}"
user="${VM_USER:-daniel}"
port=8765

work="$(mktemp -d)"
server=""
trap '[[ -n "$server" ]] && kill "$server" 2> /dev/null; rm -rf "$work"' EXIT

gh run download "$run" --repo Kombuchelada/retroglow -n Retroglow-windows-x64-store-unsigned -D "$work/package"
package="$(cd "$work/package" && echo Retroglow-*.msix)"
# A package is a zip, and the guest's own unzip goes by the name.
mv "$work/package/$package" "$work/package.zip"
echo "Package: $package, $(du -h "$work/package.zip" | cut -f1)"

# What runs in the guest as the system: unpack, and start the user's part on the desktop.
cat > "$work/system.ps1" << 'PS'
param([string]$From, [string]$User)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Registering a package from a folder is a developer's feature.
reg add 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' /v AllowDevelopmentWithoutDevLicense /t REG_DWORD /d 1 /f | Out-Null
Get-Process Retroglow, retroglow-engine, retroglow-helper -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 2
# The folder is cleared by the user's part, which first has to take the old package away.
New-Item -ItemType Directory -Force C:\rg-store | Out-Null
Remove-Item C:\rg-store\done, C:\rg-store\log.txt -ErrorAction SilentlyContinue
Invoke-WebRequest "$From/package.zip" -OutFile C:\rg-store\package.zip
Invoke-WebRequest "$From/user.ps1" -OutFile C:\rg-store\user.ps1
# Let the user write here.
icacls C:\rg-store /grant "${User}:(OI)(CI)F" /T | Out-Null
# schtasks warns, on standard error, that the time it is given has passed; that is no failure.
$ErrorActionPreference = 'Continue'
schtasks /create /tn RetroglowTryStore /tr 'powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File C:\rg-store\user.ps1' /sc once /st 00:00 /ru $User /it /f 2>&1 | Out-Null
schtasks /run /tn RetroglowTryStore | Out-Null
PS

# What runs on the user's desktop.
cat > "$work/user.ps1" << 'PS'
$ErrorActionPreference = 'Stop'
$log = 'C:\rg-store\log.txt'
function Say([string]$line) { Add-Content -Path $log -Value $line }
$failed = $false
function Check([bool]$ok, [string]$what) {
    if ($ok) { Say "ok    $what" } else { Say "FAIL  $what"; $script:failed = $true }
}
try {
    Get-AppxPackage Kombuchelada.Retroglow | Remove-AppxPackage
    if (Test-Path C:\rg-store\app) { Remove-Item -Recurse -Force C:\rg-store\app }
    # Not Expand-Archive, which takes the square brackets in one of the names for a pattern.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory('C:\rg-store\package.zip', 'C:\rg-store\app')
    # What only a packed package has.
    Get-ChildItem C:\rg-store\app -Force | Where-Object { $_.Name -in 'AppxBlockMap.xml', 'AppxSignature.p7x', '[Content_Types].xml' } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }

    # The engine by its two names, outside the package and with settings of its own, so
    # it finds no one who wants a helper.
    $scratch = 'C:\rg-store\appdata'
    New-Item -ItemType Directory -Force $scratch | Out-Null
    $env:APPDATA = $scratch
    $asEngine = Measure-Command { Start-Process C:\rg-store\app\retroglow-engine.exe -Wait }
    $asHelper = Measure-Command { Start-Process C:\rg-store\app\retroglow-helper.exe -Wait }
    Say ("The engine by its own name ended in {0:N1} s, as retroglow-helper.exe in {1:N1} s" -f $asEngine.TotalSeconds, $asHelper.TotalSeconds)
    Check ($asHelper.TotalSeconds -ge 4 -and $asHelper.TotalSeconds - $asEngine.TotalSeconds -ge 3) 'under the helper''s name the engine runs as the helper'
    $env:APPDATA = [Environment]::GetFolderPath('ApplicationData')

    # A stand-in engine for the window: it says a mouse is there, then listens.
    Remove-Item C:\rg-store\app\retroglow-engine.exe
    $said = 'settings custom=on color=00FFFF brightness=80 indicator=dpi helper=off',
        'status connected=yes firmware=V1.00.07 mode=static step=2 dpi=400,800,1200,1600,2400,3200,5000'
    $source = 'public static class StandIn { public static void Main() { ' +
        (($said | ForEach-Object { 'System.Console.Out.Write("' + $_ + '\n");' }) -join ' ') +
        ' System.Console.Out.Flush(); while (System.Console.In.ReadLine() != null) { } } }'
    Add-Type -TypeDefinition $source -OutputType ConsoleApplication -OutputAssembly C:\rg-store\app\retroglow-engine.exe

    Add-AppxPackage -Register C:\rg-store\app\AppxManifest.xml
    $package = Get-AppxPackage Kombuchelada.Retroglow
    Check ($null -ne $package) "the package registers: $($package.PackageFullName)"

    # Where Windows keeps a startup task's state: 0 off, 1 turned off by the user, 2 on.
    $key = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\$($package.PackageFamilyName)\RetroglowHelper"
    function State { (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).State }

    Start-Process "shell:AppsFolder\$($package.PackageFamilyName)!App"
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $automation = [System.Windows.Automation.AutomationElement]
    $named = New-Object System.Windows.Automation.PropertyCondition($automation::NameProperty, 'Retroglow')
    $isCheckBox = New-Object System.Windows.Automation.PropertyCondition($automation::ControlTypeProperty, [System.Windows.Automation.ControlType]::CheckBox)
    $box = $null
    foreach ($try in 1..30) {
        Start-Sleep 2
        $window = $automation::RootElement.FindFirst('Children', $named)
        if ($window) { $box = $window.FindFirst('Descendants', $isCheckBox) }
        if ($box) { break }
    }
    Check ($null -ne $box) 'the window opens, with its checkbox'
    $running = Get-Process Retroglow -ErrorAction SilentlyContinue | Select-Object -First 1
    Check ($running -and $running.Path -like 'C:\rg-store\app\*') "the window is the package's program: $($running.Path)"
    Say ("Retroglow.exe uses {0} MB (working set), {1} MB private" -f [int]($running.WorkingSet64 / 1MB), [int]($running.PrivateMemorySize64 / 1MB))

    $before = State
    Check ($before -eq 0) "the startup task is off at first (state $before)"
    $toggle = $box.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
    $toggle.Toggle()
    Start-Sleep 4
    $on = State
    Check ($on -eq 2) "ticking the checkbox turns the startup task on (state $on)"
    $toggle.Toggle()
    Start-Sleep 4
    $off = State
    Check ($off -eq 0) "clearing it turns the startup task off (state $off)"
    $crash = "$env:TEMP\retroglow-crash.log"
    if (Test-Path $crash) { Say 'The app wrote a crash log:'; Get-Content $crash | Select-Object -First 15 | ForEach-Object { Say $_ } }
}
catch {
    Say "FAIL  stopped: $_"
    Say $_.ScriptStackTrace
    $failed = $true
}
Set-Content C:\rg-store\done ($(if ($failed) { 'failed' } else { 'passed' }))
PS

# Each reads all of what virsh prints: ending early would stop virsh with a broken pipe,
# and with it this script.
bridge="$(virsh -c qemu:///system domiflist "$vm" | awk '($2 == "network" || $2 == "bridge") && !found { found = $3 } END { print found }')"
host="$(virsh -c qemu:///system net-dumpxml "$bridge" | awk -F"'" '/<ip address=/ && !found { found = $2 } END { print found }')"
python3 -m http.server --bind "$host" --directory "$work" "$port" > /dev/null 2>&1 &
server=$!
# Until it answers: the guest asks it for three files.
for _ in $(seq 50); do
  curl -fs -o /dev/null "http://$host:$port/" && break
  sleep 0.2
done

"$vm_exec" "$vm" "
  \$ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest http://$host:$port/system.ps1 -OutFile \$env:TEMP\\rg-store-system.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File \$env:TEMP\\rg-store-system.ps1 -From http://$host:$port -User $user
"

# The user's part says when it is done.
result=""
for _ in $(seq 40); do
  sleep 5
  result="$("$vm_exec" "$vm" "if (Test-Path C:\\rg-store\\done) { Get-Content C:\\rg-store\\done }" | tr -d '\r' | grep -E '^(passed|failed)$' || true)"
  [[ -n "$result" ]] && break
done
"$vm_exec" "$vm" "if (Test-Path C:\\rg-store\\log.txt) { Get-Content C:\\rg-store\\log.txt }"

mkdir -p "$(dirname "$picture")"
# A guest left alone turns its screen off; a tap of Shift turns it back on.
virsh -c qemu:///system send-key "$vm" KEY_LEFTSHIFT > /dev/null
sleep 3
virsh -c qemu:///system screenshot "$vm" "$work/screen.ppm" > /dev/null
python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$work/screen.ppm" "$picture"
echo "Wrote $picture"

if [[ "$result" != passed ]]; then
  echo "The Store package did not pass in the guest (${result:-no answer in time})" >&2
  exit 1
fi
echo "The Store package passed in the guest."
