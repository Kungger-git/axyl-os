#!/usr/bin/env bash
# Build the Axyl Linux Raspberry Pi image (Arch Linux ARM, aarch64).
#
#   ./build.sh                 # build axyl-out/pi/axyl-pi-<date>-aarch64.img.xz
#   AXYL_VERSION=1.2.3 ./build.sh
#   AXYL_NO_CACHE=1 ./build.sh # re-download the ALARM rootfs
#
# Requires an aarch64 host with Docker: the image is assembled natively.
# CI uses GitHub's ubuntu-24.04-arm runners.
set -euo pipefail

VERSION="${AXYL_VERSION:-$(date +%Y.%m.%d)}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="$SCRIPT_DIR/axyl-out/pi"
BUILDER_IMAGE="axyl-pi-builder:latest"

ACCENT='\e[38;2;217;119;87m'
GREEN='\e[38;2;80;250;123m'
RED='\e[38;2;255;85;85m'
MUTED='\e[38;2;110;114;144m'
RESET='\e[0m'

info() { echo -e "${ACCENT}==> ${RESET}$*"; }
ok()   { echo -e "${GREEN} ok ${RESET}$*"; }
err()  { echo -e "${RED}ERR ${RESET}$*" >&2; exit 1; }
note() { echo -e "${MUTED}    $*${RESET}"; }

if [[ ${1:-} == -h || ${1:-} == --help ]]; then
    cat <<'EOF'
Usage: ./build.sh

Build the Axyl Raspberry Pi image inside Docker.

Output: axyl-out/pi/axyl-pi-<version>-aarch64.img.xz
        plus a .sha256 and a manifest file.

Requirements: an aarch64 host and Docker (and network access on first build).
Test the result with: ./test.sh --graphical
EOF
    exit 0
fi

[[ "$VERSION" =~ ^[0-9A-Za-z._+-]+$ ]] \
    || err "Invalid version '$VERSION' (allowed: letters, digits, . _ + -)"

[[ "$(uname -m)" == "aarch64" ]] \
    || err "The Pi image must be built on an aarch64 host (CI uses ubuntu-24.04-arm)"
command -v docker &>/dev/null || err "'docker' not found -- install Docker first"
docker info &>/dev/null || err "Docker daemon not running -- start it first"

info "Axyl Linux -- Raspberry Pi image (version: $VERSION)"
echo ""

if [[ "${AXYL_NO_CACHE:-0}" == "1" ]]; then
    info "Rebuilding the builder image from scratch..."
    docker rmi "$BUILDER_IMAGE" &>/dev/null || true
    docker build --pull --no-cache -t "$BUILDER_IMAGE" - < "$SCRIPT_DIR/docker/Dockerfile.pi"
else
    docker build --pull -t "$BUILDER_IMAGE" - < "$SCRIPT_DIR/docker/Dockerfile.pi"
fi
ok "Builder image ready ($BUILDER_IMAGE)"
echo ""

mkdir -p "$OUT_DIR"
docker run --rm -v "$OUT_DIR:/out" "$BUILDER_IMAGE" \
    sh -c 'rm -f /out/*.img.xz /out/*.sha256 /out/*manifest*'

info "Building the image (pacstrap + mkinitcpio inside the container)"
echo ""
docker run --rm --privileged \
    -v "$SCRIPT_DIR:/src:ro" \
    -v "$OUT_DIR:/out" \
    -e AXYL_VERSION="$VERSION" \
    -e AXYL_SRC=/src \
    -e AXYL_OUT=/out \
    "$BUILDER_IMAGE" /src/tools/build-pi-image.sh

# The container runs as root; hand the artifacts back to the host user.
docker run --rm -v "$OUT_DIR:/out" "$BUILDER_IMAGE" \
    sh -c "chown -R $(id -u):$(id -g) /out"

echo ""
ok "Build complete!"
echo ""
info "Image location:"
ls -lh "$OUT_DIR"/*.img.xz "$OUT_DIR"/*.sha256 "$OUT_DIR"/*manifest* 2>/dev/null || true
echo ""
info "Flash to an SD card:"
note "  sudo ./flash.sh $OUT_DIR/axyl-pi-$VERSION-aarch64.img.xz"
