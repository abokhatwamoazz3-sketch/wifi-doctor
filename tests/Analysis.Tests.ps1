# Pure functions: channels, bands, powercfg parsing, ping statistics, verdicts.

It 'turns frequencies into channels and bands' {
    Assert-Equal 1 (ConvertTo-WdChannel 2412000)
    Assert-Equal 6 (ConvertTo-WdChannel 2437000)
    Assert-Equal 14 (ConvertTo-WdChannel 2484000)
    Assert-Equal 36 (ConvertTo-WdChannel 5180000)
    Assert-Equal 165 (ConvertTo-WdChannel 5825000)
    Assert-Equal 5 (ConvertTo-WdChannel 5975000)
    Assert-Equal '2.4 GHz' (Get-WdBand -FrequencyKhz 2437000)
    Assert-Equal '5 GHz' (Get-WdBand -FrequencyKhz 5180000)
    Assert-Equal '6 GHz' (Get-WdBand -FrequencyKhz 5975000)
    Assert-Equal '5 GHz' (Get-WdBand -Channel 149)
}

It 'reads the plugged-in and battery values from powercfg output in any language' {
    $lines = @(
        'Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)',
        '  Subgroup GUID: 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1  (Wireless Adapter Settings)',
        '    Power Setting GUID: 12bbebe6-58d6-4636-95bb-3217ef867c1a  (Power Saving Mode)',
        '      Possible Setting Index: 000', '      Possible Setting Index: 003',
        '    Current AC Power Setting Index: 0x00000000',
        '    Current DC Power Setting Index: 0x00000002')
    $r = ConvertFrom-WdPowercfgQuery -Lines $lines
    Assert-Equal 0 $r.Ac
    Assert-Equal 2 $r.Dc
    $de = $lines -replace 'Current AC Power Setting Index', 'Aktueller Wechselstrom-Energieeinstellungsindex' -replace 'Current DC Power Setting Index', 'Aktueller Gleichstrom-Energieeinstellungsindex'
    Assert-Equal 2 (ConvertFrom-WdPowercfgQuery -Lines $de).Dc
    Assert-True ($null -eq (ConvertFrom-WdPowercfgQuery -Lines @('nothing here')))
}

It 'computes ping median, worst, jitter and loss' {
    $s = Get-WdPingStats ([pscustomobject]@{ Times = @(4, 6, 5, 30, 5); Lost = 1; Sent = 6 })
    Assert-Equal 5 $s.Median
    Assert-Equal 17 $s.LossPercent
    Assert-Equal 13.3 $s.Jitter
    $none = Get-WdPingStats ([pscustomobject]@{ Times = @(); Lost = 5; Sent = 5 })
    Assert-True ($null -eq $none.Median)
    Assert-Equal 100 $none.LossPercent
}

It 'tells a Wi-Fi problem from an internet problem' {
    $goodRouter = [pscustomobject]@{ Median = 3; Worst = 6; Jitter = 1; LossPercent = 0 }
    $badRouter = [pscustomobject]@{ Median = 45; Worst = 200; Jitter = 40; LossPercent = 5 }
    $goodNet = [pscustomobject]@{ Median = 18; Worst = 25; Jitter = 2; LossPercent = 0 }
    $badNet = [pscustomobject]@{ Median = 160; Worst = 400; Jitter = 30; LossPercent = 0 }
    Assert-Equal 'wifi' (Get-WdVerdict $badRouter $goodNet).Where
    Assert-Equal 'internet' (Get-WdVerdict $goodRouter $badNet).Where
    Assert-Equal 'none' (Get-WdVerdict $goodRouter $goodNet).Where
    Assert-Equal 'unknown' (Get-WdVerdict $null $goodNet).Where
    Assert-Equal 'internet' (Get-WdVerdict $goodRouter ([pscustomobject]@{ Median = $null; Jitter = $null; LossPercent = 100 })).Where
}

It 'counts only quick drops, not sleep or manual disconnects' {
    $t = Get-Date
    $ev = @(
        [pscustomobject]@{ Time = $t; Id = 8003; Ssid = 'A' }, [pscustomobject]@{ Time = $t.AddSeconds(8); Id = 8001; Ssid = 'A' },
        [pscustomobject]@{ Time = $t.AddMinutes(10); Id = 8003; Ssid = 'A' }, [pscustomobject]@{ Time = $t.AddHours(3); Id = 8001; Ssid = 'A' },
        [pscustomobject]@{ Time = $t.AddHours(4); Id = 8003; Ssid = 'A' })
    $d = @(Get-WdDrops -Events $ev)
    Assert-Equal 1 $d.Count
    Assert-Equal 8 $d[0].Seconds
}

It 'finds the 5 GHz twin of a network, by the same name or a -5G name' {
    $near = @((New-WdAp 'Home' 'x1' 2412 80), (New-WdAp 'Home' 'x2' 5180 60), (New-WdAp 'Other' 'x3' 5200 90))
    $o = Find-WdFiveGhzOption -Nearby $near -Ssid 'Home'
    Assert-Equal 'SameName' $o.Kind
    Assert-Equal 36 $o.Channel
    $near2 = @((New-WdAp 'Home' 'x1' 2412 80), (New-WdAp 'Home-5G' 'x2' 5180 60), (New-WdAp 'Homestead 5' 'x3' 5200 90))
    $o2 = Find-WdFiveGhzOption -Nearby $near2 -Ssid 'Home'
    Assert-Equal 'Sibling' $o2.Kind
    Assert-Equal 'Home-5G' $o2.Ssid
    Assert-True ($null -eq (Find-WdFiveGhzOption -Nearby @((New-WdAp 'Home' 'x1' 2412 80)) -Ssid 'Home'))
}

It 'finds the band setting and its 5 GHz value under different driver names' {
    $p = Find-WdBandProperty -Properties @([pscustomobject]@{ DisplayName = 'Band Preference'; Keyword = 'BandPref'; Value = 'No Preference'; Valid = @('No Preference', 'Prefer 2.4G', 'Prefer 5G') })
    Assert-Equal 'Prefer 5G' $p.FiveValue
    Assert-True ($null -eq (Find-WdBandProperty -Properties @([pscustomobject]@{ DisplayName = 'Roaming Aggressiveness'; Keyword = 'Roam'; Value = '3'; Valid = @('1', '3', '5') })))
}

It 'counts crowding on overlapping 2.4 GHz channels and picks the cleanest of 1, 6 and 11' {
    $near = @((New-WdAp 'Me' 'a' 2437), (New-WdAp 'N1' 'b' 2437), (New-WdAp 'N2' 'c' 2447), (New-WdAp 'N3' 'd' 2462), (New-WdAp 'N4' 'e' 5180))
    $c = Get-WdCrowding -Nearby $near -Channel 6 -Band '2.4 GHz' -OwnSsid 'Me'
    Assert-Equal 2 $c.Overlapping
    Assert-Equal 1 $c.Best
    Assert-Equal 0 $c.Counts['1']
}
