# Neighbors on the same or overlapping channel.
Register-WdCheck @{
    Id     = 'channel-crowding'
    Name   = 'Crowded Wi-Fi channel'
    Impact = 'Medium'
    Kind   = 'Advice'
    Why    = 'Networks on the same or overlapping channel take turns to talk, so every busy neighbor slows you down. On 2.4 GHz only channels 1, 6 and 11 do not overlap. The channel is set on the router, not on the PC.'
    Test   = {
        param($Facts)
        $c = $Facts.Connection
        if (-not $c -or $c.Channel -le 0) { return New-WdResult -Status NotApplicable -Summary 'Not connected to Wi-Fi.' }
        $cr = Get-WdCrowding -Nearby $Facts.Nearby -Channel $c.Channel -Band $Facts.Band -OwnSsid $c.Ssid
        if ($Facts.Band -eq '2.4 GHz') {
            $d = @()
            if (1, 6, 11 -notcontains [int]$c.Channel) { $d += ('Channel {0} sits between the clean channels, so it overlaps networks on two of them.' -f $c.Channel) }
            $counts = @($cr.Counts.GetEnumerator() | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Value }) -join ', '
            $d += ('Other networks heard on or overlapping each clean channel: {0}.' -f $counts)
            $best = [int]$cr.Best
            $bestCount = [int]$cr.Counts[[string]$best]
            if ($cr.Overlapping -ge 4 -and $best -ne [int]$c.Channel -and $bestCount -le $cr.Overlapping - 2) {
                $d += ('To do: in the router''s settings, set the 2.4 GHz channel to {0}. Or use 5 GHz, which is far less crowded.' -f $best)
                return New-WdResult -Status Advice -Summary ('{0} other networks share or overlap your channel {1}. Channel {2} has {3}.' -f $cr.Overlapping, $c.Channel, $best, $bestCount) -Details $d
            }
            if ($cr.Overlapping -eq 0) { return New-WdResult -Status Ok -Summary ('No other networks share or overlap your channel {0}.' -f $c.Channel) }
            return New-WdResult -Status Ok -Summary ('{0} other network(s) share or overlap your channel {1}; no clean channel is clearly better.' -f $cr.Overlapping, $c.Channel)
        }
        if ($cr.Overlapping -ge 3) {
            $used = @($cr.Counts.GetEnumerator() | ForEach-Object { '{0} ({1})' -f $_.Name, $_.Value }) -join ', '
            return New-WdResult -Status Advice -Summary ('{0} other networks use your {1} channel {2}.' -f $cr.Overlapping, $Facts.Band, $c.Channel) -Details @(
                ('Channels heard here: {0}.' -f $used),
                'To do: in the router''s settings, pick a channel that is not in that list, or set the channel to Auto and restart the router.')
        }
        if ($cr.Overlapping -eq 0) { return New-WdResult -Status Ok -Summary ('No other networks on your {0} channel {1}.' -f $Facts.Band, $c.Channel) }
        return New-WdResult -Status Ok -Summary ('{0} other network(s) on your {1} channel {2}.' -f $cr.Overlapping, $Facts.Band, $c.Channel)
    }
}
