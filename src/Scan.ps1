# Scan.ps1
# Gathers every fact the checks need, once. Each part is read in its own try,
# so one failure (no admin rights, no event log) does not hide the rest.

$script:WdPowerSub = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'
$script:WdPowerSetting = '12bbebe6-58d6-4636-95bb-3217ef867c1a'

function Get-WdFacts {
    $f = [ordered]@{
        IsAdmin = $false; Now = (Get-WdNow); Adapter = $null; Connection = $null; Band = 'unknown'; Nearby = @()
        Advanced = @(); AdapterPowerSaving = $null; Scheme = $null; PowerPlan = $null
        WlanEvents = @(); Drops = @(); HasBattery = $false; Errors = @()
    }
    try { $f.IsAdmin = [bool](Test-WdAdmin) } catch { $f.Errors += 'admin: ' + $_.Exception.Message }
    try { $f.Adapter = Get-WdAdapter } catch { $f.Errors += 'adapter: ' + $_.Exception.Message }
    try { $f.Connection = Get-WdConnection } catch { $f.Errors += 'connection: ' + $_.Exception.Message }
    try { $f.Nearby = @(Get-WdNearby) } catch { $f.Errors += 'nearby: ' + $_.Exception.Message }
    if ($f.Connection) {
        # The band comes from the access point's own frequency when the scan
        # heard it; channel numbers alone are the same on 2.4 and 6 GHz.
        $own = @($f.Nearby | Where-Object { $_.Bssid -and $_.Bssid -eq $f.Connection.Bssid -and $_.FrequencyKhz -gt 0 })
        if ($own.Count) { $f.Band = Get-WdBand -FrequencyKhz $own[0].FrequencyKhz }
        else { $f.Band = Get-WdBand -Channel $f.Connection.Channel }
    }
    if ($f.Adapter) {
        try { $f.Advanced = @(Get-WdAdvancedProperties -Adapter $f.Adapter.Name) } catch { $f.Errors += 'advanced: ' + $_.Exception.Message }
        try { $f.AdapterPowerSaving = Get-WdAdapterPowerSaving -Adapter $f.Adapter.Name } catch { $f.Errors += 'power saving: ' + $_.Exception.Message }
    }
    try {
        $f.Scheme = Get-WdActiveScheme
        if ($f.Scheme) { $f.PowerPlan = Get-WdPowerSetting -Scheme $f.Scheme -Sub $script:WdPowerSub -Setting $script:WdPowerSetting }
    } catch { $f.Errors += 'power plan: ' + $_.Exception.Message }
    try {
        $f.WlanEvents = @(Get-WdWlanEvents -Days 7)
        $f.Drops = @(Get-WdDrops -Events $f.WlanEvents)
    } catch { $f.Errors += 'events: ' + $_.Exception.Message }
    try { $f.HasBattery = [bool](Test-WdOnBattery).HasBattery } catch { $f.Errors += 'battery: ' + $_.Exception.Message }
    return [pscustomobject]$f
}

function Test-WdFrequentDrops {
    # More than 3 quick drops a day on average over the last week.
    param($Facts)
    return (@($Facts.Drops).Count -gt 21)
}

# ---------- Speed history ----------

function Get-WdSpeedHistoryPath { return (Join-Path (Get-WdDataDir) 'speed-history.json') }

function Read-WdSpeedHistory {
    $p = Get-WdSpeedHistoryPath
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    $raw = Get-Content -LiteralPath $p -Raw
    if (-not $raw -or -not $raw.Trim()) { return @() }
    foreach ($x in (ConvertFrom-Json $raw)) { $x }
}

function Add-WdSpeedResult {
    param([Parameter(Mandatory)]$Result)
    $all = @(Read-WdSpeedHistory) + $Result
    $dir = Get-WdDataDir
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Set-Content -LiteralPath (Get-WdSpeedHistoryPath) -Value (ConvertTo-Json -InputObject @($all) -Depth 5) -Encoding UTF8
}

function Invoke-WdSpeedTest {
    # Pings the router and the internet, downloads a test file, and returns one record.
    param($Facts, [int]$Pings = 20, [switch]$NoDownload)
    $gw = $null
    try { $gw = Get-WdGateway } catch { }
    $router = $null
    if ($gw) { $router = Get-WdPingStats (Invoke-WdPing -Target $gw -Count $Pings) }
    $internet = Get-WdPingStats (Invoke-WdPing -Target '1.1.1.1' -Count $Pings)
    $mbps = $null
    if (-not $NoDownload) { try { $mbps = Invoke-WdDownloadTest } catch { } }
    $v = Get-WdVerdict -Router $router -Internet $internet
    $c = $Facts.Connection
    return [pscustomobject]@{
        Time = (Get-WdNow).ToString('s')
        Ssid = $(if ($c) { $c.Ssid } else { '' }); Band = $Facts.Band; Signal = $(if ($c) { $c.Signal } else { $null })
        RouterMs = $(if ($router) { $router.Median } else { $null }); RouterLoss = $(if ($router) { $router.LossPercent } else { $null }); RouterJitter = $(if ($router) { $router.Jitter } else { $null })
        InternetMs = $internet.Median; InternetLoss = $internet.LossPercent; InternetJitter = $internet.Jitter
        DownloadMbps = $mbps; Where = $v.Where; Verdict = $v.Text
    }
}
