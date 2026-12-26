# Power plan: Wireless Adapter Settings > Power Saving Mode.
Register-WdCheck @{
    Id       = 'power-plan-wifi'
    Name     = 'Wi-Fi power saving in the power plan'
    Impact   = 'Medium'
    Why      = 'In power saving mode the adapter naps between the router''s beacons. That saves battery but adds delay: ping spikes in games and calls, and slower page starts. Plugged in, there is nothing to save.'
    Tradeoff = 'On battery, Maximum Performance costs some battery life. That is why the battery change is only suggested when Wi-Fi drops often.'
    Test     = {
        param($Facts)
        $pp = $Facts.PowerPlan
        if (-not $pp) { return New-WdResult -Status NotApplicable -Summary 'The power plan has no Wi-Fi power setting here.' }
        $names = @{ 0 = 'Maximum Performance'; 1 = 'Low Power Saving'; 2 = 'Medium Power Saving'; 3 = 'Maximum Power Saving' }
        $items = @()
        if ([int64]$pp.Ac -gt 0) { $items += New-WdItem -Key 'ac' -Label ('Plugged in: {0} -> Maximum Performance' -f $names[[int]$pp.Ac]) -Suggested $true }
        if ($Facts.HasBattery -and [int64]$pp.Dc -gt 0) {
            $items += New-WdItem -Key 'dc' -Label ('On battery: {0} -> Maximum Performance' -f $names[[int]$pp.Dc]) -Detail 'uses more battery' -Suggested ([bool](Test-WdFrequentDrops $Facts))
        }
        if ($items.Count -eq 0) { return New-WdResult -Status Ok -Summary 'The Wi-Fi adapter runs at Maximum Performance in this power plan.' }
        if (@($items | Where-Object { $_.Key -eq 'ac' }).Count) {
            return New-WdResult -Status Recommended -Summary 'Even when plugged in, the power plan lets the Wi-Fi adapter nap to save power, which adds delay.' -Items $items
        }
        return New-WdResult -Status Optional -Summary 'On battery, the power plan lets the Wi-Fi adapter nap to save power. That is a fair trade unless you game or call on battery, or Wi-Fi drops.' -Items $items
    }
    Apply    = {
        param($Facts, $Selected)
        $pp = $Facts.PowerPlan
        $keys = @($Selected | ForEach-Object { $_.Key })
        if ($keys.Count -eq 0) { return $null }
        $u = [pscustomobject]@{ Scheme = $Facts.Scheme; Ac = $null; Dc = $null }
        $ac = $null; $dc = $null
        if ($keys -contains 'ac') { $u.Ac = [int64]$pp.Ac; $ac = 0 }
        if ($keys -contains 'dc') { $u.Dc = [int64]$pp.Dc; $dc = 0 }
        Set-WdPowerSetting -Scheme $Facts.Scheme -Sub $script:WdPowerSub -Setting $script:WdPowerSetting -Ac $ac -Dc $dc
        return $u
    }
    Undo     = {
        param($U)
        Set-WdPowerSetting -Scheme $U.Scheme -Sub $script:WdPowerSub -Setting $script:WdPowerSetting -Ac $U.Ac -Dc $U.Dc
    }
}
