# Install cloudbase-init so each clone takes the static address the VM provider
# assigns. The provider has no DHCP: it writes the address into a NoCloud ISO
# (label CIDATA, cloud-init network-config v1, matched by MAC) attached as a
# virtio disk, and cloudbase-init reads that like cloud-init does on Linux.
#
# Network only: the hostname and user plugins would reboot the VM or touch
# accounts, and the agent's 120s heartbeat doesn't leave room for a reboot.
$ErrorActionPreference = 'Stop'

Write-Output "+++ Installing cloudbase-init +++"

# The MSI is on the PROVISION CD (windows-qemu.pkr.hcl cd_files).
$cd = (Get-Volume -FileSystemLabel PROVISION).DriveLetter
$msi = "${cd}:\cloudbase-init.msi"
$p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList @(
    '/i', $msi, '/qn', '/l*v', 'C:\Windows\Temp\cloudbase-init-install.log',
    'RUN_SERVICE_AS_LOCAL_SYSTEM=1'
)
if ($p.ExitCode -ne 0) { throw "cloudbase-init install failed ($($p.ExitCode)), see C:\Windows\Temp\cloudbase-init-install.log" }

$conf = 'C:\Program Files\Cloudbase Solutions\Cloudbase-Init\conf'
$settings = @'
[DEFAULT]
metadata_services=cloudbaseinit.metadata.services.nocloudservice.NoCloudConfigDriveService
plugins=cloudbaseinit.plugins.common.networkconfig.NetworkConfigPlugin
allow_reboot=false
stop_service_on_exit=false
check_latest_version=false
logdir=C:\Program Files\Cloudbase Solutions\Cloudbase-Init\log\
logfile=cloudbase-init.log
default_log_levels=comtypes=INFO,suds=INFO,iso8601=WARN,requests=WARN
local_scripts_path=
bsdtar_path=C:\Program Files\Cloudbase Solutions\Cloudbase-Init\bin\bsdtar.exe
mtools_path=C:\Program Files\Cloudbase Solutions\Cloudbase-Init\bin\

[config_drive]
# The provider attaches the NoCloud ISO as a raw virtio disk, not a CD drive,
# so cloudbase-init has to find it on a hard disk and unpack it with bsdtar.
types=iso
locations=hdd,cdrom
'@
# The service reads cloudbase-init.conf on every boot. The unattend file is only
# used during sysprep, which these images skip; keep them identical anyway.
Set-Content -Path "$conf\cloudbase-init.conf" -Value $settings -Encoding ASCII
Set-Content -Path "$conf\cloudbase-init-unattend.conf" -Value $settings -Encoding ASCII

Set-Service -Name cloudbase-init -StartupType Automatic

Write-Output "cloudbase-init installed."
