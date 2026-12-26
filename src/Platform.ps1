# Platform.ps1
# Every call that touches the real machine or the network goes through a
# function in this file. Tests replace these functions with fakes.
# Keep this file ASCII only: Windows PowerShell 5.1 reads scripts as ANSI.

function Test-WdAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-WdNow { return (Get-Date) }

function Get-WdDataDir {
    if ($script:WdDataDir) { return $script:WdDataDir }
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = [IO.Path]::GetTempPath() }
    return (Join-Path $base 'WifiDoctor')
}

# ---------- Wi-Fi through the Windows WLAN API (same on every Windows language) ----------

$script:WdWlanLoaded = $false
function Import-WdWlanApi {
    if ($script:WdWlanLoaded) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class WdWlan {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct WLAN_INTERFACE_INFO { public Guid Guid; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Description; public int State; }
    [StructLayout(LayoutKind.Sequential)]
    public struct DOT11_SSID { public uint Length; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 32)] public byte[] Ssid; }
    [StructLayout(LayoutKind.Sequential)]
    struct WLAN_ASSOCIATION_ATTRIBUTES {
        public DOT11_SSID Ssid; public int BssType; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 6)] public byte[] Bssid;
        public int PhyType; public uint PhyIndex; public uint SignalQuality; public uint RxRate; public uint TxRate;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct WLAN_SECURITY_ATTRIBUTES { public int SecurityEnabled; public int OneXEnabled; public int AuthAlgorithm; public int CipherAlgorithm; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct WLAN_CONNECTION_ATTRIBUTES {
        public int State; public int Mode; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Profile;
        public WLAN_ASSOCIATION_ATTRIBUTES Association; public WLAN_SECURITY_ATTRIBUTES Security;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct WLAN_BSS_ENTRY {
        public DOT11_SSID Ssid; public uint PhyId; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 6)] public byte[] Bssid;
        public int BssType; public int PhyType; public int Rssi; public uint LinkQuality; public byte InRegDomain;
        public ushort BeaconPeriod; public ulong Timestamp; public ulong HostTimestamp; public ushort Capability;
        public uint ChCenterFrequency; public uint RateSetLength; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 126)] public ushort[] RateSet;
        public uint IeOffset; public uint IeSize;
    }
    public class Connection { public string Ssid; public string Bssid; public int PhyType; public uint Signal; public uint RxKbps; public uint TxKbps; public uint Channel; public string Adapter; }
    public class Bss { public string Ssid; public string Bssid; public int Rssi; public uint Quality; public uint FrequencyKhz; }

    [DllImport("wlanapi.dll")] static extern uint WlanOpenHandle(uint ver, IntPtr res, out uint negotiated, out IntPtr handle);
    [DllImport("wlanapi.dll")] static extern uint WlanCloseHandle(IntPtr handle, IntPtr res);
    [DllImport("wlanapi.dll")] static extern uint WlanEnumInterfaces(IntPtr handle, IntPtr res, out IntPtr list);
    [DllImport("wlanapi.dll")] static extern uint WlanQueryInterface(IntPtr handle, ref Guid g, int opcode, IntPtr res, out uint size, out IntPtr data, IntPtr type);
    [DllImport("wlanapi.dll")] static extern uint WlanGetNetworkBssList(IntPtr handle, ref Guid g, IntPtr ssid, int bssType, bool secure, IntPtr res, out IntPtr list);
    [DllImport("wlanapi.dll")] static extern void WlanFreeMemory(IntPtr p);

    static string Mac(byte[] b) { return BitConverter.ToString(b).Replace('-', ':').ToLower(); }
    static string Name(DOT11_SSID s) { return System.Text.Encoding.UTF8.GetString(s.Ssid, 0, (int)Math.Min(s.Length, 32)); }

    static List<WLAN_INTERFACE_INFO> Interfaces(IntPtr h) {
        var result = new List<WLAN_INTERFACE_INFO>();
        IntPtr list;
        if (WlanEnumInterfaces(h, IntPtr.Zero, out list) != 0) return result;
        try {
            int count = Marshal.ReadInt32(list);
            int size = Marshal.SizeOf(typeof(WLAN_INTERFACE_INFO));
            for (int i = 0; i < count; i++) result.Add((WLAN_INTERFACE_INFO)Marshal.PtrToStructure(new IntPtr(list.ToInt64() + 8 + i * size), typeof(WLAN_INTERFACE_INFO)));
        } finally { WlanFreeMemory(list); }
        return result;
    }

    public static Connection Current() {
        IntPtr h; uint v;
        if (WlanOpenHandle(2, IntPtr.Zero, out v, out h) != 0) return null;
        try {
            foreach (var itf in Interfaces(h)) {
                Guid g = itf.Guid; uint size; IntPtr data;
                if (WlanQueryInterface(h, ref g, 7, IntPtr.Zero, out size, out data, IntPtr.Zero) != 0) continue;
                var c = new Connection();
                try {
                    var a = (WLAN_CONNECTION_ATTRIBUTES)Marshal.PtrToStructure(data, typeof(WLAN_CONNECTION_ATTRIBUTES));
                    if (a.State != 1) continue;
                    c.Ssid = Name(a.Association.Ssid); c.Bssid = Mac(a.Association.Bssid); c.PhyType = a.Association.PhyType;
                    c.Signal = a.Association.SignalQuality; c.RxKbps = a.Association.RxRate; c.TxKbps = a.Association.TxRate; c.Adapter = itf.Description;
                } finally { WlanFreeMemory(data); }
                if (WlanQueryInterface(h, ref g, 8, IntPtr.Zero, out size, out data, IntPtr.Zero) == 0) {
                    try { c.Channel = (uint)Marshal.ReadInt32(data); } finally { WlanFreeMemory(data); }
                }
                return c;
            }
        } finally { WlanCloseHandle(h, IntPtr.Zero); }
        return null;
    }

    public static List<Bss> Nearby() {
        var result = new List<Bss>();
        IntPtr h; uint v;
        if (WlanOpenHandle(2, IntPtr.Zero, out v, out h) != 0) return result;
        try {
            foreach (var itf in Interfaces(h)) {
                Guid g = itf.Guid; IntPtr list;
                if (WlanGetNetworkBssList(h, ref g, IntPtr.Zero, 1, false, IntPtr.Zero, out list) != 0) continue;
                try {
                    int count = Marshal.ReadInt32(list, 4);
                    int size = Marshal.SizeOf(typeof(WLAN_BSS_ENTRY));
                    for (int i = 0; i < count; i++) {
                        var e = (WLAN_BSS_ENTRY)Marshal.PtrToStructure(new IntPtr(list.ToInt64() + 8 + i * size), typeof(WLAN_BSS_ENTRY));
                        result.Add(new Bss { Ssid = Name(e.Ssid), Bssid = Mac(e.Bssid), Rssi = e.Rssi, Quality = e.LinkQuality, FrequencyKhz = e.ChCenterFrequency });
                    }
                } finally { WlanFreeMemory(list); }
            }
        } finally { WlanCloseHandle(h, IntPtr.Zero); }
        return result;
    }
}
'@
    $script:WdWlanLoaded = $true
}

function Get-WdConnection {
    # The Wi-Fi network this PC is connected to now, or $null.
    Import-WdWlanApi
    $c = [WdWlan]::Current()
    if (-not $c) { return $null }
    return [pscustomobject]@{
        Ssid = $c.Ssid; Bssid = $c.Bssid; PhyType = [int]$c.PhyType; Signal = [int]$c.Signal
        RxMbps = [math]::Round($c.RxKbps / 1000); TxMbps = [math]::Round($c.TxKbps / 1000); Channel = [int]$c.Channel; Adapter = $c.Adapter
    }
}

function Get-WdNearby {
    # Every access point the adapter can hear, with its frequency.
    Import-WdWlanApi
    return @([WdWlan]::Nearby() | ForEach-Object {
            [pscustomobject]@{ Ssid = $_.Ssid; Bssid = $_.Bssid; Rssi = [int]$_.Rssi; Quality = [int]$_.Quality; FrequencyKhz = [int64]$_.FrequencyKhz; Channel = (ConvertTo-WdChannel -FrequencyKhz $_.FrequencyKhz); Band = (Get-WdBand -FrequencyKhz $_.FrequencyKhz) }
        })
}

# ---------- Adapter ----------

function Get-WdAdapter {
    # The Wi-Fi adapter (physical medium "Native 802.11").
    $a = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.NdisPhysicalMedium -eq 9 -or $_.PhysicalMediaType -match '802\.11' } | Sort-Object { $_.Status -ne 'Up' })
    if ($a.Count -eq 0) { return $null }
    $x = $a[0]
    $date = $null
    try { $date = [datetime]$x.DriverDate } catch { }
    return [pscustomobject]@{ Name = $x.Name; Description = $x.InterfaceDescription; Status = [string]$x.Status; DriverVersion = [string]$x.DriverVersion; DriverDate = $date; DriverProvider = [string]$x.DriverProvider; LinkMbps = [int64]($x.ReceiveLinkSpeed / 1000000) }
}

function Get-WdAdvancedProperties {
    param([Parameter(Mandatory)][string]$Adapter)
    return @(Get-NetAdapterAdvancedProperty -Name $Adapter -ErrorAction SilentlyContinue | ForEach-Object {
            [pscustomobject]@{ DisplayName = [string]$_.DisplayName; Keyword = [string]$_.RegistryKeyword; Value = [string]$_.DisplayValue; Valid = @($_.ValidDisplayValues) }
        })
}

function Set-WdAdvancedProperty {
    param([Parameter(Mandatory)][string]$Adapter, [Parameter(Mandatory)][string]$Keyword, [Parameter(Mandatory)][string]$Value)
    Set-NetAdapterAdvancedProperty -Name $Adapter -RegistryKeyword $Keyword -DisplayValue $Value -ErrorAction Stop
}

function Get-WdAdapterPowerSaving {
    # "Allow the computer to turn off this device to save power" in Device Manager.
    param([Parameter(Mandatory)][string]$Adapter)
    $p = Get-NetAdapterPowerManagement -Name $Adapter -ErrorAction SilentlyContinue
    if (-not $p) { return $null }
    return [string]$p.AllowComputerToTurnOffDevice
}

function Set-WdAdapterPowerSaving {
    param([Parameter(Mandatory)][string]$Adapter, [Parameter(Mandatory)][string]$Value)
    $p = Get-NetAdapterPowerManagement -Name $Adapter -ErrorAction Stop
    $p.AllowComputerToTurnOffDevice = $Value
    $p | Set-NetAdapterPowerManagement -ErrorAction Stop
}

# ---------- Power plan (Wireless Adapter Settings > Power Saving Mode) ----------

function Get-WdActiveScheme {
    $out = & powercfg.exe /getactivescheme 2>&1
    $m = [regex]::Match(($out -join ' '), '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
    if ($m.Success) { return $m.Value.ToLower() }
    return $null
}

function Get-WdPowerSetting {
    param([Parameter(Mandatory)][string]$Scheme, [Parameter(Mandatory)][string]$Sub, [Parameter(Mandatory)][string]$Setting)
    $out = & powercfg.exe /query $Scheme $Sub $Setting 2>&1
    if ($LASTEXITCODE -ne 0) { return $null }
    return ConvertFrom-WdPowercfgQuery -Lines @($out | ForEach-Object { [string]$_ })
}

function Set-WdPowerSetting {
    param([Parameter(Mandatory)][string]$Scheme, [Parameter(Mandatory)][string]$Sub, [Parameter(Mandatory)][string]$Setting, [AllowNull()]$Ac = $null, [AllowNull()]$Dc = $null)
    if ($null -ne $Ac) { & powercfg.exe /setacvalueindex $Scheme $Sub $Setting ([int64]$Ac) | Out-Null }
    if ($null -ne $Dc) { & powercfg.exe /setdcvalueindex $Scheme $Sub $Setting ([int64]$Dc) | Out-Null }
    & powercfg.exe /setactive $Scheme | Out-Null
}

# ---------- Event log ----------

function Get-WdWlanEvents {
    # WLAN-AutoConfig events 8001 (connected) and 8003 (disconnected), oldest first.
    param([int]$Days = 7)
    $filter = @{ LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; Id = 8001, 8003; StartTime = (Get-Date).AddDays(-$Days) }
    $out = @()
    foreach ($e in @(Get-WinEvent -FilterHashtable $filter -ErrorAction SilentlyContinue)) {
        $ssid = ''
        try {
            $x = [xml]$e.ToXml()
            foreach ($d in $x.Event.EventData.Data) { if ($d.Name -eq 'SSID') { $ssid = [string]$d.'#text' } }
        } catch { }
        $out += [pscustomobject]@{ Time = $e.TimeCreated; Id = [int]$e.Id; Ssid = $ssid }
    }
    return @($out | Sort-Object Time)
}

function Test-WdOnBattery {
    $b = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
    return [pscustomobject]@{ HasBattery = ($b.Count -gt 0) }
}

# ---------- Network measurements ----------

function Get-WdGateway {
    $r = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric)
    if ($r.Count -eq 0) { return $null }
    return [string]$r[0].NextHop
}

function Invoke-WdPing {
    # Sends $Count pings; returns the replies' times (ms) and how many were lost.
    param([Parameter(Mandatory)][string]$Target, [int]$Count = 20, [int]$TimeoutMs = 1000)
    $p = New-Object System.Net.NetworkInformation.Ping
    $times = @()
    $lost = 0
    for ($i = 0; $i -lt $Count; $i++) {
        try {
            $r = $p.Send($Target, $TimeoutMs)
            if ($r.Status -eq 'Success') { $times += [int]$r.RoundtripTime } else { $lost++ }
        } catch { $lost++ }
        Start-Sleep -Milliseconds 100
    }
    return [pscustomobject]@{ Target = $Target; Times = $times; Lost = $lost; Sent = $Count }
}

function Invoke-WdDownloadTest {
    # Downloads a test file from Cloudflare's public speed test and returns Mbit/s.
    param([int64]$Bytes = 25000000, [int]$TimeoutSeconds = 30)
    $url = 'https://speed.cloudflare.com/__down?bytes={0}' -f $Bytes
    Add-Type -AssemblyName System.Net.Http
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $stream = $client.GetStreamAsync($url).GetAwaiter().GetResult()
        $buf = New-Object byte[] 65536
        $total = [int64]0
        while (($n = $stream.Read($buf, 0, $buf.Length)) -gt 0) { $total += $n }
        $stream.Dispose()
    } finally { $client.Dispose() }
    $watch.Stop()
    if ($watch.Elapsed.TotalSeconds -le 0) { return $null }
    return [math]::Round(($total * 8 / 1000000) / $watch.Elapsed.TotalSeconds, 1)
}
