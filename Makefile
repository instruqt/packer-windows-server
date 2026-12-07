build:
	packer build windows-server.pkr.hcl

# ---- QEMU images for the lab-sdk VM provider (tech preview) ----

IMAGE    ?= server-2025
REGISTRY ?= europe-west1-docker.pkg.dev/instruqt/instruqt-sandbox

VIRTIO_VERSION := 0.1.302
VIRTIO_URL     := https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-$(VIRTIO_VERSION)-1/virtio-win-$(VIRTIO_VERSION).iso
VIRTIO_SHA256  := 303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d

CLOUDBASE_INIT_URL    := https://github.com/cloudbase/cloudbase-init/releases/download/1.1.9/CloudbaseInitSetup_1_1_9_x64.msi
CLOUDBASE_INIT_SHA256 := ffbf80515a7311ed00800276a6af7aab23b41d7acf13e79ce3d2d56844f638f7

# Only the drivers the provider's virtual hardware needs: virtio-blk disks,
# virtio-net NICs, virtio-rng and the virtio-vga display (viogpudo). Without
# viogpudo Windows falls back to the Basic Display Adapter.
VIRTIO_DRIVERS := viostor NetKVM viorng viogpudo

.PHONY: build build-qemu publish-qemu qemu-inputs

qemu-inputs: virtio/2k25 virtio/w11 build/cloudbase-init.msi build/agent.exe

build/virtio-win.iso:
	@mkdir -p build
	curl -fSL -o $@.tmp $(VIRTIO_URL)
	echo "$(VIRTIO_SHA256)  $@.tmp" | shasum -a 256 -c -
	mv $@.tmp $@

# xorriso, not bsdtar: the ISO stores each OS's driver files as hard links to
# another OS's copy, so extracting one OS's folder with bsdtar fails.
virtio/%: build/virtio-win.iso
	@chmod -R u+w $@ 2>/dev/null; rm -rf $@ && mkdir -p $@
	for d in $(VIRTIO_DRIVERS); do \
	  xorriso -osirrox on -indev $< -extract "/$$d/$*/amd64" "$@/$$d" 2>/dev/null || exit 1; \
	done
	chmod -R u+w $@

build/cloudbase-init.msi:
	@mkdir -p build
	curl -fSL -o $@.tmp $(CLOUDBASE_INIT_URL)
	echo "$(CLOUDBASE_INIT_SHA256)  $@.tmp" | shasum -a 256 -c -
	mv $@.tmp $@

# The Windows agent, published by lab-sdk (make push-agent-windows). Always
# pulled fresh: it is the only input that changes between builds.
.PHONY: build/agent.exe
build/agent.exe:
	@mkdir -p build
	oras pull -o build $(REGISTRY)/agent-windows-x64:latest

# Needs KVM. Set the ISO checksums in windows-qemu.auto.pkrvars.hcl or pass
# them with PKR_VAR_iso_checksum_server_2025 / PKR_VAR_iso_checksum_windows_11.
build-qemu: qemu-inputs
	packer init windows-qemu.pkr.hcl
	PKR_VAR_build_password="A!$$(openssl rand -hex 16)" \
	  packer build -only='qemu.$(IMAGE)' windows-qemu.pkr.hcl

publish-qemu:
	./publish-qemu.sh --image $(IMAGE) --registry $(REGISTRY)
