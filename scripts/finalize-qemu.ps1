# Last step of the QEMU builds, run as SYSTEM by shutdown-qemu.ps1: remove
# everything the build left behind, log Administrator in once, then power off
# so Packer can collect the disk.
Start-Transcript -Path 'C:\Windows\Temp\finalize-qemu.log' -Force | Out-Null

# Build account, WinRM listener, certificate and firewall rule.
& C:\cleanup-packer.ps1

# Setup keeps copies of the answer file, which held the build password.
Remove-Item -Path 'C:\Windows\Panther\unattend*.xml', 'C:\Windows\Panther\Unattend\*' -Force -ErrorAction SilentlyContinue
Remove-Item -Path 'C:\packer.done' -Force -ErrorAction SilentlyContinue
Remove-Item -Path 'C:\Users\packer_user' -Recurse -Force -ErrorAction SilentlyContinue

# The build's autologon left packer_user as the login screen's only tile, with
# no way to switch user. Point it at the preview Administrator login instead.
$sid = (Get-LocalUser -Name Administrator).SID.Value
$ui = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI'
Set-ItemProperty -Path $ui -Name LastLoggedOnSAMUser -Value '.\Administrator'
Set-ItemProperty -Path $ui -Name LastLoggedOnUser -Value '.\Administrator'
Set-ItemProperty -Path $ui -Name LastLoggedOnUserSID -Value $sid
Set-ItemProperty -Path $ui -Name SelectedUserSID -Value $sid
Remove-ItemProperty -Path $ui -Name LastLoggedOnDisplayName -ErrorAction SilentlyContinue
$wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
Set-ItemProperty -Path $wl -Name DefaultUserName -Value 'Administrator'
Remove-ItemProperty -Path $wl -Name AutoLogonSID -ErrorAction SilentlyContinue

# Console autologon as Administrator, so the lab's display opens on a desktop.
# Autologon needs the password, so it gets a random one, kept only in the
# registry below and known to nobody: RDP is closed until a lab sets its own.
# The prefix meets the complexity policy whatever the random part holds.
#
# ponytail: one random password per image build, in plain text where any admin
# in the VM can read it. GA generates one per VM and keeps it in an LSA secret.
$bytes = New-Object byte[] 24
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$password = 'Aa1!' + [Convert]::ToBase64String($bytes)
Set-LocalUser -Name Administrator -Password (ConvertTo-SecureString $password -AsPlainText -Force) -PasswordNeverExpires $true
Set-ItemProperty -Path $wl -Name DefaultDomainName -Value '.'
Set-ItemProperty -Path $wl -Name DefaultPassword -Value $password
Set-ItemProperty -Path $wl -Name AutoAdminLogon -Value '1'
Remove-ItemProperty -Path $wl -Name AutoLogonCount -ErrorAction SilentlyContinue

# Log Administrator in once before the image is sealed. Otherwise every lab
# VM creates the profile at its first logon, which on Windows 11 means a minute
# or more of app setup before the desktop appears. So restart instead of
# powering off: autologon creates the profile, and a one-time logon task powers
# the VM off once the desktop has settled.
#
# The task also turns visual effects off and sets a plain background in that
# profile. Every frame of a lab VM's screen goes through the desktop relay, so
# animations, transparency and photo wallpapers cost CPU and bandwidth on every
# redraw. It sets them only now because Windows applies its default theme at
# first logon, which overwrote them in the Default profile. They show from the
# next logon, which is the lab VM's.
@'
for ($i = 0; $i -lt 120 -and -not (Get-Process explorer -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 5 }
Start-Sleep -Seconds 120
$hive = 'HKU\' + (Get-LocalUser -Name Administrator).SID.Value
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
    @('Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers', 'BackgroundType', 'REG_DWORD', '1'),
    @('Software\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsSpotlightFeatures', 'REG_DWORD', '1')
)
foreach ($v in $values) {
    # PowerShell 5.1 drops an empty argument, and reg add without /d sets an
    # empty value.
    $data = if ($v[3] -ne '') { '/d', $v[3] } else { @() }
    & reg.exe add "$hive\$($v[0])" /v $v[1] /t $v[2] @data /f | Out-Null
}
Unregister-ScheduledTask -TaskName 'Packer Seal' -Confirm:$false
Remove-Item -Path $MyInvocation.MyCommand.Source -Force
Stop-Computer -Force
'@ | Set-Content -Path 'C:\seal-qemu.ps1' -Encoding UTF8
$action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -ExecutionPolicy Bypass -File C:\seal-qemu.ps1'
$trigger   = New-ScheduledTaskTrigger -AtLogOn -User 'Administrator'
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName 'Packer Seal' -Action $action -Trigger $trigger -Principal $principal -Force | Out-Null

Unregister-ScheduledTask -TaskName 'Packer Finalize' -Confirm:$false
Remove-Item -Path 'C:\shutdown-qemu.ps1' -Force -ErrorAction SilentlyContinue

Stop-Transcript | Out-Null
Remove-Item -Path $MyInvocation.MyCommand.Source -Force
Restart-Computer -Force
