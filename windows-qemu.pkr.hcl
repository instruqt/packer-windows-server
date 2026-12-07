# Windows lab VM images for the Instruqt QEMU VM provider (lab-sdk), as qcow2.
#
# Tech preview: built from Microsoft evaluation media, for internal and demo use
# only. The Instruqt agent is baked in and started by a scheduled task, the
# guest network comes from cloudbase-init reading the provider's NoCloud ISO,
# and the image is not sysprepped. See README.md.
#
# Usage: make build-qemu IMAGE=server-2025|windows-11

packer {
  required_plugins {
    qemu = {
      source  = "github.com/hashicorp/qemu"
      version = "~> 1.1"
    }
  }
}

variable "iso_url_server_2025" {
  type    = string
  default = "https://go.microsoft.com/fwlink/?linkid=2345730&clcid=0x409&culture=en-us&country=us"
}

# Microsoft publishes no checksums for evaluation media. Download the ISO once,
# run `shasum -a 256` on it, and set the value here (or pass it with -var).
variable "iso_checksum_server_2025" {
  type = string
}

variable "iso_url_windows_11" {
  type    = string
  default = "https://go.microsoft.com/fwlink/?LinkId=2382600&clcid=0x409&culture=en-us&country=us"
}

variable "iso_checksum_windows_11" {
  type = string
}

# Password of the temporary build account, removed again before shutdown. The
# Makefile generates a random one per build.
variable "build_password" {
  type      = string
  sensitive = true
}

locals {
  build_user = "packer_user"

  # Shared by both sources: BIOS boot (SeaBIOS) on an MBR disk, which the
  # provider's firmware auto-detection boots as BIOS. virtio disk and NIC match
  # the provider's `if=virtio` drives and virtio-net-pci NICs.
  qemu = {
    accelerator = "kvm" # fail fast without /dev/kvm; a TCG install takes hours
    # Packer's default qemu64 model lacks POPCNT and SSE4.2, which Server 2025
    # and Windows 11 24H2+ need: without them Setup crashes at boot and
    # reboots in a loop. The provider runs guests with -cpu host too.
    cpu_model        = "host"
    machine_type     = "q35"
    cpus             = 4
    memory           = 8192
    disk_size        = "40G"
    disk_interface   = "virtio"
    net_device       = "virtio-net"
    format           = "qcow2"
    disk_compression = false # compression saved ~5% but every boot read had to decompress
    headless         = true
    # The display device the provider gives VMs, so Windows binds viogpudo
    # during the build instead of in every lab VM.
    vga = "virtio"
  }
}

source "qemu" "server-2025" {
  iso_url      = var.iso_url_server_2025
  iso_checksum = var.iso_checksum_server_2025

  accelerator      = local.qemu.accelerator
  cpu_model        = local.qemu.cpu_model
  machine_type     = local.qemu.machine_type
  cpus             = local.qemu.cpus
  memory           = local.qemu.memory
  disk_size        = local.qemu.disk_size
  disk_interface   = local.qemu.disk_interface
  net_device       = local.qemu.net_device
  format           = local.qemu.format
  disk_compression = local.qemu.disk_compression
  headless         = local.qemu.headless
  vga              = local.qemu.vga

  cd_label = "PROVISION"
  cd_files = ["./virtio/2k25", "./scripts/bootstrap-packer.ps1", "./build/agent.exe", "./build/cloudbase-init.msi"]
  cd_content = {
    "autounattend.xml" = templatefile("./answer_files/autounattend.xml.pkrtpl", {
      image_index    = 4 # Datacenter (Desktop Experience) on the evaluation ISO
      lab_config     = false
      build_user     = local.build_user
      build_password = var.build_password
    })
  }

  communicator   = "winrm"
  winrm_username = local.build_user
  winrm_password = var.build_password
  winrm_use_ssl  = true
  winrm_insecure = true
  winrm_timeout  = "2h"

  # finalize-qemu.ps1 removes the build account and WinRM, then powers off.
  shutdown_command = "powershell -NoProfile -ExecutionPolicy Bypass -File C:\\shutdown-qemu.ps1"
  shutdown_timeout = "30m"

  output_directory = "output-server-2025"
  vm_name          = "windows-server-2025.qcow2"
}

source "qemu" "windows-11" {
  iso_url      = var.iso_url_windows_11
  iso_checksum = var.iso_checksum_windows_11

  accelerator      = local.qemu.accelerator
  cpu_model        = local.qemu.cpu_model
  machine_type     = local.qemu.machine_type
  cpus             = local.qemu.cpus
  memory           = local.qemu.memory
  disk_size        = local.qemu.disk_size
  disk_interface   = local.qemu.disk_interface
  net_device       = local.qemu.net_device
  format           = local.qemu.format
  disk_compression = local.qemu.disk_compression
  headless         = local.qemu.headless
  vga              = local.qemu.vga

  cd_label = "PROVISION"
  cd_files = ["./virtio/w11", "./scripts/bootstrap-packer.ps1", "./build/agent.exe", "./build/cloudbase-init.msi"]
  cd_content = {
    "autounattend.xml" = templatefile("./answer_files/autounattend.xml.pkrtpl", {
      image_index    = 1    # the Enterprise evaluation ISO has a single edition
      lab_config     = true # no TPM or Secure Boot on the hosts
      build_user     = local.build_user
      build_password = var.build_password
    })
  }

  communicator   = "winrm"
  winrm_username = local.build_user
  winrm_password = var.build_password
  winrm_use_ssl  = true
  winrm_insecure = true
  winrm_timeout  = "2h"

  shutdown_command = "powershell -NoProfile -ExecutionPolicy Bypass -File C:\\shutdown-qemu.ps1"
  shutdown_timeout = "30m"

  output_directory = "output-windows-11"
  vm_name          = "windows-11.qcow2"
}

build {
  sources = ["source.qemu.server-2025", "source.qemu.windows-11"]

  provisioner "file" {
    source      = "./scripts/cleanup-packer.ps1"
    destination = "C:/cleanup-packer.ps1"
  }
  provisioner "file" {
    source      = "./scripts/finalize-qemu.ps1"
    destination = "C:/finalize-qemu.ps1"
  }
  provisioner "file" {
    source      = "./scripts/shutdown-qemu.ps1"
    destination = "C:/shutdown-qemu.ps1"
  }
  # agent.exe and cloudbase-init.msi come from the PROVISION CD (cd_files):
  # uploading tens of MB over WinRM takes many minutes.

  provisioner "powershell" {
    elevated_user     = "SYSTEM"
    elevated_password = ""
    scripts = [
      "./scripts/disable-uac.ps1",
      "./scripts/miscellaneous.ps1",
      "./scripts/browser-settings.ps1",
      "./scripts/lab-defaults.ps1",
      "./scripts/defender.ps1",
      "./scripts/install-cloudbase-init.ps1",
      "./scripts/install-agent.ps1",
      "./scripts/install-viogpu-resolution.ps1",
    ]
    valid_exit_codes = [0, 3010]
  }

  provisioner "windows-restart" {
    restart_timeout = "60m"
  }

  # cleanup-packer.ps1 only runs when this flag exists. Fail first if
  # lab-defaults.ps1 never finished or Server still has Defender: Packer
  # carries on when antivirus blocks a script outright.
  provisioner "powershell" {
    inline = [
      "if (-not (Test-Path C:/ProgramData/Instruqt/lab-defaults.done)) { Write-Error 'lab-defaults.ps1 did not run'; exit 1 }",
      "if ((Get-CimInstance Win32_OperatingSystem).ProductType -ne 1 -and (Get-Service WinDefend -ErrorAction SilentlyContinue)) { Write-Error 'Defender is still installed'; exit 1 }",
      "New-Item -Path C:/packer.done -ItemType File -Force | Out-Null",
    ]
  }
}
