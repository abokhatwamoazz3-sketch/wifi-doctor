# Ui.ps1
# Everything that prints or asks. Kept apart from Core so the engine can be tested.

function Write-WdLine { param([string]$Text = '', [string]$Color = 'Gray'); Write-Host $Text -ForegroundColor $Color }

function Write-WdWrapped {
    param([string]$Text, [string]$Indent = '      ', [string]$Color = 'Gray', [int]$Width = 92)
    $line = $Indent
    foreach ($w in ($Text -split '\s+')) {
        if ($line.Length + $w.Length + 1 -gt $Width -and $line.Trim()) { Write-WdLine $line $Color; $line = $Indent }
        if ($line.Trim()) { $line += ' ' }
        $line += $w
    }
    if ($line.Trim()) { Write-WdLine $line $Color }
}

function Get-WdStatusColor {
    param([string]$Status)
    switch ($Status) { 'Problem' { 'Red' } 'Recommended' { 'Yellow' } 'Optional' { 'Cyan' } 'Advice' { 'Magenta' } 'Ok' { 'Green' } 'Error' { 'Red' } default { 'DarkGray' } }
}

function Show-WdFacts {
    param([Parameter(Mandatory)]$Facts)
    Write-WdLine ''
    Write-WdLine ("wifi-doctor {0}" -f $script:WdVersion) Cyan
    if ($Facts.Adapter) { Write-WdLine ("  Adapter: {0}" -f $Facts.Adapter.Description) }
    else { Write-WdLine '  No Wi-Fi adapter was found (or it is turned off in Windows).' Yellow }
    if ($Facts.Connection) {
        $c = $Facts.Connection
        $color = 'Gray'
        if ($c.Signal -lt 50) { $color = 'Yellow' }
        Write-WdLine ("  Connected to {0}: {1}, channel {2}, {3}, signal {4}%, link {5} Mbit/s" -f $c.Ssid, $Facts.Band, $c.Channel, (Get-WdPhyName $c.PhyType), $c.Signal, $c.RxMbps) $color
    } elseif ($Facts.Adapter) {
        Write-WdLine '  Not connected to a Wi-Fi network right now, so only the settings can be checked.' Yellow
    }
    if (-not $Facts.IsAdmin) { Write-WdLine '  Not running as administrator: fixes need it, and some settings cannot be read.' Yellow }
}

function Show-WdScan {
    param([Parameter(Mandatory)][object[]]$Results)
    $n = 0
    $numbered = @()
    foreach ($r in $Results) {
        $s = $r.Result.Status
        if ($s -eq 'NotApplicable') { continue }
        Write-WdLine ''
        $tag = $s.ToUpper()
        if ($s -eq 'Problem') { $tag = 'FOUND' }
        if ($s -eq 'Recommended' -or $s -eq 'Optional') {
            $n++
            $numbered += $r
            Write-WdLine ("{0,2}. [{1}] {2}" -f $n, $tag, $r.Check.Name) (Get-WdStatusColor $s)
        } else {
            Write-WdLine ("    [{0}] {1}" -f $tag, $r.Check.Name) (Get-WdStatusColor $s)
        }
        Write-WdWrapped $r.Result.Summary
        foreach ($d in $r.Result.Details) {
            $c = 'DarkGray'
            if ($d -like 'To do:*') { $c = 'Gray' }
            Write-WdWrapped ('- ' + $d) '      ' $c
        }
        if ($s -eq 'Recommended' -or $s -eq 'Optional') {
            Write-WdWrapped ('Why: ' + $r.Check.Why) '      ' 'DarkGray'
            if ($r.Check.Tradeoff) { Write-WdWrapped ('You give up: ' + $r.Check.Tradeoff) '      ' 'DarkGray' }
            foreach ($i in $r.Result.Items) {
                $mark = ' '
                if ($i.Suggested) { $mark = '*' }
                $extra = ''
                if ($i.Detail) { $extra = '  (' + $i.Detail + ')' }
                Write-WdLine ("        {0} {1}{2}" -f $mark, $i.Label, $extra) DarkGray
            }
        }
    }
    $na = @($Results | Where-Object { $_.Result.Status -eq 'NotApplicable' }).Count
    if ($na) { Write-WdLine ''; Write-WdLine ("    {0} check(s) do not apply to this PC." -f $na) DarkGray }
    return $numbered
}

function ConvertFrom-WdNumberList {
    # "1,3 5-7" -> 1,3,5,6,7
    param([string]$Text, [int]$Max)
    $out = @()
    foreach ($part in ($Text -split '[,\s]+')) {
        if ($part -match '^(\d+)-(\d+)$') { $a = [int]$Matches[1]; $b = [int]$Matches[2]; for ($i = $a; $i -le $b; $i++) { $out += $i } }
        elseif ($part -match '^\d+$') { $out += [int]$part }
    }
    return @($out | Where-Object { $_ -ge 1 -and $_ -le $Max } | Select-Object -Unique)
}

function Get-WdAutoSelection {
    # What "fix -Yes" applies: Recommended changes (plus Optional with
    # -IncludeOptional), each with its suggested items.
    param([Parameter(Mandatory)][object[]]$Results, [switch]$IncludeOptional, [string[]]$Only)
    $out = @()
    foreach ($r in $Results) {
        if ($r.Check.Kind -eq 'Advice') { continue }
        if ($r.Check.AskFirst -and -not ($Only -and $Only -contains $r.Check.Id)) { continue }
        $ok = $r.Result.Status -eq 'Recommended' -or ($IncludeOptional -and $r.Result.Status -eq 'Optional')
        if (-not $ok) { continue }
        $items = @($r.Result.Items | Where-Object { $_.Suggested })
        if ($r.Result.Items.Count -gt 0 -and $items.Count -eq 0) { continue }
        $out += [pscustomobject]@{ Entry = $r; Items = $items }
    }
    return $out
}

function Read-WdItemChoice {
    param([Parameter(Mandatory)]$Entry)
    $items = @($Entry.Result.Items)
    if ($items.Count -eq 0) { return @() }
    Write-WdLine ("  {0}:" -f $Entry.Check.Name) Cyan
    for ($i = 0; $i -lt $items.Count; $i++) {
        $mark = ' '
        if ($items[$i].Suggested) { $mark = '*' }
        $extra = ''
        if ($items[$i].Detail) { $extra = '  (' + $items[$i].Detail + ')' }
        Write-WdLine ("    {0,2}. {1} {2}{3}" -f ($i + 1), $mark, $items[$i].Label, $extra)
    }
    $a = Read-Host '  Which ones? Enter for the ones marked *, numbers like 1,3, A for all, N for none'
    if (-not $a.Trim()) { return @($items | Where-Object { $_.Suggested }) }
    if ($a -match '^\s*[aA]') { return $items }
    if ($a -match '^\s*[nN]') { return @() }
    return @(ConvertFrom-WdNumberList -Text $a -Max $items.Count | ForEach-Object { $items[$_ - 1] })
}

function Invoke-WdApplyPlan {
    param([Parameter(Mandatory)]$Facts, [Parameter(Mandatory)][object[]]$Plan)
    $applied = 0
    $adapterTouched = $false
    foreach ($p in $Plan) {
        $c = $p.Entry.Check
        if ($p.Entry.Result.Items.Count -gt 0 -and @($p.Items).Count -eq 0) { continue }
        try {
            $entry = Invoke-WdApply -Check $c -Facts $Facts -Selected @($p.Items)
            if ($entry) { $applied++; Write-WdLine ("  done   {0}" -f $c.Name) Green; if ($c.ResetsAdapter) { $adapterTouched = $true } }
            else { Write-WdLine ("  skip   {0} (nothing to change)" -f $c.Name) DarkGray }
        } catch {
            Write-WdLine ("  failed {0}: {1}" -f $c.Name, $_.Exception.Message) Red
        }
    }
    Write-WdLine ''
    if ($applied -gt 0) {
        if ($adapterTouched) { Write-WdLine 'The Wi-Fi adapter restarts when its settings change, so the connection drops for a few seconds.' DarkGray }
        Write-WdLine 'Run "speed" again in a minute to see the difference. Every change can be undone with: undo' DarkGray
    }
    return $applied
}

function Invoke-WdFixCommand {
    param([Parameter(Mandatory)]$Facts, [switch]$Yes, [switch]$IncludeOptional, [string[]]$Only)
    $results = @(Invoke-WdChecks -Facts $Facts -Only $Only)
    if ($Yes) {
        $plan = @(Get-WdAutoSelection -Results $results -IncludeOptional:$IncludeOptional -Only $Only)
        if ($plan.Count -eq 0) { Write-WdLine 'Nothing recommended to change.' Green; return 0 }
        return Invoke-WdApplyPlan -Facts $Facts -Plan $plan
    }
    Show-WdFacts $Facts
    $numbered = @(Show-WdScan -Results $results)
    $changeable = @($numbered | Where-Object { $_.Check.Kind -ne 'Advice' })
    if ($changeable.Count -eq 0) { Write-WdLine ''; Write-WdLine 'Nothing to change in the settings. Any advice above is for you or your router.' Green; return 0 }
    Write-WdLine ''
    $a = Read-Host 'Which fixes? R = all Recommended, A = all, numbers like 1,3, Enter = none'
    $chosen = @()
    if ($a -match '^\s*[rR]') { $chosen = @($numbered | Where-Object { $_.Result.Status -eq 'Recommended' }) }
    elseif ($a -match '^\s*[aA]') { $chosen = $numbered }
    elseif ($a.Trim()) { $chosen = @(ConvertFrom-WdNumberList -Text $a -Max $numbered.Count | ForEach-Object { $numbered[$_ - 1] }) }
    $chosen = @($chosen | Where-Object { $_.Check.Kind -ne 'Advice' })
    if ($chosen.Count -eq 0) { Write-WdLine 'Nothing changed.'; return 0 }
    $plan = @()
    foreach ($c in $chosen) {
        $items = @()
        if ($c.Result.Items.Count -gt 0) { $items = @(Read-WdItemChoice -Entry $c) }
        $plan += [pscustomobject]@{ Entry = $c; Items = $items }
    }
    return Invoke-WdApplyPlan -Facts $Facts -Plan $plan
}

function Invoke-WdUndoCommand {
    param([switch]$All, [switch]$Yes)
    $open = @(Get-WdOpenJournalEntries)
    if ($open.Count -eq 0) { Write-WdLine 'There is nothing to undo.' Green; return 0 }
    $pick = $open
    if (-not $All) {
        for ($i = 0; $i -lt $open.Count; $i++) {
            Write-WdLine ("  {0,2}. {1}  ({2})" -f ($i + 1), $open[$i].Label, ((ConvertFrom-WdJournalTime $open[$i].Time).ToString('yyyy-MM-dd HH:mm')))
        }
        $a = Read-Host 'Undo which? A = all, numbers like 1,2, Enter = none'
        if ($a -match '^\s*[aA]') { $pick = $open }
        elseif ($a.Trim()) { $pick = @(ConvertFrom-WdNumberList -Text $a -Max $open.Count | ForEach-Object { $open[$_ - 1] }) }
        else { return 0 }
    }
    $n = 0
    foreach ($e in $pick) {
        try { Invoke-WdUndoEntry -Entry $e; $n++; Write-WdLine ("  undone {0}" -f $e.Label) Green }
        catch { Write-WdLine ("  failed {0}: {1}" -f $e.Label, $_.Exception.Message) Red }
    }
    return $n
}



function Format-WdMs { param($Value); if ($null -eq $Value) { return 'no reply' } return ('{0} ms' -f $Value) }

function Show-WdSpeedResult {
    param([Parameter(Mandatory)]$Result, [object[]]$History = @())
    Write-WdLine ''
    Write-WdLine ('  To the router:   {0}, {1}% lost, jitter {2} ms' -f (Format-WdMs $Result.RouterMs), $Result.RouterLoss, $Result.RouterJitter)
    Write-WdLine ('  To the internet: {0}, {1}% lost, jitter {2} ms' -f (Format-WdMs $Result.InternetMs), $Result.InternetLoss, $Result.InternetJitter)
    if ($null -ne $Result.DownloadMbps) { Write-WdLine ('  Download:        {0} Mbit/s' -f $Result.DownloadMbps) }
    else { Write-WdLine '  Download:        not measured' DarkGray }
    $color = 'Green'
    if ($Result.Where -eq 'wifi') { $color = 'Yellow' } elseif ($Result.Where -eq 'internet') { $color = 'Cyan' }
    Write-WdLine ''
    Write-WdWrapped $Result.Verdict '  ' $color
    $earlier = @($History)
    if ($earlier.Count) {
        $first = $earlier[0]
        Write-WdLine ''
        $t = (ConvertFrom-WdJournalTime $first.Time).ToString('yyyy-MM-dd HH:mm')
        $line = '  First test ({0}): internet {1}' -f $t, (Format-WdMs $first.InternetMs)
        if ($null -ne $first.DownloadMbps) { $line += (', download {0} Mbit/s' -f $first.DownloadMbps) }
        Write-WdLine $line DarkGray
        if ($null -ne $first.DownloadMbps -and $null -ne $Result.DownloadMbps -and [double]$first.DownloadMbps -gt 0) {
            $pct = [math]::Round(100 * ([double]$Result.DownloadMbps - [double]$first.DownloadMbps) / [double]$first.DownloadMbps)
            $word = 'faster'
            if ($pct -lt 0) { $word = 'slower' }
            Write-WdLine ('  Download is {0}% {1} than the first test. Speed tests vary by 10-20% on their own, so run it a few times before drawing conclusions.' -f [math]::Abs($pct), $word) DarkGray
        }
    }
}

function Show-WdHistory {
    $entries = @(Read-WdJournal | Sort-Object Time)
    Write-WdLine ''
    Write-WdLine 'Changes' Cyan
    if ($entries.Count -eq 0) { Write-WdLine '  None yet.' DarkGray }
    foreach ($e in $entries) {
        $state = 'active'
        if ($e.Undone) { $state = 'undone' }
        Write-WdLine ('  {0}  {1}  ({2})' -f (ConvertFrom-WdJournalTime $e.Time).ToString('yyyy-MM-dd HH:mm'), $e.Label, $state)
    }
    $tests = @(Read-WdSpeedHistory)
    Write-WdLine ''
    Write-WdLine 'Speed tests' Cyan
    if ($tests.Count -eq 0) { Write-WdLine '  None yet. Run: speed' DarkGray }
    foreach ($t in $tests) {
        $dl = 'n/a'
        if ($null -ne $t.DownloadMbps) { $dl = '{0} Mbit/s' -f $t.DownloadMbps }
        Write-WdLine ('  {0}  router {1}, internet {2}, download {3}  [{4}]' -f (ConvertFrom-WdJournalTime $t.Time).ToString('yyyy-MM-dd HH:mm'), (Format-WdMs $t.RouterMs), (Format-WdMs $t.InternetMs), $dl, $t.Band)
    }
}
