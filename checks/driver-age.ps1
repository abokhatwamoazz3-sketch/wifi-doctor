# An old Wi-Fi driver.
Register-WdCheck @{
    Id     = 'driver-age'
    Name   = 'Wi-Fi driver age'
    Impact = 'Medium'
    Kind   = 'Advice'
    Why    = 'Wi-Fi drivers get regular fixes for drops, sleep problems and speed with newer routers. Windows Update often keeps an old driver for years.'
    Test   = {
        param($Facts)
        $a = $Facts.Adapter
        if (-not $a -or -not $a.DriverDate) { return New-WdResult -Status NotApplicable -Summary 'The driver date could not be read.' }
        $days = [int]($Facts.Now - $a.DriverDate).TotalDays
        $when = $a.DriverDate.ToString('yyyy-MM-dd')
        if ($a.DriverDate.Year -le 2006 -and $a.DriverProvider -match 'Microsoft') {
            return New-WdResult -Status Advice -Summary ('This is a generic driver that came with Windows (version {0}), not the one from the adapter''s maker.' -f $a.DriverVersion) -Details @(
                ('To do: get the driver for "{0}" from the PC maker''s support page or the chip maker''s site. The maker''s driver is usually faster and more stable.' -f $a.Description))
        }
        if ($days -le 730) { return New-WdResult -Status Ok -Summary ('The driver is from {0} (version {1}).' -f $when, $a.DriverVersion) }
        return New-WdResult -Status Advice -Summary ('The Wi-Fi driver is {0} years old ({1}, version {2}).' -f [math]::Floor($days / 365), $when, $a.DriverVersion) -Details @(
            ('To do: look up "{0}" on the PC maker''s support page or the chip maker''s site (Intel, Realtek, MediaTek, Qualcomm) and install the newest driver.' -f $a.Description))
    }
}
