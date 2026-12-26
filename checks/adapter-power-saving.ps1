# Device Manager: "Allow the computer to turn off this device to save power".
Register-WdCheck @{
    Id            = 'adapter-power-saving'
    Name          = 'Stop Windows switching the Wi-Fi adapter off'
    Impact        = 'Medium'
    ResetsAdapter = $true
    Why           = 'With this on, Windows may power the adapter down to save energy. Some adapters then come back slowly or not at all after sleep, which shows up as "no internet" after opening the lid, or a drop that only a Wi-Fi off/on fixes.'
    Tradeoff      = 'A little more battery use while the PC sleeps. It does not make a working connection faster.'
    Test          = {
        param($Facts)
        $v = $Facts.AdapterPowerSaving
        if (-not $Facts.Adapter -or -not $v -or $v -eq 'Unsupported') { return New-WdResult -Status NotApplicable -Summary 'This adapter has no such setting.' }
        if ($v -ne 'Enabled') { return New-WdResult -Status Ok -Summary 'Windows is not allowed to switch the adapter off.' }
        $drops = @($Facts.Drops).Count
        if (Test-WdFrequentDrops $Facts) {
            return New-WdResult -Status Recommended -Summary ('Windows may switch the adapter off to save power, and the connection dropped {0} times in 7 days.' -f $drops)
        }
        return New-WdResult -Status Optional -Summary 'Windows may switch the adapter off to save power. Worth changing if Wi-Fi is missing after sleep.'
    }
    Apply         = {
        param($Facts, $Selected)
        if ($Facts.AdapterPowerSaving -ne 'Enabled') { return $null }
        Set-WdAdapterPowerSaving -Adapter $Facts.Adapter.Name -Value 'Disabled'
        return [pscustomobject]@{ Adapter = $Facts.Adapter.Name; Value = 'Enabled' }
    }
    Undo          = {
        param($U)
        Set-WdAdapterPowerSaving -Adapter $U.Adapter -Value $U.Value
    }
}
