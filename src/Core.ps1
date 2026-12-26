# Core.ps1
# The check registry, the undo journal and the engine that applies fixes.
# Checks live in checks\*.ps1; facts are gathered in src\Scan.ps1.

$script:WdVersion = '0.1.0'
$script:WdChecks = [ordered]@{}
$script:WdStatusOrder = @{ Problem = 0; Recommended = 1; Optional = 2; Advice = 3; Ok = 4; NotApplicable = 5; Error = 6 }

# ---------- Check registration ----------

function Register-WdCheck {
    param([Parameter(Mandatory)][hashtable]$Definition)
    $d = $Definition
    foreach ($k in 'Id', 'Name', 'Impact', 'Why', 'Test') {
        if (-not $d.ContainsKey($k) -or $null -eq $d[$k] -or $d[$k] -eq '') { throw "Check '$($d.Id)' is missing '$k'." }
    }
    if ($d.Id -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw "Check id '$($d.Id)' must be lower-case words joined by dashes." }
    if ($script:WdChecks.Contains($d.Id)) { throw "Two checks use the id '$($d.Id)'." }
    if ('Big', 'Medium', 'Small' -notcontains $d.Impact) { throw "Check '$($d.Id)': Impact must be Big, Medium or Small." }
    if (-not $d.ContainsKey('Kind')) { $d.Kind = 'Change' }
    if ('Change', 'OneWay', 'Advice' -notcontains $d.Kind) { throw "Check '$($d.Id)': Kind must be Change, OneWay or Advice." }
    if ($d.Kind -eq 'Change' -and (-not $d.Apply -or -not $d.Undo)) { throw "Check '$($d.Id)' is a Change, so it needs Apply and Undo." }
    if ($d.Kind -eq 'OneWay' -and -not $d.Apply) { throw "Check '$($d.Id)' is OneWay, so it needs Apply." }
    if (-not $d.ContainsKey('Tradeoff')) { $d.Tradeoff = '' }
    $script:WdChecks[$d.Id] = $d
}

function Get-WdChecks { return @($script:WdChecks.Values) }
function Get-WdCheck { param([string]$Id); return $script:WdChecks[$Id] }

function Get-WdCheckFiles {
    param([Parameter(Mandatory)][string]$Folder)
    return @(Get-ChildItem -LiteralPath $Folder -Filter '*.ps1' | Sort-Object Name |
            Where-Object { -not $_.Name.StartsWith('_') } | ForEach-Object { $_.FullName })
}

function New-WdResult {
    param(
        [Parameter(Mandatory)][ValidateSet('Problem', 'Recommended', 'Optional', 'Ok', 'NotApplicable', 'Advice')][string]$Status,
        [Parameter(Mandatory)][string]$Summary,
        [string[]]$Details = @(),
        [object[]]$Items = @()
    )
    return [pscustomobject]@{ Status = $Status; Summary = $Summary; Details = @($Details); Items = @($Items) }
}

function New-WdItem {
    # One choice inside a list fix (one device, one task, one app).
    param([Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][string]$Label, [string]$Detail = '', [bool]$Suggested = $true, $Data = $null)
    return [pscustomobject]@{ Key = $Key; Label = $Label; Detail = $Detail; Suggested = $Suggested; Data = $Data }
}

# ---------- Running checks ----------

function Invoke-WdChecks {
    param([Parameter(Mandatory)]$Facts, [string[]]$Only)
    $results = @()
    foreach ($c in Get-WdChecks) {
        if ($Only -and $Only -notcontains $c.Id) { continue }
        try {
            $r = & $c.Test $Facts
            if (-not $r) { $r = New-WdResult -Status NotApplicable -Summary 'No result.' }
        } catch {
            $r = [pscustomobject]@{ Status = 'Error'; Summary = "Check failed: $($_.Exception.Message)"; Details = @(); Items = @() }
        }
        $results += [pscustomobject]@{ Check = $c; Result = $r }
    }
    return @($results | Sort-Object { $script:WdStatusOrder[$_.Result.Status] }, { @{ Big = 0; Medium = 1; Small = 2 }[$_.Check.Impact] })
}

# ---------- Journal ----------

function Get-WdJournalPath { return (Join-Path (Get-WdDataDir) 'journal.json') }

function Read-WdJournal {
    $p = Get-WdJournalPath
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    $raw = Get-Content -LiteralPath $p -Raw
    if (-not $raw -or -not $raw.Trim()) { return @() }
    # Windows PowerShell 5.1 returns a JSON array as one object; foreach unrolls it.
    $parsed = ConvertFrom-Json $raw
    foreach ($x in $parsed) { $x }
}

function Write-WdJournal {
    param([object[]]$Entries)
    $dir = Get-WdDataDir
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = ConvertTo-Json -InputObject @($Entries) -Depth 8
    Set-Content -LiteralPath (Get-WdJournalPath) -Value $json -Encoding UTF8
}

function Add-WdJournalEntry {
    param([Parameter(Mandatory)][string]$CheckId, [Parameter(Mandatory)][string]$Label, $UndoData)
    $entries = @(Read-WdJournal)
    $entry = [pscustomobject]@{
        Id = [guid]::NewGuid().ToString('N').Substring(0, 8)
        Time = (Get-WdNow).ToString('s')
        CheckId = $CheckId
        Label = $Label
        UndoData = $UndoData
        Undone = $false
    }
    Write-WdJournal -Entries ($entries + $entry)
    return $entry
}

function ConvertFrom-WdJournalTime {
    # Times are stored as local time in the sortable 'yyyy-MM-ddTHH:mm:ss' form.
    # PowerShell 7 turns them back into dates when it reads the JSON; 5.1 keeps text.
    param([Parameter(Mandatory)]$Text)
    if ($Text -is [datetime]) { return $Text }
    return [datetime]::ParseExact([string]$Text, 's', [Globalization.CultureInfo]::InvariantCulture)
}

# ---------- Apply and undo ----------

function Invoke-WdApply {
    # Applies one check with the chosen items. Returns the journal entry, or $null.
    param([Parameter(Mandatory)]$Check, [Parameter(Mandatory)]$Facts, [object[]]$Selected = @())
    if ($Check.Kind -eq 'Advice') { return $null }
    $undo = & $Check.Apply $Facts @($Selected)
    if ($Check.Kind -eq 'OneWay') { return [pscustomobject]@{ CheckId = $Check.Id; OneWay = $true; Result = $undo } }
    if ($null -eq $undo) { return $null }
    return Add-WdJournalEntry -CheckId $Check.Id -Label $Check.Name -UndoData $undo
}

function Invoke-WdUndoEntry {
    param([Parameter(Mandatory)]$Entry)
    $check = Get-WdCheck -Id $Entry.CheckId
    if (-not $check) { throw "This version does not know the fix '$($Entry.CheckId)', so it cannot undo it." }
    & $check.Undo $Entry.UndoData
    $entries = @(Read-WdJournal)
    foreach ($e in $entries) { if ($e.Id -eq $Entry.Id) { $e.Undone = $true } }
    Write-WdJournal -Entries $entries
}

function Get-WdOpenJournalEntries {
    return @(Read-WdJournal | Where-Object { -not $_.Undone } | Sort-Object Time -Descending)
}

