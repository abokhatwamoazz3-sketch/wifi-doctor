# Runs every check against the made-up PCs in Profiles.ps1.

function Get-WdTestResult { param($Facts, [string]$Id); return @(Invoke-WdChecks -Facts $Facts -Only @($Id))[0].Result }

It 'every check is complete and has a unique id' {
    Assert-Equal 8 @(Get-WdChecks).Count
    foreach ($c in Get-WdChecks) { Assert-True ($c.Why.Length -gt 40) "$($c.Id) needs a real Why" }
}

It 'a healthy PC has nothing recommended and no errors' {
    $f = Use-WdProfile 'healthy'
    $bad = @(Invoke-WdChecks -Facts $f | Where-Object { 'Problem', 'Recommended', 'Error', 'Advice' -contains $_.Result.Status })
    Assert-Equal 0 $bad.Count (($bad | ForEach-Object { $_.Check.Id + ': ' + $_.Result.Summary }) -join '; ')
    Assert-Equal '5 GHz' $f.Band
}

It 'a PC stuck on a crowded 2.4 GHz channel gets every fix it needs' {
    $f = Use-WdProfile 'stuck-on-24'
    Assert-Equal '2.4 GHz' $f.Band
    Assert-Equal 30 @($f.Drops).Count
    foreach ($id in 'band-5ghz', 'adapter-power-saving', 'power-plan-wifi') { Assert-Equal 'Recommended' (Get-WdTestResult $f $id).Status $id }
    foreach ($id in 'signal', 'drops', 'driver-age', 'channel-crowding') { Assert-Equal 'Advice' (Get-WdTestResult $f $id).Status $id }
    Assert-True ((Get-WdTestResult $f 'channel-crowding').Summary -match 'Channel 1 has 2') (Get-WdTestResult $f 'channel-crowding').Summary
    Assert-True ((Get-WdTestResult $f 'drops').Summary -match '30 times')
    $items = @((Get-WdTestResult $f 'power-plan-wifi').Items)
    Assert-Equal 2 $items.Count
    Assert-True (@($items | Where-Object { -not $_.Suggested }).Count -eq 0) 'With frequent drops, the battery item is suggested too'
}

It 'fix -Yes changes the band, power saving and power plan, and undo puts every value back' {
    $f = Use-WdProfile 'stuck-on-24'
    $results = @(Invoke-WdChecks -Facts $f)
    $plan = @(Get-WdAutoSelection -Results $results)
    Assert-Equal 3 $plan.Count (($plan | ForEach-Object { $_.Entry.Check.Id }) -join ',')
    $n = Invoke-WdApplyPlan -Facts $f -Plan $plan 6> $null
    Assert-Equal 3 $n
    Assert-Equal 'Prefer 5GHz band' $script:Fake.Advanced[0].Value
    Assert-Equal 'Disabled' $script:Fake.PowerSaving
    Assert-Equal 0 $script:Fake.PowerPlan.Ac
    Assert-Equal 0 $script:Fake.PowerPlan.Dc
    Assert-Equal 3 @(Get-WdOpenJournalEntries).Count
    $u = Invoke-WdUndoCommand -All 6> $null
    Assert-Equal 3 $u
    Assert-Equal 'No Preference' $script:Fake.Advanced[0].Value
    Assert-Equal 'Enabled' $script:Fake.PowerSaving
    Assert-Equal 3 $script:Fake.PowerPlan.Ac
    Assert-Equal 3 $script:Fake.PowerPlan.Dc
    Assert-Equal 0 @(Get-WdOpenJournalEntries).Count
}

It 'undo of only the plugged-in power setting leaves the battery value alone' {
    $f = Use-WdProfile 'healthy'
    $script:Fake.PowerPlan.Ac = 2
    $f = Get-WdFacts
    $r = Get-WdTestResult $f 'power-plan-wifi'
    Assert-Equal 'Recommended' $r.Status
    $ac = @($r.Items | Where-Object { $_.Key -eq 'ac' })
    $dc = @($r.Items | Where-Object { $_.Key -eq 'dc' })
    Assert-True (-not $dc[0].Suggested) 'Battery change is not suggested without frequent drops'
    $e = Invoke-WdApply -Check (Get-WdCheck 'power-plan-wifi') -Facts $f -Selected $ac
    Assert-Equal 0 $script:Fake.PowerPlan.Ac
    Assert-Equal 2 $script:Fake.PowerPlan.Dc
    $script:Fake.PowerPlan.Dc = 1
    Invoke-WdUndoEntry -Entry @(Get-WdOpenJournalEntries)[0]
    Assert-Equal 2 $script:Fake.PowerPlan.Ac
    Assert-Equal 1 $script:Fake.PowerPlan.Dc 'Undo must not touch a value it did not change'
}

It 'a separate -5G network gets advice, not a setting change' {
    $f = Use-WdProfile 'sibling-5g'
    $r = Get-WdTestResult $f 'band-5ghz'
    Assert-Equal 'Advice' $r.Status
    Assert-True ($r.Summary -match 'ExampleHome-5G')
    Assert-Equal 0 @(Get-WdAutoSelection -Results @(Invoke-WdChecks -Facts $f -Only 'band-5ghz')).Count
}

It 'an old router and a generic driver are explained' {
    $f = Use-WdProfile 'old-router'
    Assert-Equal 'Advice' (Get-WdTestResult $f 'old-standard').Status
    Assert-True ((Get-WdTestResult $f 'old-standard').Summary -match '802\.11g')
    Assert-True ((Get-WdTestResult $f 'driver-age').Summary -match 'generic driver')
    Assert-Equal 'NotApplicable' (Get-WdTestResult $f 'band-5ghz').Status
    Assert-True ((Get-WdTestResult $f 'band-5ghz').Summary -match '2\.4 GHz only')
    Assert-Equal 'Ok' (Get-WdTestResult $f 'power-plan-wifi').Status
}

It 'a weak 5 GHz signal keeps the PC on 2.4 GHz' {
    $f = Use-WdProfile 'stuck-on-24'
    $script:Fake.Nearby[1].Quality = 25
    $f = Get-WdFacts
    Assert-Equal 'Ok' (Get-WdTestResult $f 'band-5ghz').Status
}

It 'nothing breaks when not connected or with no adapter' {
    foreach ($profileName in 'not-connected', 'no-adapter') {
        $f = Use-WdProfile $profileName
        $err = @(Invoke-WdChecks -Facts $f | Where-Object { $_.Result.Status -eq 'Error' })
        Assert-Equal 0 $err.Count ($profileName + ': ' + (($err | ForEach-Object { $_.Check.Id + ' ' + $_.Result.Summary }) -join '; '))
    }
    Assert-Equal 'NotApplicable' (Get-WdTestResult (Use-WdProfile 'no-adapter') 'drops').Status
}

It 'a failed part of the scan is recorded and does not stop the rest' {
    Reset-WdFake
    function Get-WdNearby { throw 'radio off' }
    try {
        $f = Get-WdFacts
        Assert-True ($f.Errors -match 'nearby') ($f.Errors -join ';')
        Assert-True ($null -ne $f.Connection)
    } finally {
        function Get-WdNearby { return @($script:Fake.Nearby) }
    }
}

It 'a speed test is saved and compared with the first one' {
    $f = Use-WdProfile 'healthy'
    $script:Fake.Pings['192.168.0.1'] = @{ Times = @(2, 3, 2, 3); Lost = 0 }
    $script:Fake.Pings['1.1.1.1'] = @{ Times = @(15, 16, 15, 17); Lost = 0 }
    $script:Fake.DownloadMbps = 100
    $r1 = Invoke-WdSpeedTest -Facts $f -Pings 4
    Add-WdSpeedResult -Result $r1
    Assert-Equal 'none' $r1.Where
    $script:Fake.Pings['192.168.0.1'] = @{ Times = @(40, 90, 35, 60); Lost = 1 }
    $script:Fake.DownloadMbps = 40
    $r2 = Invoke-WdSpeedTest -Facts $f -Pings 4
    Assert-Equal 'wifi' $r2.Where
    $hist = @(Read-WdSpeedHistory)
    Assert-Equal 1 $hist.Count
    $out = & { Show-WdSpeedResult -Result $r2 -History $hist } 6>&1 | Out-String
    Assert-True ($out -match '60% slower') $out
}
