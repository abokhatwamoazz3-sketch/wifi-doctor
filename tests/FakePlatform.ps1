# FakePlatform.ps1
# Replaces every function in src/Platform.ps1 with a fake that reads and
# writes $script:Fake, so the checks can be tested on any OS.

function Reset-WdFake {
    param([hashtable]$Options = @{})
    $script:Fake = @{
        Admin = $true
        Calls = New-Object System.Collections.ArrayList
        Adapter = [pscustomobject]@{ Name = 'Wi-Fi'; Description = 'Example Wireless AX201 160MHz'; Status = 'Up'; DriverVersion = '23.40.0.4'; DriverDate = (Get-Date).AddDays(-200); DriverProvider = 'Intel'; LinkMbps = 866 }
        Connection = [pscustomobject]@{ Ssid = 'ExampleHome'; Bssid = '02:00:00:aa:00:01'; PhyType = 10; Signal = 80; RxMbps = 866; TxMbps = 866; Channel = 36; Adapter = 'Example Wireless AX201 160MHz' }
        Nearby = @()
        Advanced = @()
        PowerSaving = 'Disabled'
        Scheme = '381b4222-f694-41f0-9685-ff5bb260df2e'
        PowerPlan = [pscustomobject]@{ Ac = [int64]0; Dc = [int64]2 }
        Events = @()
        HasBattery = $true
        Gateway = '192.168.0.1'
        Pings = @{}
        DownloadMbps = 120.5
    }
    foreach ($k in $Options.Keys) { $script:Fake[$k] = $Options[$k] }
}

function Test-WdAdmin { return [bool]$script:Fake.Admin }
function Get-WdNow { return (Get-Date) }
function Import-WdWlanApi { }
function Get-WdConnection { return $script:Fake.Connection }
function Get-WdNearby { return @($script:Fake.Nearby) }
function Get-WdAdapter { return $script:Fake.Adapter }
function Get-WdAdvancedProperties { param([string]$Adapter); return @($script:Fake.Advanced) }

function Set-WdAdvancedProperty {
    param([string]$Adapter, [string]$Keyword, [string]$Value)
    [void]$script:Fake.Calls.Add("adv $Keyword=$Value")
    foreach ($p in $script:Fake.Advanced) { if ($p.Keyword -eq $Keyword) { $p.Value = $Value } }
}

function Get-WdAdapterPowerSaving { param([string]$Adapter); return $script:Fake.PowerSaving }
function Set-WdAdapterPowerSaving { param([string]$Adapter, [string]$Value); [void]$script:Fake.Calls.Add("allow-off=$Value"); $script:Fake.PowerSaving = $Value }

function Get-WdActiveScheme { return $script:Fake.Scheme }
function Get-WdPowerSetting {
    param([string]$Scheme, [string]$Sub, [string]$Setting)
    if (-not $script:Fake.PowerPlan) { return $null }
    return [pscustomobject]@{ Ac = $script:Fake.PowerPlan.Ac; Dc = $script:Fake.PowerPlan.Dc }
}
function Set-WdPowerSetting {
    param([string]$Scheme, [string]$Sub, [string]$Setting, [AllowNull()]$Ac = $null, [AllowNull()]$Dc = $null)
    [void]$script:Fake.Calls.Add("powerplan ac=$Ac dc=$Dc")
    if ($null -ne $Ac) { $script:Fake.PowerPlan.Ac = [int64]$Ac }
    if ($null -ne $Dc) { $script:Fake.PowerPlan.Dc = [int64]$Dc }
}

function Get-WdWlanEvents { param([int]$Days = 7); return @($script:Fake.Events) }
function Test-WdOnBattery { return [pscustomobject]@{ HasBattery = [bool]$script:Fake.HasBattery } }
function Get-WdGateway { return $script:Fake.Gateway }

function Invoke-WdPing {
    param([string]$Target, [int]$Count = 20, [int]$TimeoutMs = 1000)
    $p = $script:Fake.Pings[$Target]
    if (-not $p) { $p = @{ Times = @(1..$Count | ForEach-Object { 20 }); Lost = 0 } }
    return [pscustomobject]@{ Target = $Target; Times = @($p.Times); Lost = $p.Lost; Sent = (@($p.Times).Count + $p.Lost) }
}

function Invoke-WdDownloadTest { param([int64]$Bytes, [int]$TimeoutSeconds); return $script:Fake.DownloadMbps }
