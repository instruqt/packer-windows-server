# Bake in the Instruqt VM agent (lab-sdk cmd/agent, built for Windows) and run
# it as the InstruqtAgent service. The VM provider reaches it on TCP 15780.
#
# A service, not an at-startup scheduled task: services start early in boot,
# while the task started the agent about 100s after the kernel on a lab host,
# past the provider's 120s heartbeat timeout.
#
# ponytail: baked into the image. GA ships the agent on its own disk, so agent
# releases don't need image rebuilds.
$ErrorActionPreference = 'Stop'

Write-Output "+++ Installing Instruqt agent +++"

$dir = 'C:\Program Files\Instruqt'
New-Item -Path $dir -ItemType Directory -Force | Out-Null
# agent.exe is on the PROVISION CD (windows-qemu.pkr.hcl cd_files).
$cd = (Get-Volume -FileSystemLabel PROVISION).DriveLetter
Copy-Item -Path "${cd}:\agent.exe" -Destination "$dir\agent.exe" -Force

# The agent logs here when it runs as a service.
New-Item -Path 'C:\ProgramData\Instruqt' -ItemType Directory -Force | Out-Null

New-Service -Name 'InstruqtAgent' -DisplayName 'Instruqt Agent' `
    -Description 'Instruqt lab VM agent: runs commands and copies files for the lab host.' `
    -BinaryPathName "`"$dir\agent.exe`"" -StartupType Automatic | Out-Null
# Restart it whenever it exits, also after a clean exit (failureflag 1).
sc.exe failure InstruqtAgent reset= 86400 actions= restart/5000/restart/5000/restart/5000 | Out-Null
sc.exe failureflag InstruqtAgent 1 | Out-Null

New-NetFirewallRule -DisplayName 'Instruqt Agent' -Direction Inbound -Protocol TCP -LocalPort 15780 -Action Allow -Profile Any | Out-Null

# The host stages scripts at /tmp/instruqt-script-*.sh, which the agent resolves
# to C:\tmp, and PutFile doesn't create parent directories.
New-Item -Path 'C:\tmp' -ItemType Directory -Force | Out-Null

Write-Output "Instruqt agent installed."
