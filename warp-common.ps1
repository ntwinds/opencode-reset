#requires -Version 5.1
# Shared WARP helpers for OpenCode egress scripts.

function Get-WarpCliPath {
    $path = "$env:ProgramFiles\Cloudflare\Cloudflare WARP\warp-cli.exe"
    if (-not (Test-Path $path)) {
        throw "warp-cli not found at: $path"
    }
    $path
}

function Get-Egress {
    $v4 = $null
    $v6 = $null
    try { $v4 = (Invoke-WebRequest -Uri "https://api.ipify.org" -UseBasicParsing -TimeoutSec 15).Content.Trim() } catch {}
    try { $v6 = (Invoke-WebRequest -Uri "https://api64.ipify.org" -UseBasicParsing -TimeoutSec 15).Content.Trim() } catch {}
    if (-not $v4) { $v4 = "?" }
    if (-not $v6) { $v6 = "?" }
    [pscustomobject]@{ IPv4 = $v4; IPv6 = $v6 }
}

function Write-Egress {
    param(
        [string]$Label,
        [object]$Egress
    )
    Write-Host "`n$Label"
    Write-Host "  IPv4: $($Egress.IPv4)"
    Write-Host "  IPv6: $($Egress.IPv6)"
}

function Wait-WarpConnected {
    param(
        [string]$WarpCli,
        [int]$MaxWaitSec = 30
    )
    for ($i = 1; $i -le ($MaxWaitSec / 2); $i++) {
        Start-Sleep -Seconds 2
        $st = & $WarpCli --accept-tos status 2>&1 | Out-String
        if ($st -match "Connected") { return $true }
    }
    return $false
}

function Connect-WarpConsumer {
    param([string]$WarpCli)
    & $WarpCli --accept-tos mode warp | Out-Null
    & $WarpCli --accept-tos connect | Out-Null
    $null = Wait-WarpConnected -WarpCli $WarpCli
}

function Get-QuotaBlockKey {
    param([string]$Ip)
    $text = if ($Ip) { $Ip.Trim().ToLower() } else { "" }
    if (-not $text -or $text -eq "?") { return "" }
    if ($text -match '^(\d{1,3}\.){3}\d{1,3}$') { return "$text/32" }
    if ($text -match '^::ffff:(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})$') { return "$($Matches[1])/32" }
    if ($text -notmatch ':') { return "" }
    $parts = @()
    if ($text -match '::') {
        $halves = $text -split '::', 2
        if ($halves[0]) { $parts += $halves[0].Split(':') }
        $tail = @()
        if ($halves.Count -gt 1 -and $halves[1]) { $tail = $halves[1].Split(':') }
        while ($parts.Count + $tail.Count -lt 8) { $parts += '0' }
        $parts += $tail
    } else {
        $parts = $text.Split(':')
    }
    if ($parts.Count -lt 4) { return "" }
    $head = ($parts[0..3] | ForEach-Object {
            $h = $_ -replace '^0+(?=[0-9a-f])', ''
            if (-not $h) { '0' } else { $h }
        }) -join ':'
    return "$head::/64"
}

function Invoke-WarpQuotaHop {
    <#
      GitHub-style hop (opc-ulmt rotateCli + ShadowySphinX): disconnect, rotate-keys, reconnect.
      Verifies public /64 block changed; optional -DeleteRegistration as last resort.
    #>
    param(
        [string]$WarpCli,
        [int]$MaxAttempts = 5,
        [switch]$DeleteRegistration,
        [switch]$Quiet
    )
    $before = Get-Egress
    $baseBlock = Get-QuotaBlockKey $before.IPv6
    if (-not $baseBlock) { $baseBlock = Get-QuotaBlockKey $before.IPv4 }

    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        if (-not $Quiet) { Write-Host "`nHop attempt $attempt/$MaxAttempts..." -ForegroundColor Yellow }
        & $WarpCli --accept-tos disconnect | Out-Null
        Start-Sleep -Seconds 2
        & $WarpCli --accept-tos tunnel rotate-keys 2>&1 | Out-Null
        Start-Sleep -Seconds 1
        Connect-WarpConsumer -WarpCli $WarpCli
        Start-Sleep -Seconds 2
        $after = Get-Egress
        $newBlock = Get-QuotaBlockKey $after.IPv6
        if (-not $newBlock) { $newBlock = Get-QuotaBlockKey $after.IPv4 }
        if (-not $newBlock) { $newBlock = Get-QuotaBlockKey $after.IPv4 }
        if ($newBlock -and $baseBlock -and $newBlock -ne $baseBlock) {
            if (-not $Quiet) { Write-Host "Block changed: $baseBlock -> $newBlock" -ForegroundColor Green }
            return [pscustomobject]@{ Ok = $true; Before = $before; After = $after; BeforeBlock = $baseBlock; AfterBlock = $newBlock }
        }
        if ($DeleteRegistration -and $attempt -eq $MaxAttempts) {
            if (-not $Quiet) { Write-Host "Trying registration delete (aggressive)..." -ForegroundColor Yellow }
            & $WarpCli --accept-tos registration delete 2>&1 | Out-Null
            Start-Sleep -Seconds 2
            & $WarpCli --accept-tos registration new 2>&1 | Out-Null
            Connect-WarpConsumer -WarpCli $WarpCli
            $after = Get-Egress
            $newBlock = Get-QuotaBlockKey $after.IPv6
            if ($newBlock -and $baseBlock -and $newBlock -ne $baseBlock) {
                return [pscustomobject]@{ Ok = $true; Before = $before; After = $after; BeforeBlock = $baseBlock; AfterBlock = $newBlock }
            }
        }
    }
    $final = Get-Egress
    return [pscustomobject]@{
        Ok = $false; Before = $before; After = $final
        BeforeBlock = $baseBlock; AfterBlock = (Get-QuotaBlockKey $final.IPv6)
    }
}

function Invoke-WarpRegistrationHop {
    param([string]$WarpCli, [switch]$Quiet)
    $null = Invoke-WarpQuotaHop -WarpCli $WarpCli -DeleteRegistration -Quiet:$Quiet
}

function Clear-OpenCodeDesktopUiLock {
    param([switch]$Quiet)
    $db = Join-Path $env:APPDATA "ai.opencode.desktop\drafts.sqlite"
    if (-not (Test-Path $db)) {
        if (-not $Quiet) {
            Write-Host "`nNo Desktop drafts DB at $db — skip UI unlock." -ForegroundColor DarkGray
        }
        return $false
    }
    $sqlite = Get-Command sqlite3 -ErrorAction SilentlyContinue
    if (-not $sqlite) {
        if (-not $Quiet) {
            Write-Host "`nsqlite3 not on PATH — install SQLite tools or delete keys manually in drafts.sqlite." -ForegroundColor Yellow
            Write-Host "DELETE FROM state WHERE key IN ('free-limit','go-upsell');" -ForegroundColor DarkGray
        }
        return $false
    }
    & sqlite3 $db "DELETE FROM state WHERE key IN ('free-limit','go-upsell');"
    if (-not $Quiet) {
        Write-Host "`nCleared local free-limit / upsell flags in drafts.sqlite." -ForegroundColor Green
    }
    return $true
}

function Stop-OpenCodeProcesses {
    foreach ($n in @("OpenCode", "opencode")) {
        Get-Process -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
            Write-Host "Stopping $($_.ProcessName) (pid $($_.Id))..." -ForegroundColor Yellow
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Seconds 2
}

function Test-OpenCodeRunning {
    @(Get-Process -Name "OpenCode", "opencode" -ErrorAction SilentlyContinue).Count -gt 0
}