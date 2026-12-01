#!/usr/bin/env bash
# publish-qemu.sh — push a QEMU Windows image to GAR for the lab-sdk VM provider.
#
# Usage: publish-qemu.sh --image server-2025|windows-11 [--registry <registry>]
#
# Pushes the qcow2 as <name>:<tag> and <name>:latest, then attaches an empty
# bootstrap overlay as an OCI referrer of it.
set -euo pipefail

IMAGE=""
REGISTRY="europe-west1-docker.pkg.dev/instruqt/instruqt-sandbox"

while [[ $# -gt 0 ]]; do
  case $1 in
    --image)    IMAGE="$2";    shift 2 ;;
    --registry) REGISTRY="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

case "$IMAGE" in
  server-2025) NAME="windows-server"; TAG="2025"; DISK="output-server-2025/windows-server-2025.qcow2" ;;
  windows-11)  NAME="windows";        TAG="11";   DISK="output-windows-11/windows-11.qcow2" ;;
  *) echo "ERROR: --image must be server-2025 or windows-11" >&2; exit 1 ;;
esac

[[ -f "$DISK" ]] || { echo "ERROR: $DISK not found; run make build-qemu IMAGE=$IMAGE first" >&2; exit 1; }

DISK_TYPE="application/vnd.instruqt.vm.disk.v1"
BOOTSTRAP_TYPE="application/vnd.instruqt.vm.bootstrap.v1"
REF="$REGISTRY/$NAME:$TAG"

# Run oras from the disk's directory so the layer is titled by its file name.
DIR="$(cd "$(dirname "$DISK")" && pwd)"
FILE="$(basename "$DISK")"

echo "Pushing $REF..."
# vnd.instruqt.vm.os=windows has the lab-sdk VM provider start the VM with the
# Hyper-V enlightenments; without them Windows idles at several host cores.
(cd "$DIR" && oras push --artifact-type "$DISK_TYPE" \
  --annotation "vnd.instruqt.vm.os=windows" \
  "$REF" "$FILE:$DISK_TYPE")
# Tag, don't push again: a second push stamps its own creation time, so :latest
# would be a different manifest without the bootstrap referrer attached below,
# and the provider would refuse it.
echo "Tagging $REGISTRY/$NAME:latest..."
oras tag "$REF" latest

# The lab-sdk VM provider refuses images without a bootstrap referrer
# (pkg/hcl/resources/vm/provider.go, "has no bootstrap overlay"). On Linux it
# carries the agent's systemd unit; these images bake the agent in, so an empty
# overlay backed by the base is all it needs. The provider rebases it onto its
# local copy of the base, so the backing path here doesn't matter.
#
# ponytail: empty overlay only satisfies the provider's mandatory-referrer
# check. GA can let the provider skip it for images with the os annotation.
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
qemu-img create -q -f qcow2 -b "$DIR/$FILE" -F qcow2 "$WORKDIR/bootstrap.qcow2"

echo "Attaching bootstrap overlay to $REF..."
oras attach \
  --artifact-type "$BOOTSTRAP_TYPE" \
  --annotation "vnd.instruqt.vm.bootstrap.version=v1" \
  --annotation "org.opencontainers.image.title=instruqt-agent-bootstrap" \
  --annotation "org.opencontainers.image.description=Empty bootstrap overlay for ${REF}; the agent is baked into the image." \
  --disable-path-validation \
  "$REF" \
  "$WORKDIR/bootstrap.qcow2:$BOOTSTRAP_TYPE"

echo "Done."
