#requires -Version 5.1
param([switch]$SkipBuild)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$configDir = Join-Path $env:USERPROFILE ".config\opencode"
$pluginSrc = Join-Path $repoRoot "plugins\opencode-bypass-ui"
$pluginDest = Join-Path $configDir "plugins\opencode-bypass-ui"
$wallDir = Join-Path $repoRoot "wallpapers"

function Find-Node {
    foreach ($p in @(
            (Join-Path $env:LOCALAPPDATA "opencode-unlimited\node\node.exe")
            "C:\Program Files\nodejs\node.exe"
            (Join-Path $env:LOCALAPPDATA "Programs\cursor\resources\app\resources\helpers\node.exe")
        )) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

Write-Host "== Install OpenCode Desktop UI (buttons + wallpapers) ==" -ForegroundColor Cyan

if (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
if (-not (Test-Path $wallDir)) {
    New-Item -ItemType Directory -Path $wallDir -Force | Out-Null
}

[Environment]::SetEnvironmentVariable("OPENCODE_BYPASS_ROOT", $repoRoot, "User")

if (-not $SkipBuild) {
    $node = Find-Node
    if (-not $node) { throw "Node.js required to build the GUI plugin." }
    $env:PATH = "$(Split-Path $node);$env:PATH"
    Push-Location $pluginSrc
    try {
        npm install
        if ($LASTEXITCODE -ne 0) { throw "npm install failed" }
        npm run build
        if ($LASTEXITCODE -ne 0) { throw "npm run build failed" }
    } finally {
        Pop-Location
    }
}

if (-not (Test-Path (Join-Path $pluginSrc "dist\gui-experimental.cjs"))) {
    throw "dist/gui-experimental.cjs missing — build the plugin in the repo first."
}

if (-not (Test-Path $pluginDest)) {
    Copy-Item -LiteralPath $pluginSrc -Destination $pluginDest -Recurse -Force
} else {
  $null = New-Item -ItemType Directory -Path (Join-Path $pluginDest "dist") -Force
  Copy-Item (Join-Path $pluginSrc "dist\gui-experimental.cjs") (Join-Path $pluginDest "dist\") -Force
  Copy-Item (Join-Path $pluginSrc "src") (Join-Path $pluginDest "src") -Recurse -Force
  Copy-Item (Join-Path $pluginSrc "package.json") $pluginDest -Force
  if (Test-Path (Join-Path $pluginSrc "vite.config.ts")) {
    Copy-Item (Join-Path $pluginSrc "vite.config.ts") $pluginDest -Force
  }
}

if (-not (Test-Path (Join-Path $pluginDest "dist\gui-experimental.cjs"))) {
    throw "dist/gui-experimental.cjs missing — build the plugin first."
}

$node = Find-Node
& $node (Join-Path $repoRoot "scripts\merge-plugins.mjs") $repoRoot $wallDir
if ($LASTEXITCODE -ne 0) { throw "merge-plugins failed" }

$oc = Get-Command opencode -ErrorAction SilentlyContinue
if ($oc) {
    foreach ($spec in @(
            "github:viralcodex/opencode-backdrop#v0.3.1"
        )) {
        try {
            & opencode plugin add $spec 2>&1 | Out-Null
        } catch {
            Write-Host "Note: opencode plugin add skipped for $spec (config already merged)." -ForegroundColor DarkYellow
        }
    }
}

Write-Host "`nInstalled. Fully quit and reopen OpenCode Desktop." -ForegroundColor Green
Write-Host "  Buttons      — strip at bottom of window (above toasts)" -ForegroundColor DarkGray
Write-Host "  Also         — side panel tab strip, + menu, Ctrl+K: limit-reset" -ForegroundColor DarkGray
Write-Host "  Folder: $wallDir" -ForegroundColor DarkGray
exit 0