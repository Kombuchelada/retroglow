# Builds Retroglow for Windows into build\windows\Retroglow-<version>-<arch>: the window
# (WinUI 3, windows\App), the engine it runs (Rust, engine\) beside it, and .NET and the
# Windows App SDK with them, so the folder runs as it is. Runs on Windows with the .NET SDK
# and rustup.
#
#   scripts\windows-app.ps1 [-Arch x64|arm64] [-Zip]
#
#   -Zip   also write build\windows\Retroglow-<version>-<arch>.zip, for a GitHub release
param(
    [ValidateSet('x64', 'arm64')][string]$Arch = 'x64',
    [switch]$Zip
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$target = @{ x64 = 'x86_64-pc-windows-msvc'; arm64 = 'aarch64-pc-windows-msvc' }[$Arch]
# The one place the version is written.
$version = (Select-String -Path "$root\engine\Cargo.toml" -Pattern '^version = "(.*)"$' |
        Select-Object -First 1).Matches.Groups[1].Value
if (-not $version) { throw 'No version in engine\Cargo.toml' }

Push-Location "$root\engine"
try {
    rustup target add $target | Out-Null
    cargo build --release --locked --target $target
    if ($LASTEXITCODE) { throw 'The engine did not build' }
}
finally { Pop-Location }
$engine = "$root\engine\target\$target\release\retroglow-engine.exe"

$out = "$root\build\windows\Retroglow-$version-$Arch"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
dotnet publish "$root\windows\App\Retroglow.csproj" -c Release -r "win-$Arch" "-p:Platform=$Arch" `
    "-p:RetroglowEngine=$engine" -o $out
if ($LASTEXITCODE) { throw 'The window did not build' }
foreach ($file in 'Retroglow.exe', 'retroglow-engine.exe') {
    if (-not (Test-Path "$out\$file")) { throw "$file is missing from $out" }
}
Write-Host "Built $out"

if ($Zip) {
    $archive = "$out.zip"
    if (Test-Path $archive) { Remove-Item -Force $archive }
    Compress-Archive -Path $out -DestinationPath $archive
    Write-Host "Wrote $archive"
}
