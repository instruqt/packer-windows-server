# Defender's first scan of a never-scanned image costs a lab VM a quarter of a
# core and several MB/s of disk for the first minutes of every boot.
#
# Server: remove Defender. Lab VMs are short-lived and rebuilt from this image.
# Takes effect after the restart that follows.
#
# Windows 11: Defender can't be removed, and Tamper Protection blocks turning
# it off from a script. Update its signatures at least. (A quick scan at build
# time ran for over an hour without finishing.)
$ErrorActionPreference = 'Stop'

if ((Get-CimInstance Win32_OperatingSystem).ProductType -eq 1) {
    # Time-boxed: the build stalled on Defender once, and it's unclear whether
    # the scan or the update hung. Stale signatures beat a stuck build.
    $job = Start-Job { Update-MpSignature }
    if (Wait-Job $job -Timeout 900) { Receive-Job $job -ErrorAction Continue; Write-Output "Defender signatures updated." }
    else { Stop-Job $job; Write-Warning "Defender signature update took over 15 minutes; skipped." }
    exit 0
}

Uninstall-WindowsFeature -Name Windows-Defender | Out-Null
Write-Output "Defender removed; restart pending."
