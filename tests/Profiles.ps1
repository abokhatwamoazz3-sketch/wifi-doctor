# Profiles.ps1
# Made-up PCs for the tests. Every name, address and MAC here is invented.

function New-WdAp {
    param([string]$Ssid, [string]$Bssid, [int64]$FrequencyMhz, [int]$Quality = 60)
    $khz = $FrequencyMhz * 1000
    return [pscustomobject]@{ Ssid = $Ssid; Bssid = $Bssid; Rssi = [int](-100 + $Quality / 2); Quality = $Quality; FrequencyKhz = $khz; Channel = (ConvertTo-WdChannel -FrequencyKhz $khz); Band = (Get-WdBand -FrequencyKhz $khz) }
}

function New-WdDropEvents {
    # $Count quick drops (reconnect after 10 s) spread over the last 6 days.
    param([int]$Count, [string]$Ssid = 'ExampleHome')
    $out = @()
    $start = (Get-Date).AddDays(-6)
    for ($i = 0; $i -lt $Count; $i++) {
        $t = $start.AddMinutes(37 * $i)
        $out += [pscustomobject]@{ Time = $t; Id = 8003; Ssid = $Ssid }
        $out += [pscustomobject]@{ Time = $t.AddSeconds(10); Id = 8001; Ssid = $Ssid }
    }
    return $out
}

function New-WdBandProperty {
    param([string]$Value = 'No Preference')
    return [pscustomobject]@{ DisplayName = 'Preferred Band'; Keyword = 'RoamingPreferredBandType'; Value = $Value; Valid = @('No Preference', 'Prefer 2.4GHz band', 'Prefer 5GHz band') }
}

function Use-WdProfile {
    param([Parameter(Mandatory)][string]$Name)
    switch ($Name) {
        'healthy' {
            Reset-WdFake @{ Nearby = @(
                    (New-WdAp 'ExampleHome' '02:00:00:aa:00:01' 5180 80),
                    (New-WdAp 'ExampleHome' '02:00:00:aa:00:02' 2412 85),
                    (New-WdAp 'Neighbor-A' '02:00:00:bb:00:01' 2437 40),
                    (New-WdAp 'Neighbor-B' '02:00:00:cc:00:01' 5745 30))
                Advanced = @(New-WdBandProperty 'No Preference')
                Events = @(New-WdDropEvents -Count 2) }
        }
        'stuck-on-24' {
            Reset-WdFake @{
                Connection = [pscustomobject]@{ Ssid = 'ExampleHome'; Bssid = '02:00:00:aa:00:02'; PhyType = 7; Signal = 45; RxMbps = 72; TxMbps = 65; Channel = 6; Adapter = 'Example Wireless-AC 9560' }
                Adapter = [pscustomobject]@{ Name = 'Wi-Fi'; Description = 'Example Wireless-AC 9560'; Status = 'Up'; DriverVersion = '20.70.0.5'; DriverDate = (Get-Date).AddDays(-1200); DriverProvider = 'Intel'; LinkMbps = 72 }
                Nearby = @(
                    (New-WdAp 'ExampleHome' '02:00:00:aa:00:02' 2437 45),
                    (New-WdAp 'ExampleHome' '02:00:00:aa:00:01' 5180 62),
                    (New-WdAp 'Apt-3B' '02:00:00:01:00:01' 2437 50),
                    (New-WdAp 'Apt-4A' '02:00:00:02:00:01' 2437 40),
                    (New-WdAp 'Apt-2C' '02:00:00:03:00:01' 2442 35),
                    (New-WdAp 'CoffeeGuest' '02:00:00:04:00:01' 2427 30),
                    (New-WdAp 'Printer-77' '02:00:00:05:00:01' 2447 25),
                    (New-WdAp 'Apt-5D' '02:00:00:06:00:01' 2412 20))
                Advanced = @(New-WdBandProperty 'No Preference')
                PowerSaving = 'Enabled'
                PowerPlan = [pscustomobject]@{ Ac = [int64]3; Dc = [int64]3 }
                Events = @(New-WdDropEvents -Count 30) + @(
                    [pscustomobject]@{ Time = (Get-Date).AddHours(-30); Id = 8003; Ssid = 'ExampleHome' },
                    [pscustomobject]@{ Time = (Get-Date).AddHours(-22); Id = 8001; Ssid = 'ExampleHome' })
            }
        }
        'old-router' {
            Reset-WdFake @{
                Connection = [pscustomobject]@{ Ssid = 'OldLinksys'; Bssid = '02:00:00:dd:00:01'; PhyType = 6; Signal = 70; RxMbps = 54; TxMbps = 54; Channel = 11; Adapter = 'Example 802.11n Adapter' }
                Adapter = [pscustomobject]@{ Name = 'Wi-Fi'; Description = 'Example 802.11n Adapter'; Status = 'Up'; DriverVersion = '10.0.19041.1'; DriverDate = [datetime]'2006-06-21'; DriverProvider = 'Microsoft'; LinkMbps = 54 }
                Nearby = @((New-WdAp 'OldLinksys' '02:00:00:dd:00:01' 2462 70))
                PowerPlan = [pscustomobject]@{ Ac = [int64]0; Dc = [int64]0 }
                HasBattery = $false
            }
        }
        'sibling-5g' {
            Reset-WdFake @{
                Connection = [pscustomobject]@{ Ssid = 'ExampleHome'; Bssid = '02:00:00:aa:00:02'; PhyType = 7; Signal = 75; RxMbps = 144; TxMbps = 144; Channel = 1; Adapter = 'Example Wireless' }
                Nearby = @((New-WdAp 'ExampleHome' '02:00:00:aa:00:02' 2412 75), (New-WdAp 'ExampleHome-5G' '02:00:00:aa:00:01' 5200 66))
                Advanced = @(New-WdBandProperty 'No Preference')
            }
        }
        'not-connected' { Reset-WdFake @{ Connection = $null } }
        'no-adapter' { Reset-WdFake @{ Connection = $null; Adapter = $null; PowerPlan = $null } }
        default { throw "No profile named $Name" }
    }
    return (Get-WdFacts)
}
