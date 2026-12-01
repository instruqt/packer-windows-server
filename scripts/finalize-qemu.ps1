# Last step of the QEMU builds, run as SYSTEM by shutdown-qemu.ps1: remove
# everything the build left behind, then power off so Packer can collect the
# disk.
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

Unregister-ScheduledTask -TaskName 'Packer Finalize' -Confirm:$false
Remove-Item -Path 'C:\shutdown-qemu.ps1' -Force -ErrorAction SilentlyContinue

Stop-Transcript | Out-Null
Remove-Item -Path $MyInvocation.MyCommand.Source -Force
Stop-Computer -Force
