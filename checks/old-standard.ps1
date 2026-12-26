# Connected with an old Wi-Fi standard (802.11b/g/a).
Register-WdCheck @{
    Id     = 'old-standard'
    Name   = 'Old Wi-Fi standard'
    Impact = 'Big'
    Kind   = 'Advice'
    Why    = '802.11g tops out at 54 Mbit/s on paper and about half that in practice, less than most internet plans. If this PC is on 802.11b, g or a, either the router is set to an old "legacy" mode or one of the two is very old.'
    Test   = {
        param($Facts)
        $c = $Facts.Connection
        if (-not $c) { return New-WdResult -Status NotApplicable -Summary 'Not connected to Wi-Fi.' }
        $p = [int]$c.PhyType
        if ($p -ge 7) { return New-WdResult -Status Ok -Summary ('Connected with {0}.' -f (Get-WdPhyName $p)) }
        if ($p -lt 4) { return New-WdResult -Status NotApplicable -Summary 'The Wi-Fi standard could not be read.' }
        return New-WdResult -Status Advice -Summary ('Connected with {0}, which limits this PC to about 20-25 Mbit/s.' -f (Get-WdPhyName $p)) -Details @(
            'To do: in the router''s wireless settings, set the mode to one that includes n, ac or ax (often "mixed" or "auto").',
            'If the router has no such mode, it is too old for today''s internet speeds and is worth replacing.')
    }
}
