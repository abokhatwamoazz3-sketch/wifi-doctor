# Quick disconnect-and-reconnect cycles in the last 7 days.
Register-WdCheck @{
    Id     = 'drops'
    Name   = 'Wi-Fi drops in the last 7 days'
    Impact = 'Big'
    Kind   = 'Advice'
    Why    = 'Windows logs every Wi-Fi connect and disconnect. A disconnect followed by a reconnect within two minutes is a drop you would notice as a frozen call or a stalled download. Sleep and turning Wi-Fi off leave longer gaps, so they are not counted.'
    Test   = {
        param($Facts)
        if (-not $Facts.Adapter) { return New-WdResult -Status NotApplicable -Summary 'No Wi-Fi adapter found.' }
        $drops = @($Facts.Drops)
        if (@($Facts.WlanEvents).Count -eq 0) { return New-WdResult -Status Ok -Summary 'No Wi-Fi connects or disconnects were logged in the last 7 days.' }
        if ($drops.Count -eq 0) { return New-WdResult -Status Ok -Summary 'No drops in the last 7 days.' }
        if ($drops.Count -le 7) { return New-WdResult -Status Ok -Summary ('{0} short drop(s) in 7 days. That is normal.' -f $drops.Count) }
        $byDay = @($drops | Group-Object { $_.Time.ToString('ddd MMM d') } | Sort-Object Count -Descending)
        $d = @(('Worst day: {0} with {1} drops.' -f $byDay[0].Name, $byDay[0].Count))
        $nets = @($drops | Where-Object { $_.Ssid } | Group-Object Ssid | Sort-Object Count -Descending)
        if ($nets.Count -gt 1) { $d += ('Most drops on "{0}" ({1} of {2}).' -f $nets[0].Name, $nets[0].Count, $drops.Count) }
        $d += 'The usual causes are the other things this scan looks at: signal, power saving, band and driver. Run "speed" while it is bad to see whether the router link or the internet line is at fault.'
        return New-WdResult -Status Advice -Summary ('The connection dropped and came back {0} times in 7 days (about {1} a day).' -f $drops.Count, [math]::Round($drops.Count / 7, 1)) -Details $d
    }
}
