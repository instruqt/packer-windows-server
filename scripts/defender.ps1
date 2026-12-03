# Defender's first scan of a never-scanned image costs a lab VM a quarter of a
# core and several MB/s of disk for the first minutes of every boot.
#
# Server: remove Defender. Lab VMs are short-lived and rebuilt from this image.
# Takes effect after the restart that follows.
#
# Windows 11: Defender can't be removed, and Tamper Protection blocks turning
# it off from a script. Update its signatures and run a quick scan instead, so
# lab VMs don't start from a never-scanned state.
$ErrorActionPreference = 'Stop'

if ((Get-CimInstance Win32_OperatingSystem).ProductType -eq 1) {
    Update-MpSignature
    Start-MpScan -ScanType QuickScan
    Write-Output "Defender signatures updated and quick scan done."
    exit 0
}

Uninstall-WindowsFeature -Name Windows-Defender | Out-Null
Write-Output "Defender removed; restart pending."
