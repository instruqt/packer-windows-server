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

# Visual effects and the plain background are per-user settings, applied by
# finalize-qemu.ps1 once the build's Administrator logon has created the
# profile: Windows applies its default theme at first logon, which overwrote
# them when they were set in the Default profile.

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
