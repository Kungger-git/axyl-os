#!/usr/bin/env bash
# Usage: sudo ./setup.sh
# Prepares an aarch64 build host for the Axyl Raspberry Pi image.
# Supports Arch Linux ARM (pacman) and Debian/Ubuntu (apt).
set -euo pipefail

ACCENT='\e[38;2;217;119;87m'
GREEN='\e[38;2;80;250;123m'
RED='\e[38;2;255;85;85m'
MUTED='\e[38;2;110;114;144m'
RESET='\e[0m'

info() { echo -e "${ACCENT}==> ${RESET}$*"; }
ok()   { echo -e "${GREEN} ok ${RESET}$*"; }
err()  { echo -e "${RED}ERR ${RESET}$*" >&2; exit 1; }
note() { echo -e "${MUTED}    $*${RESET}"; }

[[ $EUID -eq 0 ]] || err "Run as root: sudo ./setup.sh"
[[ "$(uname -m)" == "aarch64" ]] \
    || err "The Pi image is built natively: this must run on an aarch64 host"

if command -v pacman >/dev/null 2>&1; then
    PM=pacman
elif command -v apt-get >/dev/null 2>&1; then
    PM=apt
else
    err "Unsupported distribution (need pacman or apt-get)"
fi

install_pkgs() {
    if [[ $PM == pacman ]]; then
        pacman -S --noconfirm --needed "$@"
    else
        apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@"
    fi
}

have() { command -v "$1" >/dev/null 2>&1; }

info "Axyl Linux -- Raspberry Pi build dependencies"
echo ""

# Docker -- builds the aarch64 root filesystem and assembles the image.
info "Installing Docker..."
if have docker; then
    ok "docker already installed"
elif [[ $PM == pacman ]]; then
    install_pkgs docker docker-buildx
    ok "docker installed"
else
    install_pkgs docker.io docker-buildx
    ok "docker installed"
fi

if [[ -d /run/systemd/system ]]; then
    systemctl enable --now docker.service
    ok "docker service enabled and started"
else
    note "Start the Docker daemon before building (no systemd detected)"
fi
note "To run Docker without sudo:"
note "  sudo usermod -aG docker \$USER  (then log out and back in)"
echo ""

# QEMU -- userspace smoke test of the built image (no VideoCore firmware).
info "QEMU testing dependencies (optional)..."
echo -ne "${ACCENT}    Install QEMU + mtools + xz for image testing? [y/N]: ${RESET}"
read -r -t 15 QEMU_CHOICE || QEMU_CHOICE="n"

if [[ "${QEMU_CHOICE,,}" == "y" ]]; then
    if [[ $PM == pacman ]]; then
        install_pkgs qemu-system-aarch64 mtools xz
    else
        install_pkgs qemu-system-arm mtools xz-utils
    fi
    ok "Test dependencies installed"
    note "Smoke test:  ./test.sh --graphical"
    note "The test boots -M virt with the image as a virtio disk; it does not"
    note "exercise the Pi firmware, so real hardware testing is still required."
else
    note "Skipping QEMU"
fi
echo ""

ok "Setup complete. Build with: ./build.sh"
