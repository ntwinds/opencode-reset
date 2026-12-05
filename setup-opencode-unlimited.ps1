#requires -Version 5.1
# Installs SofyanEkaFebriyanto/opc-ulmt (same stack as public OpenCode unlimited bypass repos).
# Source: https://github.com/SofyanEkaFebriyanto/opc-ulmt/blob/main/setup-windows.ps1

[CmdletBinding()]
param(
    [string]$Ref = $(if ($env:OPENCODE_UNLIMITED_REF) { $env:OPENCODE_UNLIMITED_REF } else { "main" }),
    [string]$Archive = $env:OPENCODE_UNLIMITED_ARCHIVE,
    [switch]$NoWarp,
    [switch]$NoPath,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Repo = if ($env:OPENCODE_UNLIMITED_REPO) { $env:OPENCODE_UNLIMITED_REPO } else { "SofyanEkaFebriyanto/opc-ulmt" }
$RefExplicit = $PSBoundParameters.ContainsKey("Ref") -or [bool]$env:OPENCODE_UNLIMITED_REF
$ArchiveExplicit = $PSBoundParameters.ContainsKey("Archive") -or [bool]$env:OPENCODE_UNLIMITED_ARCHIVE
$script:Root = ""
$script:NodeExe = ""
$script:Cli = ""

function Write-Ok($text) { Write-Host " [+] $text" -ForegroundColor Green }
function Write-Info($text) { Write-Host " $text" -ForegroundColor DarkGray }
function Write-Warn2($text) { Write-Host " [!] $text" -ForegroundColor Yellow }
function Fail($text) { Write-Host " [x] $text" -ForegroundColor Red; exit 1 }

function Show-Usage {
    Write-Host @"
opencode-unlimited setup for Windows (vendored from $Repo)

Usage:
  .\setup-opencode-unlimited.ps1

Options:
  -NoWarp   skip WARP + watcher
  -NoPath   do not edit user PATH
  -Help     this text
"@
}

function Test-NodeExe($exe) {
    if (-not $exe -or -not (Test-Path $exe)) { return $false }
    & $exe -e "const p=process.versions.node.split('.').map(Number);process.exit(p[0]>22||(p[0]===22&&p[1]>=5)?0:1)" *> $null
    return ($LASTEXITCODE -eq 0)
}

function Add-UserPath($dir) {
    if ($NoPath) { return }
    $userPath = [Environment]::GetEnvironmentVariable("PATH", "User")
    if ($null -eq $userPath) { $userPath = "" }
    if ($userPath -notlike "*$dir*") {
        $newPath = if ($userPath.Trim()) { $userPath.TrimEnd(";") + ";" + $dir } else { $dir }
        [Environment]::SetEnvironmentVariable("PATH", $newPath, "User")
        Write-Ok "added to user PATH: $dir"
    } else {
        Write-Info "already on user PATH: $dir"
    }
    if ($env:PATH -notlike "*$dir*") { $env:PATH = $dir + ";" + $env:PATH }
}

function Get-DownloadedRoot {
    $appRoot = if ($env:OPENCODE_UNLIMITED_APP) { $env:OPENCODE_UNLIMITED_APP } else { Join-Path $env:LOCALAPPDATA "opencode-unlimited\app" }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("ocu-setup-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        $zip = Join-Path $tmp "repo.zip"
        if ($Archive) {
            if ($Archive -match "^https?://") {
                Invoke-WebRequest -UseBasicParsing -Uri $Archive -OutFile $zip
            } else {
                Copy-Item -Path $Archive -Destination $zip -Force
            }
        } else {
            Write-Info "downloading $Repo@$Ref"
            Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/$Repo/zip/$Ref" -OutFile $zip
        }
        $extract = Join-Path $tmp "extract"
        Expand-Archive -Path $zip -DestinationPath $extract -Force
        $src = Get-ChildItem -Path $extract -Directory | Select-Object -First 1
        if (-not $src) { Fail "archive did not contain a directory" }
        if (-not (Test-Path (Join-Path $src.FullName "bin\opencode-unlimited"))) { Fail "archive does not look like $Repo" }
        if (Test-Path $appRoot) { Remove-Item -Path $appRoot -Recurse -Force }
        $parent = Split-Path -Parent $appRoot
        if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        Move-Item -Path $src.FullName -Destination $appRoot
        return $appRoot
    } finally {
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Resolve-Root {
    $localRoot = $PSScriptRoot
    if (-not $RefExplicit -and -not $ArchiveExplicit -and $localRoot -and
        (Test-Path (Join-Path $localRoot "vendor\opc-ulmt\bin\opencode-unlimited"))) {
        Write-Ok "using vendored opc-ulmt under vendor\opc-ulmt"
        return (Join-Path $localRoot "vendor\opc-ulmt")
    }
    return Get-DownloadedRoot
}

function Ensure-Node {
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd -and (Test-NodeExe $cmd.Source)) {
        $script:NodeExe = $cmd.Source
        Write-Ok "node $(& $script:NodeExe --version)"
        return
    }
    $nodeDir = Join-Path $env:LOCALAPPDATA "opencode-unlimited\node"
    $localNode = Join-Path $nodeDir "node.exe"
    if (Test-NodeExe $localNode) {
        $script:NodeExe = $localNode
        Add-UserPath $nodeDir
        Write-Ok "node $(& $script:NodeExe --version) (user-local)"
        return
    }
    $arch = $env:PROCESSOR_ARCHITECTURE
    if ($arch -eq "AMD64") { $nodeOs = "win-x64" }
    elseif ($arch -eq "ARM64") { $nodeOs = "win-arm64" }
    else { Fail "install Node.js 22.5+ manually for $arch" }
    Write-Warn2 "Node.js 22.5+ missing; installing user-local copy"
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("ocu-node-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        $sumsFile = Join-Path $tmp "SHASUMS256.txt"
        Invoke-WebRequest -UseBasicParsing -Uri "https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt" -OutFile $sumsFile
        $line = Get-Content $sumsFile | Where-Object { $_ -match "-$nodeOs\.zip$" } | Select-Object -First 1
        $parts = $line.Trim() -split "\s+"
        $file = $parts[1]
        $zip = Join-Path $tmp $file
        Invoke-WebRequest -UseBasicParsing -Uri "https://nodejs.org/dist/latest-v24.x/$file" -OutFile $zip
        $extract = Join-Path $tmp "extract"
        Expand-Archive -Path $zip -DestinationPath $extract -Force
        $src = Get-ChildItem -Path $extract -Directory | Select-Object -First 1
        if (Test-Path $nodeDir) { Remove-Item -Path $nodeDir -Recurse -Force }
        Move-Item -Path $src.FullName -Destination $nodeDir
    } finally {
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    $script:NodeExe = Join-Path $nodeDir "node.exe"
    if (-not (Test-NodeExe $script:NodeExe)) { Fail "Node install failed" }
    Add-UserPath $nodeDir
    Write-Ok "node $(& $script:NodeExe --version)"
}

function Find-WarpCli {
    $cmd = Get-Command warp-cli.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    @(
        (Join-Path $env:ProgramFiles "Cloudflare\Cloudflare WARP\warp-cli.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Cloudflare\Cloudflare WARP\warp-cli.exe")
    ) | ForEach-Object { if ($_ -and (Test-Path $_)) { return $_ } }
    return ""
}

function Invoke-Cli {
    param([string[]]$Arguments)
    & $script:NodeExe $script:Cli @Arguments | Out-Host
    return $LASTEXITCODE
}

function Main {
    if ($Help) { Show-Usage; return 0 }
    Write-Host "==> opencode-unlimited setup (Windows)" -ForegroundColor Cyan
    $script:Root = Resolve-Root
    Ensure-Node
    $script:Cli = Join-Path $script:Root "bin\opencode-unlimited"
    Add-UserPath (Join-Path $script:Root "bin")
    $code = Invoke-Cli @("install")
    if ($code -ne 0) { Fail "opencode-unlimited install failed" }
    Write-Ok "OpenCode-Unlimited installed"
    if (-not $NoWarp) {
        $null = Invoke-Cli @("warp", "on")
        if ($LASTEXITCODE -ne 0) {
            Write-Warn2 "warp on failed — try: opencode-unlimited warp doctor"
        } else {
            Invoke-Cli @("watch", "start") | Out-Null
            if ($LASTEXITCODE -eq 0) { Write-Ok "auto-watcher started (rotates on free-limit in logs)" }
        }
    }
    Write-Ok "done — open a NEW terminal, then: opencode-unlimited status"
    return 0
}

exit (Main)