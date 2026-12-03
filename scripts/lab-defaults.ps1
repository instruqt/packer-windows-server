# Defaults for short-lived lab VMs (QEMU builds). Runs as SYSTEM at build time.
$ErrorActionPreference = 'Stop'

Write-Output "+++ Applying lab VM defaults +++"

# Create a registry key only when it's missing: New-Item -Force on an existing
# key deletes and recreates it, wiping its values, and fails outright on keys
# Windows protects (BitLocker on Windows 11).
function Ensure-Key($path) {
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
}

# Never sleep, hibernate or blank the screen: a sleeping VM stops answering the
# agent and the desktop tab.
powercfg /hibernate off
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change monitor-timeout-ac 0

# No Windows Update downloads or restarts in the middle of a lab.
$au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
Ensure-Key $au
New-ItemProperty -Path $au -Name NoAutoUpdate -Value 1 -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $au -Name NoAutoRebootWithLoggedOnUsers -Value 1 -PropertyType DWord -Force | Out-Null

# No automatic device encryption (it also blocks a future sysprep).
Ensure-Key 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker'
New-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker' -Name PreventDeviceEncryption -Value 1 -PropertyType DWord -Force | Out-Null

# Windows 11: no Store app updates (per-user Appx updates also break sysprep).
Ensure-Key 'HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore'
New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore' -Name AutoDownload -Value 2 -PropertyType DWord -Force | Out-Null

# No automatic maintenance (updates, defrag, .NET optimisation) starting when
# a lab VM sits idle.
New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' -Name MaintenanceDisabled -Value 1 -PropertyType DWord -Force | Out-Null

# Visual effects off and a plain background, in the Default profile so the
# Administrator profile inherits them. Every frame of a lab VM's screen goes
# through the desktop relay, so animations, transparency and photo wallpapers
# cost CPU and bandwidth on every redraw. This replaces display-settings.ps1,
# which the GCE build uses to turn every effect on.
& reg.exe load HKU\LabDefault C:\Users\Default\NTUSER.DAT | Out-Null
if ($LASTEXITCODE -ne 0) { throw "loading the Default profile's hive failed ($LASTEXITCODE)" }
# reg.exe, not the registry provider: the provider keeps handles open on the
# loaded hive, and then it won't unload.
try {
    $values = @(
        # Performance Options: 2 = "Adjust for best performance", plus its mask.
        @('Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects', 'VisualFXSetting', 'REG_DWORD', '2'),
        @('Control Panel\Desktop', 'UserPreferencesMask', 'REG_BINARY', '9012038010000000'),
        @('Control Panel\Desktop', 'DragFullWindows', 'REG_SZ', '0'),
        @('Control Panel\Desktop\WindowMetrics', 'MinAnimate', 'REG_SZ', '0'),
        @('Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'TaskbarAnimations', 'REG_DWORD', '0'),
        @('Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'ListviewAlphaSelect', 'REG_DWORD', '0'),
        @('Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'ListviewShadow', 'REG_DWORD', '0'),
        @('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize', 'EnableTransparency', 'REG_DWORD', '0'),
        @('Software\Microsoft\Windows\DWM', 'EnableAeroPeek', 'REG_DWORD', '0'),
        # A solid colour instead of a photo, and no Spotlight rotating it.
        @('Control Panel\Desktop', 'WallPaper', 'REG_SZ', ''),
        @('Control Panel\Colors', 'Background', 'REG_SZ', '0 78 152'),
        @('Software\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsSpotlightFeatures', 'REG_DWORD', '1')
    )
    foreach ($v in $values) {
        # PowerShell 5.1 drops an empty argument, and reg add without /d sets
        # an empty value.
        $data = if ($v[3] -ne '') { '/d', $v[3] } else { @() }
        & reg.exe add "HKU\LabDefault\$($v[0])" /v $v[1] /t $v[2] @data /f | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "setting $($v[0])\$($v[1]) failed ($LASTEXITCODE)" }
    }
}
finally {
    & reg.exe unload HKU\LabDefault | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "unloading the Default profile's hive failed ($LASTEXITCODE)" }
}

# Windows 11: no "Hi, we're getting things ready" screen at first logon, no
# suggested apps installed into the profile.
$sys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
New-ItemProperty -Path $sys -Name EnableFirstLogonAnimation -Value 0 -PropertyType DWord -Force | Out-Null
Ensure-Key 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'
New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name DisableWindowsConsumerFeatures -Value 1 -PropertyType DWord -Force | Out-Null

# RDP on, for labs that set an Administrator password in a setup script. Until
# one does, nobody knows the password finalize-qemu.ps1 generates.
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
Enable-NetFirewallRule -DisplayGroup 'Remote Desktop'

# The built-in Administrator is the preview's console login. finalize-qemu.ps1
# gives it a random password and logs it in automatically.
Enable-LocalUser -Name Administrator

# windows-qemu.pkr.hcl fails the build without this marker: Packer carries on
# when antivirus blocks a script outright.
New-Item -Path 'C:\ProgramData\Instruqt' -ItemType Directory -Force | Out-Null
New-Item -Path 'C:\ProgramData\Instruqt\lab-defaults.done' -ItemType File -Force | Out-Null

Write-Output "Lab VM defaults applied."
