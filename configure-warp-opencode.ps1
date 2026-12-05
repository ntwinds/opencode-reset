#requires -Version 5.1
<#
  Repair WARP + opencode-unlimited: PATH for curl, system WARP mode, /64 hop, watcher.
#>
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here "warp-common.ps1")

function Ensure-ToolPath {
    $dirs = @(
        "$env:SystemRoot\System32"
        "${env:ProgramFiles}\Cloudflare\Cloudflare WARP"
        "${env:ProgramFiles}\nodejs"
        (Join-Path $env:LOCALAPPDATA "opencode-unlimited\app\bin")
    ) | Where-Object { Test-Path $_ }
    $userPath = [Environment]::GetEnvironmentVariable("PATH", "User")
    if ($null -eq $userPath) { $userPath = "" }
    $merged = ($dirs + ($userPath -split ';' | Where-Object { $_ })) | Select-Object -Unique
    $newPath = ($merged -join ';').TrimEnd(';')
    [Environment]::SetEnvironmentVariable("PATH", $newPath, "User")
    $env:PATH = $newPath
    Write-Host "[+] PATH updated (curl, warp-cli, ocu)" -ForegroundColor Green
}

function Find-Node {
    foreach ($p in @(
            (Join-Path $env:LOCALAPPDATA "opencode-unlimited\node\node.exe")
            "C:\Program Files\nodejs\node.exe"
        )) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

Write-Host "== Configure WARP for OpenCode (system mode) ==" -ForegroundColor Cyan
Ensure-ToolPath

$warp = Get-WarpCliPath
& $warp --accept-tos mode warp | Out-Null
& $warp --accept-tos connect | Out-Null
$null = Wait-WarpConnected -WarpCli $warp -MaxWaitSec 25

Write-Host "== IPv6 /64 hop (rotate-keys) ==" -ForegroundColor Yellow
$hop = Invoke-WarpQuotaHop -WarpCli $warp -MaxAttempts 8 -DeleteRegistration
if ($hop.Ok) {
    Write-Host "[+] Block: $($hop.BeforeBlock) -> $($hop.AfterBlock)" -ForegroundColor Green
} else {
    Write-Host "[!] /64 unchanged — retry later or run reset again" -ForegroundColor Yellow
}

$node = Find-Node
$ocu = Join-Path $env:LOCALAPPDATA "opencode-unlimited\app\bin\opencode-unlimited"
if (-not (Test-Path $ocu)) {
    Write-Host "[x] Run .\setup-opencode-unlimited.ps1" -ForegroundColor Red
    exit 2
}

$configPath = Join-Path $env:USERPROFILE ".config\opencode\unlimited.json"
if (Test-Path $configPath) {
    $cfg = Get-Content $configPath -Raw | ConvertFrom-Json
    $cfg | Add-Member -NotePropertyName proxy -NotePropertyValue "" -Force
    $cfg | Add-Member -NotePropertyName ipMode -NotePropertyValue "warp" -Force
    ($cfg | ConvertTo-Json -Depth 6) | Set-Content $configPath -Encoding utf8
}

$env:PATH = "$env:SystemRoot\System32;$env:PATH"
& $node $ocu warp on 2>&1 | ForEach-Object { Write-Host $_ }
& $node $ocu reset 2>&1 | ForEach-Object { Write-Host $_ }
& $node $ocu clear 2>&1 | ForEach-Object { Write-Host $_ }
& $node $ocu watch start 2>&1 | ForEach-Object { Write-Host $_ }

$drafts = Join-Path $env:APPDATA "ai.opencode.desktop\drafts.sqlite"
$clearJs = Join-Path $here "scripts\clear-drafts-state.js"
if ($node -and (Test-Path $drafts) -and (Test-Path $clearJs)) {
    & $node $clearJs $drafts
}
Clear-OpenCodeDesktopUiLock -Quiet

Write-Host "`n[+] WARP system mode + watcher. After reset: same chat, tap Continue." -ForegroundColor Green
exit 0