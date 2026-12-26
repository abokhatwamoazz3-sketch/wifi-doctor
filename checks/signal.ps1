# How strong the signal is where the PC sits.
Register-WdCheck @{
    Id     = 'signal'
    Name   = 'Signal strength'
    Impact = 'Big'
    Kind   = 'Advice'
    Why    = 'Weak signal is the most common cause of slow or dropping Wi-Fi. The router lowers the speed to keep a weak link alive, and every wall, floor and fish tank in the way costs signal. No setting on the PC can fix distance.'
    Test   = {
        param($Facts)
        $c = $Facts.Connection
        if (-not $c) { return New-WdResult -Status NotApplicable -Summary 'Not connected to Wi-Fi.' }
        $s = [int]$c.Signal
        if ($s -ge 60) { return New-WdResult -Status Ok -Summary ('Signal is good ({0}%).' -f $s) }
        $d = @()
        $d += 'To do: move the router up high and out in the open (not in a cabinet, behind a TV or on the floor).'
        $d += 'To do: keep it away from microwaves, cordless phone bases and thick walls between it and this PC.'
        if ($Facts.Band -eq '5 GHz' -or $Facts.Band -eq '6 GHz') { $d += 'You are on {0}, which is faster up close but fades sooner through walls. In a far room, 2.4 GHz may hold better.' -f $Facts.Band }
        $d += 'If the PC has to stay far away, a mesh system or a wired access point helps far more than any setting. An extender that repeats over Wi-Fi can halve the speed.'
        $word = 'fair'
        if ($s -lt 40) { $word = 'weak' }
        return New-WdResult -Status Advice -Summary ('Signal is {0} ({1}%). The link runs at {2} Mbit/s right now.' -f $word, $s, $c.RxMbps) -Details $d
    }
}
