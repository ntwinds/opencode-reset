#requires -Version 5.1
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$outZip = Join-Path $root "opencode-warp-bypass-github-source.zip"
$staging = Join-Path $env:TEMP "ocb-github-$([guid]::NewGuid().ToString('n'))"
$dest = Join-Path $staging "opencode-warp-bypass"

function Copy-TreeFiltered {
    param([string]$From, [string]$To, [string[]]$ExcludeDirNames)
    $null = New-Item -ItemType Directory -Path $To -Force
    Get-ChildItem -LiteralPath $From -Force | ForEach-Object {
        if ($_.PSIsContainer) {
            if ($ExcludeDirNames -contains $_.Name) { return }
            Copy-TreeFiltered $_.FullName (Join-Path $To $_.Name) $ExcludeDirNames
        } else {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $To $_.Name) -Force
        }
    }
}

$null = New-Item -ItemType Directory -Path $dest -Force

foreach ($name in @(
        "README.md", "LICENSE", ".gitignore", "build-exe.ps1", "pack-github-source.ps1"
        "warp-common.ps1", "reset-free-limit.ps1", "install-opencode-desktop-ui.ps1"
        "setup-opencode-unlimited.ps1", "configure-warp-opencode.ps1"
    )) {
    $src = Join-Path $root $name
    if (Test-Path $src) { Copy-Item $src (Join-Path $dest $name) -Force }
}

Copy-TreeFiltered (Join-Path $root "OpenCodeWarpBypass") (Join-Path $dest "OpenCodeWarpBypass") @("bin", "obj")
Copy-TreeFiltered (Join-Path $root "plugins") (Join-Path $dest "plugins") @("node_modules")
Copy-TreeFiltered (Join-Path $root "scripts") (Join-Path $dest "scripts") @()
Copy-TreeFiltered (Join-Path $root "wallpapers") (Join-Path $dest "wallpapers") @()
Copy-TreeFiltered (Join-Path $root ".github") (Join-Path $dest ".github") @()

if (Test-Path $outZip) { Remove-Item $outZip -Force }
Compress-Archive -Path $dest -DestinationPath $outZip -Force
Remove-Item $staging -Recurse -Force
Write-Host $outZip