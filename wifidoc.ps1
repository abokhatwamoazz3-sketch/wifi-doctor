<#
.SYNOPSIS
  wifi-doctor: finds why Wi-Fi on this PC is slow or keeps dropping, fixes
  the settings that are safe to fix, and tells you what to change on the
  router for the rest.

.EXAMPLE
  .\wifidoc.ps1              # menu
  .\wifidoc.ps1 scan         # what is wrong (changes nothing)
  .\wifidoc.ps1 speed        # router ping vs internet ping and a download test
  .\wifidoc.ps1 fix          # choose what to change
  .\wifidoc.ps1 fix -Yes     # apply every Recommended fix
  .\wifidoc.ps1 undo         # put settings back
  .\wifidoc.ps1 history      # changes made and past speed tests
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('menu', 'scan', 'speed', 'fix', 'undo', 'history', 'help')][string]$Command = 'menu',
    [string[]]$Only,
    [switch]$Yes,
    [switch]$IncludeOptional,
    [switch]$All,
    [switch]$NoDownload,
    [switch]$NoElevate,
    [switch]$PauseAtEnd,
    [string]$DataDir
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'src\Platform.ps1')
. (Join-Path $PSScriptRoot 'src\Analysis.ps1')
. (Join-Path $PSScriptRoot 'src\Scan.ps1')
. (Join-Path $PSScriptRoot 'src\Core.ps1')
. (Join-Path $PSScriptRoot 'src\Ui.ps1')
foreach ($checkFile in Get-WdCheckFiles (Join-Path $PSScriptRoot 'checks')) { . $checkFile }
if ($DataDir) { $script:WdDataDir = $DataDir }

if ($Command -eq 'help') { Get-Help $PSCommandPath -Detailed; return }

# Changing adapter and power settings needs administrator rights. Scan, speed
# and history only read, so they run as you.
$needsAdmin = 'menu', 'fix', 'undo'
if ($needsAdmin -contains $Command -and -not $NoElevate -and -not (Test-WdAdmin)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), $Command, '-PauseAtEnd')
    foreach ($p in 'Yes', 'IncludeOptional', 'All', 'NoDownload') { if ((Get-Variable $p -ValueOnly)) { $argList += "-$p" } }
    if ($Only) { $argList += '-Only'; $argList += ($Only -join ',') }
    if ($DataDir) { $argList += '-DataDir'; $argList += ('"{0}"' -f $DataDir) }
    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList | Out-Null
        Write-Host 'Continuing in the administrator window.'
        return
    } catch {
        Write-Host 'Administrator rights were not given; fixes cannot be applied, but the scan still works.' -ForegroundColor Yellow
    }
}

$logDir = Join-Path (Get-WdDataDir) 'logs'
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
try { Start-Transcript -Path (Join-Path $logDir ((Get-Date).ToString('yyyyMMdd-HHmmss') + "-$Command.log")) | Out-Null } catch { }

try {
    function Get-FactsOnce {
        if (-not $script:factsCache) { Write-Host 'Looking at the Wi-Fi...' -ForegroundColor DarkGray; $script:factsCache = Get-WdFacts }
        return $script:factsCache
    }
    function Show-Scan { $f = Get-FactsOnce; Show-WdFacts $f; [void](Show-WdScan -Results (Invoke-WdChecks -Facts $f -Only $Only)) }
    function Invoke-Speed {
        $f = Get-FactsOnce
        Show-WdFacts $f
        Write-WdLine ''
        $msg = 'Testing: 20 pings to the router, 20 to the internet'
        if (-not $NoDownload) { $msg += ', then a 25 MB download from Cloudflare' }
        Write-WdLine ($msg + ' (about 30 seconds)...') DarkGray
        $r = Invoke-WdSpeedTest -Facts $f -NoDownload:$NoDownload
        $hist = @(Read-WdSpeedHistory)
        Add-WdSpeedResult -Result $r
        Show-WdSpeedResult -Result $r -History $hist
    }
    switch ($Command) {
        'scan' { Show-Scan; Write-WdLine ''; Write-WdLine 'Nothing was changed. Run "fix" to choose what to change, or "speed" to measure.' Cyan }
        'speed' { Invoke-Speed }
        'fix' { [void](Invoke-WdFixCommand -Facts (Get-FactsOnce) -Yes:$Yes -IncludeOptional:$IncludeOptional -Only $Only) }
        'undo' { [void](Invoke-WdUndoCommand -All:$All -Yes:$Yes) }
        'history' { Show-WdHistory }
        'menu' {
            while ($true) {
                Write-WdLine ''
                Write-WdLine 'wifi-doctor' Cyan
                Write-WdLine '  1. Scan: what is wrong (changes nothing)'
                Write-WdLine '  2. Speed test: is it the Wi-Fi or the internet?'
                Write-WdLine '  3. Fix: choose what to change'
                Write-WdLine '  4. Undo: put settings back'
                Write-WdLine '  5. History'
                Write-WdLine '  Q. Quit'
                $c = Read-Host 'Choose'
                switch -Regex ($c) {
                    '^\s*1' { Show-Scan }
                    '^\s*2' { Invoke-Speed }
                    '^\s*3' { [void](Invoke-WdFixCommand -Facts (Get-FactsOnce)); $script:factsCache = $null }
                    '^\s*4' { [void](Invoke-WdUndoCommand); $script:factsCache = $null }
                    '^\s*5' { Show-WdHistory }
                    '^\s*[qQ]' { return }
                }
            }
        }
    }
} finally {
    try { Stop-Transcript | Out-Null } catch { }
    if ($PauseAtEnd) { Read-Host 'Press Enter to close' | Out-Null }
}
