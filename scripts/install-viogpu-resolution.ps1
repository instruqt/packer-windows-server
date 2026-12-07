# Install the VioGpu resolution service, which ships with the viogpudo driver
# but isn't installed by its INF. When the desktop panel resizes, the relay
# asks QEMU for the new size and the virtio GPU tells the guest. This service
# picks that up and has viogpuap.exe (which it starts in the logged-on session)
# switch the desktop to it. Without it Windows keeps its boot resolution.
$ErrorActionPreference = 'Stop'

Write-Output "+++ Installing VioGpu resolution service +++"

# The virtio drivers are on the PROVISION CD (windows-qemu.pkr.hcl cd_files).
$cd = (Get-Volume -FileSystemLabel PROVISION).DriveLetter
$src = Get-ChildItem -Path "${cd}:\" -Recurse -Filter vgpusrv.exe | Select-Object -First 1
if (-not $src) { throw 'vgpusrv.exe not found on the PROVISION CD' }

$dir = 'C:\Program Files\VioGpu'
New-Item -Path $dir -ItemType Directory -Force | Out-Null
Copy-Item -Path $src.FullName, (Join-Path $src.DirectoryName 'viogpuap.exe') -Destination $dir -Force

& "$dir\vgpusrv.exe" -i
if ((Get-Service vgpusrv).StartType -ne 'Automatic') { throw 'vgpusrv is not installed as an automatic service' }

Write-Output "VioGpu resolution service installed."
