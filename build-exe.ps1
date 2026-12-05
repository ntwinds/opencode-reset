#requires -Version 5.1
param(
    [switch]$Zip,
    [switch]$SkipPluginBuild
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$proj = Join-Path $root "OpenCodeWarpBypass\OpenCodeWarpBypass.csproj"
$out = Join-Path $root "dist"
$pluginSrc = Join-Path $root "plugins\opencode-bypass-ui"
$pluginOut = Join-Path $out "plugins\opencode-bypass-ui"

function Find-Node {
    foreach ($p in @(
            (Join-Path $env:LOCALAPPDATA "opencode-unlimited\node\node.exe")
            "C:\Program Files\nodejs\node.exe"
        )) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Build-Plugin {
    if ($SkipPluginBuild) { return }
    $node = Find-Node
    if (-not $node) { throw "Node.js required to build opencode-bypass-ui." }
    $env:PATH = "$(Split-Path $node);$env:PATH"
    Push-Location $pluginSrc
    try {
        if (-not (Test-Path "node_modules\vite")) {
            npm ci 2>$null
            if ($LASTEXITCODE -ne 0) { npm install }
        }
        npm run build
        if ($LASTEXITCODE -ne 0) { throw "plugin build failed" }
    } finally {
        Pop-Location
    }
}

function Copy-PluginRelease {
    if (-not (Test-Path (Join-Path $pluginSrc "dist\gui-experimental.cjs"))) {
        throw "dist/gui-experimental.cjs missing — run plugin build first."
    }
    $null = New-Item -ItemType Directory -Path $pluginOut -Force
    foreach ($item in @("dist", "src", "package.json")) {
        $from = Join-Path $pluginSrc $item
        $to = Join-Path $pluginOut $item
        if (-not (Test-Path $from)) { continue }
        if ((Get-Item $from).PSIsContainer) {
            if (Test-Path $to) { Remove-Item $to -Recurse -Force }
            Copy-Item $from $to -Recurse -Force
        } else {
            Copy-Item $from $to -Force
        }
    }
    foreach ($opt in @("vite.config.ts", "tsconfig.json")) {
        $from = Join-Path $pluginSrc $opt
        if (Test-Path $from) { Copy-Item $from (Join-Path $pluginOut $opt) -Force }
    }
}

function Copy-ReleaseTree {
    foreach ($name in @(
            "warp-common.ps1"
            "reset-free-limit.ps1"
            "install-opencode-desktop-ui.ps1"
            "setup-opencode-unlimited.ps1"
            "configure-warp-opencode.ps1"
        )) {
        Copy-Item (Join-Path $root $name) (Join-Path $out $name) -Force
    }
    $destDir = Join-Path $out "scripts"
    $null = New-Item -ItemType Directory -Path $destDir -Force
    foreach ($name in @("merge-plugins.mjs", "clear-drafts-state.js")) {
        Copy-Item (Join-Path $root "scripts\$name") (Join-Path $destDir $name) -Force
    }
    $wallDest = Join-Path $out "wallpapers"
    if (Test-Path $wallDest) { Remove-Item $wallDest -Recurse -Force }
    Copy-Item (Join-Path $root "wallpapers") $wallDest -Recurse -Force
    Copy-Item (Join-Path $root "LICENSE") (Join-Path $out "LICENSE") -Force
    Copy-Item (Join-Path $root "README.md") (Join-Path $out "README.md") -Force
}

Build-Plugin
if (-not (Test-Path $out)) { New-Item -ItemType Directory -Path $out -Force | Out-Null }

$dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
if (-not $dotnet) {
    $guess = "${env:ProgramFiles}\dotnet\dotnet.exe"
    if (Test-Path $guess) { $dotnet = Get-Command $guess }
}
if (-not $dotnet) { throw ".NET 8 SDK required (https://dotnet.microsoft.com/download)." }

& $dotnet.Source publish $proj -c Release -r win-x64 --self-contained true `
    -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o $out

$built = Join-Path $out "OpenCode-Warp-Bypass.exe"
if (-not (Test-Path $built)) { throw "publish failed" }

Copy-ReleaseTree
Copy-PluginRelease

if ($Zip) {
    $zipPath = Join-Path $out "OpenCode-Warp-Bypass-win-x64.zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    $staging = Join-Path $env:TEMP "ocb-$([guid]::NewGuid().ToString('n'))"
    $null = New-Item -ItemType Directory -Path $staging -Force
    try {
        Copy-Item (Join-Path $out "*") $staging -Recurse -Force
        Remove-Item (Join-Path $staging "OpenCode-Warp-Bypass-win-x64.zip") -Force -ErrorAction SilentlyContinue
        Compress-Archive -Path (Join-Path $staging "*") -DestinationPath $zipPath -Force
    } finally {
        Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host $zipPath
}

Write-Host $built