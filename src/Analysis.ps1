# Analysis.ps1
# Pure functions: channels, bands, ping statistics, crowding. No Windows calls.

function ConvertTo-WdChannel {
    # Wi-Fi centre frequency (kHz) -> channel number.
    param([int64]$FrequencyKhz)
    $mhz = [int]($FrequencyKhz / 1000)
    if ($mhz -eq 2484) { return 14 }
    if ($mhz -ge 2412 -and $mhz -le 2472) { return [int](($mhz - 2407) / 5) }
    if ($mhz -ge 5150 -and $mhz -le 5895) { return [int](($mhz - 5000) / 5) }
    if ($mhz -ge 5925 -and $mhz -le 7125) { return [int](($mhz - 5950) / 5) }
    return 0
}

function Get-WdBand {
    param([int64]$FrequencyKhz = 0, [int]$Channel = 0)
    if ($FrequencyKhz -gt 0) {
        $mhz = $FrequencyKhz / 1000
        if ($mhz -lt 3000) { return '2.4 GHz' }
        if ($mhz -lt 5925) { return '5 GHz' }
        return '6 GHz'
    }
    if ($Channel -ge 1 -and $Channel -le 14) { return '2.4 GHz' }
    if ($Channel -gt 14) { return '5 GHz' }
    return 'unknown'
}

function Get-WdPhyName {
    param([int]$PhyType)
    switch ($PhyType) {
        4 { return '802.11a' } 5 { return '802.11b' } 6 { return '802.11g' }
        7 { return 'Wi-Fi 4 (802.11n)' } 8 { return 'Wi-Fi 5 (802.11ac)' } 10 { return 'Wi-Fi 6 (802.11ax)' } 11 { return 'Wi-Fi 7 (802.11be)' }
    }
    return 'unknown'
}

function ConvertFrom-WdPowercfgQuery {
    # The last two 0x........ values are the plugged-in and battery values.
    param([string[]]$Lines)
    $hex = @()
    foreach ($l in @($Lines)) { foreach ($m in [regex]::Matches([string]$l, '0x([0-9a-fA-F]{8})\b')) { $hex += $m.Groups[1].Value } }
    if ($hex.Count -lt 2) { return $null }
    return [pscustomobject]@{ Ac = [Convert]::ToInt64($hex[$hex.Count - 2], 16); Dc = [Convert]::ToInt64($hex[$hex.Count - 1], 16) }
}

function Get-WdPingStats {
    param($Result)
    if (-not $Result) { return $null }
    $t = @($Result.Times | Sort-Object)
    $loss = 0
    if ($Result.Sent -gt 0) { $loss = [math]::Round(100.0 * $Result.Lost / $Result.Sent) }
    if ($t.Count -eq 0) { return [pscustomobject]@{ Median = $null; Worst = $null; Jitter = $null; LossPercent = $loss } }
    $median = $t[[int][math]::Floor(($t.Count - 1) / 2)]
    $p95 = $t[[int][math]::Floor(($t.Count - 1) * 0.95)]
    $jitter = 0
    if ($Result.Times.Count -gt 1) {
        $sum = 0
        for ($i = 1; $i -lt $Result.Times.Count; $i++) { $sum += [math]::Abs($Result.Times[$i] - $Result.Times[$i - 1]) }
        $jitter = [math]::Round($sum / ($Result.Times.Count - 1), 1, [MidpointRounding]::AwayFromZero)
    }
    return [pscustomobject]@{ Median = $median; Worst = $p95; Jitter = $jitter; LossPercent = $loss }
}

function Get-WdVerdict {
    # Is the slowness in the Wi-Fi link (PC to router) or past the router (the internet)?
    param($Router, $Internet)
    if (-not $Router -or $null -eq $Router.Median) { return [pscustomobject]@{ Where = 'unknown'; Text = 'The router did not answer pings (some routers block them), so the Wi-Fi link could not be measured on its own.' } }
    $wifiBad = ($Router.LossPercent -ge 3) -or ($Router.Median -ge 20) -or ($Router.Jitter -ge 15)
    $netBad = $Internet -and (($Internet.LossPercent -ge 3) -or ($null -eq $Internet.Median) -or ($Internet.Median - $Router.Median -ge 80))
    if ($wifiBad) {
        $why = @()
        if ($Router.LossPercent -ge 3) { $why += ('{0}% of pings to the router were lost' -f $Router.LossPercent) }
        if ($Router.Median -ge 20) { $why += ('the router takes {0} ms to answer' -f $Router.Median) }
        if ($Router.Jitter -ge 15) { $why += ('replies jump around by {0} ms' -f $Router.Jitter) }
        return [pscustomobject]@{ Where = 'wifi'; Text = ('The problem is the Wi-Fi link between this PC and the router: {0}. A healthy link answers in under 10 ms with nothing lost.' -f ($why -join ', and ')) }
    }
    if ($netBad) { return [pscustomobject]@{ Where = 'internet'; Text = ('The Wi-Fi link is fine ({0} ms to the router, nothing lost). The delay is after the router: the internet line or the provider.' -f $Router.Median) } }
    return [pscustomobject]@{ Where = 'none'; Text = ('Both look healthy: {0} ms to the router, {1} ms to the internet.' -f $Router.Median, $(if ($Internet) { $Internet.Median } else { '?' })) }
}

function Get-WdItemBand {
    # A nearby access point's band: from its frequency when known, else its channel.
    param($Item)
    if ($Item.Band) { return [string]$Item.Band }
    return (Get-WdBand -Channel ([int]$Item.Channel))
}

function Get-WdCrowding {
    # How many other access points share or overlap your channel. On 2.4 GHz,
    # channels 5 apart do not overlap, so 1, 6 and 11 are the only clean choices.
    param([object[]]$Nearby, [int]$Channel, [string]$Band, [string]$OwnSsid = '')
    $others = @($Nearby | Where-Object { $_.Ssid -ne $OwnSsid -and $_.Channel -gt 0 })
    $result = [ordered]@{ Overlapping = 0; Best = $null; Counts = [ordered]@{} }
    if ($Band -eq '2.4 GHz') {
        $twofour = @($others | Where-Object { (Get-WdItemBand $_) -eq '2.4 GHz' })
        $result.Overlapping = @($twofour | Where-Object { [math]::Abs($_.Channel - $Channel) -lt 5 }).Count
        foreach ($c in 1, 6, 11) { $result.Counts[[string]$c] = @($twofour | Where-Object { [math]::Abs($_.Channel - $c) -lt 5 }).Count }
        $result.Best = [int](@($result.Counts.GetEnumerator() | Sort-Object Value, Name)[0].Name)
    } else {
        $five = @($others | Where-Object { (Get-WdItemBand $_) -eq $Band })
        $result.Overlapping = @($five | Where-Object { $_.Channel -eq $Channel }).Count
        foreach ($g in @($five | Group-Object Channel | Sort-Object { [int]$_.Name })) { $result.Counts[$g.Name] = $g.Count }
    }
    return [pscustomobject]$result
}

function Get-WdDrops {
    # A drop is a disconnect (8003) followed by a reconnect (8001) within
    # $WithinSeconds. Sleep and manual disconnects leave a longer gap, so they
    # are not counted.
    param([object[]]$Events, [int]$WithinSeconds = 120)
    $list = @($Events | Sort-Object Time)
    $drops = @()
    for ($i = 0; $i -lt $list.Count; $i++) {
        if ($list[$i].Id -ne 8003) { continue }
        for ($j = $i + 1; $j -lt $list.Count; $j++) {
            if ($list[$j].Id -eq 8001) {
                $gap = ($list[$j].Time - $list[$i].Time).TotalSeconds
                if ($gap -le $WithinSeconds) { $drops += [pscustomobject]@{ Time = $list[$i].Time; Seconds = [int]$gap; Ssid = $list[$i].Ssid } }
                break
            }
        }
    }
    return $drops
}

function Find-WdFiveGhzOption {
    # Is there a 5 GHz way to reach the same router? Same name on a 5 GHz
    # channel, or a sibling name like "Home-5G".
    param([object[]]$Nearby, [string]$Ssid)
    $five = @($Nearby | Where-Object { (Get-WdItemBand $_) -ne '2.4 GHz' -and $_.Channel -gt 0 } | Sort-Object Quality -Descending)
    $same = @($five | Where-Object { $_.Ssid -eq $Ssid })
    if ($same.Count) { return [pscustomobject]@{ Kind = 'SameName'; Ssid = $Ssid; Quality = $same[0].Quality; Channel = $same[0].Channel } }
    $base = [regex]::Escape($Ssid)
    $sib = @($five | Where-Object { $_.Ssid -ne $Ssid -and $_.Ssid -match ('^' + $base + '[ _-]?(5G|5GHz|5\.0|_5)?$') -and $_.Ssid -match '5' })
    if ($sib.Count) { return [pscustomobject]@{ Kind = 'Sibling'; Ssid = $sib[0].Ssid; Quality = $sib[0].Quality; Channel = $sib[0].Channel } }
    return $null
}

function Find-WdBandProperty {
    # The adapter's band preference setting and its 5 GHz value, if it has one.
    param([object[]]$Properties)
    foreach ($p in @($Properties)) {
        if ($p.DisplayName -notmatch 'Preferred Band|Band Preference|Prefer.*Band') { continue }
        $five = @($p.Valid | Where-Object { $_ -match '5\s?G' -and $_ -notmatch '2\.4' } | Select-Object -First 1)
        if ($five.Count) { return [pscustomobject]@{ DisplayName = $p.DisplayName; Keyword = $p.Keyword; Value = $p.Value; FiveValue = [string]$five[0] } }
    }
    return $null
}
