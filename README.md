# Windows Server Desktop image

This repo contains source files for building Windows images that can be used with Instruqt.

## GCE image (`windows-server.pkr.hcl`)

* Based on GCE windows-2022
* Enables OpenSSH

```bash
make build
```

## QEMU lab VM images (`windows-qemu.pkr.hcl`) — tech preview

qcow2 images for the lab-sdk QEMU VM provider, published to
`europe-west1-docker.pkg.dev/instruqt/instruqt-sandbox`:

| `IMAGE`       | Published as          | Source media                              |
|---------------|-----------------------|-------------------------------------------|
| `server-2025` | `windows-server:2025` | Windows Server 2025 evaluation (Datacenter, Desktop Experience) |
| `windows-11`  | `windows:11`          | Windows 11 Enterprise evaluation          |

**Built from evaluation media: internal and demo use only, not customer labs.**
Evaluation media expires (Server 180 days, Windows 11 90 days) and its terms
forbid commercial use. Rebuild at least every 60 days.

### What's in the image

* virtio-win drivers (disk, network, RNG, and `viogpudo` for the `virtio-vga`
  display), installed by Setup from the build CD. The build runs on
  `virtio-vga` like lab VMs, so the display driver is already bound when the
  image ships. Without it Windows uses the Basic Display Adapter, stuck at
  1024x768. The driver's resolution service (`vgpusrv`), which its INF
  doesn't install, follows the desktop panel's size.
* The Instruqt agent (lab-sdk `cmd/agent`, built for Windows) at
  `C:\Program Files\Instruqt\agent.exe`, run as the `InstruqtAgent` service
  (SYSTEM) and restarted whenever it exits. It logs to
  `C:\ProgramData\Instruqt\agent.log`. Inbound TCP 15780 is open for it.
  **Baked in for the tech preview.** Linux VMs get the agent from a disk the
  provider attaches at VM start. There is no Windows version of that disk yet,
  so every agent release needs both images rebuilt and republished.
* cloudbase-init, network plugin only: it gives each clone the static address
  the provider writes into its NoCloud ISO. The provider has no DHCP.
* Lab defaults: no sleep or screen blanking, no Windows Update or Store
  downloads, RDP enabled. The console logs in automatically as the built-in
  Administrator, which gets a random password at build time. Nobody knows that
  password, so RDP only works once a lab sets its own (see lab-sdk
  `build/images/README.md`).
* Tuned for a remote screen and short-lived VMs:
  * Visual effects set to "best performance", no transparency, and a solid
    background instead of a photo or Spotlight. Every redraw goes through the
    desktop relay.
  * No automatic maintenance while the VM is idle.
  * Administrator logs in once during the build, so lab VMs don't create the
    profile at first logon.
  * Server 2025: Microsoft Defender is removed. Its first scan cost every lab
    VM a quarter of a core for minutes after boot. Windows 11 keeps it, because
    Tamper Protection blocks turning it off from a script, but the build updates
    its signatures.
* Legacy BIOS boot on an MBR disk, which the provider boots as BIOS.
* Not sysprepped: every clone keeps the computer name `WIN-LAB` and shares a
  machine SID, and boots in well under the provider's 120s agent timeout.

### Building

Needs Linux with KVM, `packer`, `qemu-system-x86`, `qemu-utils`, `xorriso`
and `oras`, logged in to the registry.

1. Microsoft publishes no checksums for evaluation media. The first time, or
   when Microsoft refreshes the ISO, download it and record its SHA-256:

   ```bash
   # URL: the iso_url_server_2025 / iso_url_windows_11 default in windows-qemu.pkr.hcl
   curl -fSL -o server-2025.iso 'https://go.microsoft.com/fwlink/?linkid=2345730&clcid=0x409&culture=en-us&country=us'
   shasum -a 256 server-2025.iso
   ```

   Put the value in `windows-qemu.auto.pkrvars.hcl` (git-ignored) or the
   `ISO_CHECKSUM_SERVER_2025` / `ISO_CHECKSUM_WINDOWS_11` GitHub variables:

   ```hcl
   iso_checksum_server_2025 = "sha256:..."
   iso_checksum_windows_11  = "sha256:..."
   ```

2. Build and publish:

   ```bash
   make build-qemu IMAGE=server-2025    # 20–40 min under KVM
   make publish-qemu IMAGE=server-2025
   ```

   `build-qemu` fetches its inputs first: the virtio-win ISO and cloudbase-init
   MSI (pinned and checksummed in the `Makefile`) and the latest Windows agent
   (`agent-windows-x64:latest`, published by lab-sdk's `make push-agent-windows`).

   Or run the **Build and Push QEMU Windows Image** workflow.

`publish-qemu.sh` also attaches an empty bootstrap overlay to the image: the
provider refuses images without one, and these images don't need anything in it.

### Using it in a lab

```hcl
resource "vm" "windows" {
  image {
    name = "windows-server:2025"
  }
  resources {
    cpu    = 2
    memory = 4096
  }
}
```

* Give it at least 2 vCPUs and 4096 MB.
* Scripts (`startup_script`, setup, check, cleanup) run as **PowerShell** under
  SYSTEM. End a script with `exit <code>` to set its result.
* To log in over RDP or at the console, enable an account in a setup script:
  `net user Administrator <password> /active:yes`.
* Not supported yet: the terminal tab, running as a user, `disk`, `volume` and
  `environment` blocks, per-VM hostnames.

### Updating pinned inputs

* **virtio-win**: set `VIRTIO_VERSION` and `VIRTIO_SHA256` in the `Makefile`
  (versions at <https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/>;
  there is no published checksum, so hash the ISO yourself).
* **cloudbase-init**: set `CLOUDBASE_INIT_URL` and `CLOUDBASE_INIT_SHA256`
  (<https://github.com/cloudbase/cloudbase-init/releases>).
* **Windows ISOs**: the evaluation download links change with each release.
  Update the `iso_url_*` defaults in `windows-qemu.pkr.hcl` and the checksums.
