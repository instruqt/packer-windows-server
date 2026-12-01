# Packer's shutdown_command for the QEMU builds. Removing WinRM and the build
# account would cut Packer's own WinRM session, and WinRM kills processes it
# started when the session closes, so the cleanup runs from a SYSTEM scheduled
# task instead: finalize-qemu.ps1 cleans up and powers the VM off.
$ErrorActionPreference = 'Stop'

$action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -ExecutionPolicy Bypass -File C:\finalize-qemu.ps1'
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName 'Packer Finalize' -Action $action -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName 'Packer Finalize'
