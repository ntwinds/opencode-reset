#requires -Version 5.1
<#
  Reset free-tier limit: WARP /64 hop + ocu reset/clear + Desktop banner keys.
  -InApp: keep OpenCode Desktop open (button in app).
#>
param(
    [switch]$InApp,
    [int]$RotateAttempts = 6,
    [string]$ProjectPath = ""
)

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here "warp-common.ps1")
$log = [System.Collections.Generic.List[string]]::new()

function Write-Log {
    param([string]$Line)
    Write-Host $Line
    [void]$script:log.Add($Line)
}

function Ensure-ToolPath {
    $dirs = @(
        "$env:SystemRoot\System32"
        "${env:ProgramFiles}\Cloudflare\Cloudflare WARP"
        "${env:ProgramFiles}\nodejs"
        (Join-Path $env:LOCALAPPDATA "opencode-unlimited\app\bin")
    ) | Where-Object { Test-Path $_ }
    $env:PATH = (($dirs -join ';') + ';' + $env:PATH)
}

function Find-Node {
    foreach ($p in @(
            (Join-Path $env:LOCALAPPDATA "opencode-unlimited\node\node.exe")
            "C:\Program Files\nodejs\node.exe"
        )) {
        if (Test-Path $p) { return $p }
    }
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-OcuEntry {
    $nodeCli = Join-Path $env:LOCALAPPDATA "opencode-unlimited\app\bin\opencode-unlimited"
    if (-not (Test-Path $nodeCli)) {
        throw "opencode-unlimited missing — run .\setup-opencode-unlimited.ps1"
    }
    return @{ Node = (Find-Node); Cli = $nodeCli }
}

function Invoke-Ocu {
    param([hashtable]$Entry, [string[]]$OcuArgs)
    if (-not $Entry.Node) { throw "Node.js not found" }
    $prev = $env:PATH
    $env:PATH = "$env:SystemRoot\System32;$env:PATH"
    try {
        & $Entry.Node $Entry.Cli @OcuArgs 2>&1 | ForEach-Object {
            $t = "$_".TrimEnd()
            if ($t) { Write-Log $t }
        }
        return $LASTEXITCODE
    } finally {
        $env:PATH = $prev
    }
}

Write-Log "== Reset free limit =="
Ensure-ToolPath

$warp = Get-WarpCliPath
# System tunnel (reliable on Windows). Local SOCKS on :40000 often fails upstream checks.
& $warp --accept-tos mode warp | Out-Null
& $warp --accept-tos connect | Out-Null
$null = Wait-WarpConnected -WarpCli $warp -MaxWaitSec 20
$configPath = Join-Path $env:USERPROFILE ".config\opencode\unlimited.json"
if (Test-Path $configPath) {
    $cfg = Get-Content $configPath -Raw | ConvertFrom-Json
    $cfg | Add-Member -NotePropertyName proxy -NotePropertyValue "" -Force
    $cfg | Add-Member -NotePropertyName ipMode -NotePropertyValue "warp" -Force
    ($cfg | ConvertTo-Json -Depth 6) | Set-Content $configPath -Encoding utf8
}

Write-Log "== WARP /64 hop (rotate-keys) =="
$hop = Invoke-WarpQuotaHop -WarpCli $warp -MaxAttempts $RotateAttempts -DeleteRegistration
if ($hop.Ok) {
    Write-Log "[+] Block changed: $($hop.BeforeBlock) -> $($hop.AfterBlock)"
} else {
    Write-Log "[!] Block unchanged — quota may still be exhausted on this /64"
}

$ocu = Get-OcuEntry
$code = Invoke-Ocu $ocu @("warp", "ensure")
if ($code -ne 0) { Invoke-Ocu $ocu @("warp", "on") | Out-Null }

function Invoke-ClearLimitState {
    param([hashtable]$Entry, [string]$ScopeDir)
    Write-Log "== clear stored limit errors (messages kept) =="
    if ($ScopeDir) {
        Invoke-Ocu $Entry @("clear", $ScopeDir) | Out-Null
    } else {
        Invoke-Ocu $Entry @("clear") | Out-Null
    }
    $node = Find-Node
    $drafts = Join-Path $env:APPDATA "ai.opencode.desktop\drafts.sqlite"
    $clearJs = Join-Path $here "scripts\clear-drafts-state.js"
    if ($node -and (Test-Path $drafts) -and (Test-Path $clearJs)) {
        & $node $clearJs $drafts 2>&1 | ForEach-Object { Write-Log "$_" }
    }
    Clear-OpenCodeDesktopUiLock -Quiet
}

$scope = $ProjectPath
if (-not $scope) { $scope = $env:OPENCODE_WORKSPACE_DIR }

Write-Log "== opencode-unlimited reset =="
if ($scope) { Write-Log "workspace: $scope" }
Invoke-Ocu $ocu @("reset") | Out-Null
Invoke-ClearLimitState -Entry $ocu -ScopeDir $scope
Invoke-Ocu $ocu @("watch", "start") | Out-Null

$oc = Get-Command opencode -ErrorAction SilentlyContinue
if ($oc) {
    try {
        & opencode service restart 2>&1 | Out-Null
        Write-Log "opencode background service restarted"
    } catch { }
    Invoke-ClearLimitState -Entry $ocu -ScopeDir $scope
}

if ($InApp) {
    Write-Log ""
    Write-Log "Done. Stay on THIS chat — tap Continue (your history is still here)."
    Write-Log "Then send your next message on the same thread."
    if (-not $hop.Ok) {
        Write-Log "If still blocked: run .\configure-warp-opencode.ps1 once, then reset again."
    }
    exit 0
}

Get-Process OpenCode -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Write-Log "OpenCode closed — relaunch your chat and hit Continue."
exit 0