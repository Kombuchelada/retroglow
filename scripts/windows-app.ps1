# Builds Retroglow for Windows into build\windows\Retroglow-<version>-<arch>: the window
# (WinUI 3, windows\App), the engine it runs (Rust, engine\) beside it, and .NET and the
# Windows App SDK with them, so the folder runs as it is. Runs on Windows with the .NET SDK
# and rustup.
#
#   scripts\windows-app.ps1 [-Arch x64|arm64] [-Zip] [-Store]
#
#   -Zip     also write build\windows\Retroglow-<version>-<arch>.zip, for a GitHub release
#   -Store   build build\windows\Retroglow-<version>-<arch>.msix instead: the package for the
#            Microsoft Store, unsigned, since the Store signs what it is sent. What it says
#            of itself is windows\App\Store\Package.appxmanifest.
param(
    [ValidateSet('x64', 'arm64')][string]$Arch = 'x64',
    [switch]$Zip,
    [switch]$Store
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

# The folder and the package are built differently from the same project, and what one
# leaves behind confuses the other.
function Clear-Build {
    foreach ($left in "$root\windows\App\obj", "$root\windows\App\bin") {
        if (Test-Path $left) { Remove-Item -Recurse -Force $left }
    }
}

if ($Store) {
    # The Store takes versions of three numbers, with a fourth it keeps for itself.
    if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "The Store can't take version $version" }
    $stage = "$root\build\windows\store-$Arch"
    if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
    New-Item -ItemType Directory $stage | Out-Null
    # The same engine under the name that makes it the login helper: a startup task runs a
    # program with no arguments.
    Copy-Item $engine "$stage\retroglow-helper.exe"
    $manifest = [xml](Get-Content -Raw "$root\windows\App\Store\Package.appxmanifest")
    $manifest.Package.Identity.Version = "$version.0"
    $manifest.Save("$stage\Package.appxmanifest")

    Clear-Build
    dotnet publish "$root\windows\App\Retroglow.csproj" -c Release -r "win-$Arch" "-p:Platform=$Arch" `
        "-p:RetroglowEngine=$engine" "-p:RetroglowHelper=$stage\retroglow-helper.exe" `
        "-p:RetroglowAppxManifest=$stage\Package.appxmanifest" -p:WindowsPackageType=MSIX `
        -p:GenerateAppxPackageOnBuild=true -p:AppxPackageSigningEnabled=false -p:AppxBundle=Never `
        -p:UapAppxPackageBuildMode=SideloadOnly "-p:AppxPackageDir=$stage\packages\" -o "$stage\publish"
    if ($LASTEXITCODE) { throw 'The package did not build' }
    $built = @(Get-ChildItem "$stage\packages" -Recurse -Filter *.msix)
    if ($built.Count -ne 1) { throw "Expected one .msix under $stage\packages, found $($built.Count)" }
    $package = "$root\build\windows\Retroglow-$version-$Arch.msix"
    Copy-Item $built[0].FullName $package -Force

    # What must be in it, and what it must say.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($package)
    try {
        $names = $archive.Entries | ForEach-Object FullName
        foreach ($file in 'Retroglow.exe', 'retroglow-engine.exe', 'retroglow-helper.exe', 'resources.pri', 'AppxManifest.xml') {
            if ($names -notcontains $file) { throw "$file is missing from $package" }
        }
        $reader = [System.IO.StreamReader]::new($archive.GetEntry('AppxManifest.xml').Open())
        try { $said = [xml]$reader.ReadToEnd() } finally { $reader.Dispose() }
    }
    finally { $archive.Dispose() }
    $identity = $said.Package.Identity
    if ($identity.Version -ne "$version.0") { throw "The package says version $($identity.Version), not $version.0" }
    if ($identity.ProcessorArchitecture -ne $Arch) { throw "The package says it is for $($identity.ProcessorArchitecture), not $Arch" }
    $task = $said.Package.Applications.Application.Extensions.Extension |
        Where-Object Category -eq 'windows.startupTask'
    if ($task.Executable -ne 'retroglow-helper.exe' -or $task.StartupTask.TaskId -ne 'RetroglowHelper') {
        throw 'The package has no startup task for the login helper'
    }
    Write-Host ("Wrote $package, {0:N1} MB, as $($identity.Name) $($identity.Version) by $($identity.Publisher)" -f ((Get-Item $package).Length / 1MB))
    return
}

$out = "$root\build\windows\Retroglow-$version-$Arch"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
Clear-Build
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
