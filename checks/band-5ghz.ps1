# On 2.4 GHz when the same router also offers 5 GHz.
Register-WdCheck @{
    Id            = 'band-5ghz'
    Name          = 'Prefer 5 GHz when the router offers it'
    Impact        = 'Big'
    ResetsAdapter = $true
    Why           = '2.4 GHz has only three channels that do not overlap, so neighbors, Bluetooth and microwaves crowd it. 5 GHz has many more channels and usually gives several times the speed at short to medium range. Many adapters stick to 2.4 GHz when the router uses one name for both bands; the adapter''s "Preferred Band" setting tells it to pick 5 GHz when the signal allows.'
    Tradeoff      = 'None in most homes. It is a preference, not a lock: the adapter still uses 2.4 GHz when 5 GHz is too weak, for example in a far room.'
    Test          = {
        param($Facts)
        $c = $Facts.Connection
        if (-not $c) { return New-WdResult -Status NotApplicable -Summary 'Not connected to Wi-Fi.' }
        if ($Facts.Band -ne '2.4 GHz') { return New-WdResult -Status Ok -Summary ('Already on {0}.' -f $Facts.Band) }
        $opt = Find-WdFiveGhzOption -Nearby $Facts.Nearby -Ssid $c.Ssid
        if (-not $opt) {
            $any5 = @($Facts.Nearby | Where-Object { (Get-WdItemBand $_) -ne '2.4 GHz' }).Count
            $s = 'No 5 GHz network from your router was heard here.'
            if ($any5 -eq 0) { $s += ' No 5 GHz networks were heard at all, so this adapter may be 2.4 GHz only.' }
            return New-WdResult -Status NotApplicable -Summary $s
        }
        if ($opt.Quality -lt 40) { return New-WdResult -Status Ok -Summary ('Your router''s 5 GHz signal is weak here ({0}%), so staying on 2.4 GHz is the right choice in this spot.' -f $opt.Quality) }
        if ($opt.Kind -eq 'Sibling') {
            return New-WdResult -Status Advice -Summary ('You are on 2.4 GHz, but your router also offers "{0}" on 5 GHz with {1}% signal here.' -f $opt.Ssid, $opt.Quality) -Details @(
                ('To do: connect to "{0}" in the Wi-Fi menu and tick "Connect automatically". Then open the 2.4 GHz network''s settings and untick it, so Windows does not switch back.' -f $opt.Ssid))
        }
        $p = Find-WdBandProperty -Properties $Facts.Advanced
        if (-not $p) {
            return New-WdResult -Status Advice -Summary ('Your router offers 5 GHz under the same name ({0}% signal here), but this adapter has no band setting to prefer it.' -f $opt.Quality) -Details @(
                'To do: in the router''s settings, turn on "band steering" or "smart connect", or give the 5 GHz band its own name (like "Home-5G") and connect to that.')
        }
        if ($p.Value -eq $p.FiveValue) {
            return New-WdResult -Status Advice -Summary ('The adapter already prefers 5 GHz, but Windows chose 2.4 GHz this time. 5 GHz signal here is {0}%.' -f $opt.Quality) -Details @(
                'To do: turn Wi-Fi off and on once; if it still picks 2.4 GHz, give the 5 GHz band its own name in the router.')
        }
        return New-WdResult -Status Recommended -Summary ('You are on 2.4 GHz, but your router also offers 5 GHz under the same name with {0}% signal here. The adapter''s "{1}" is set to "{2}".' -f $opt.Quality, $p.DisplayName, $p.Value) -Details @(('Change: "{0}" to "{1}".' -f $p.DisplayName, $p.FiveValue))
    }
    Apply         = {
        param($Facts, $Selected)
        $p = Find-WdBandProperty -Properties $Facts.Advanced
        if (-not $p -or $p.Value -eq $p.FiveValue) { return $null }
        Set-WdAdvancedProperty -Adapter $Facts.Adapter.Name -Keyword $p.Keyword -Value $p.FiveValue
        return [pscustomobject]@{ Adapter = $Facts.Adapter.Name; Keyword = $p.Keyword; Value = $p.Value }
    }
    Undo          = {
        param($U)
        Set-WdAdvancedProperty -Adapter $U.Adapter -Keyword $U.Keyword -Value $U.Value
    }
}
