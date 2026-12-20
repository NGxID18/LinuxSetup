#!/usr/bin/env bash
set -euo pipefail

RPMFUSION_FREE="${RPMFUSION_FREE:-no}"
RPMFUSION_NONFREE="${RPMFUSION_NONFREE:-no}"
VSCODIUM="${VSCODIUM:-no}"
FLATHUB="${FLATHUB:-no}"

fedora_ver="$(rpm -E %fedora)"

echo "==> Setting up Fedora ${fedora_ver} repositories..."

repo_rpms=()
if [ "$RPMFUSION_FREE" = "yes" ] && ! rpm -q rpmfusion-free-release >/dev/null 2>&1; then
    repo_rpms+=("https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${fedora_ver}.noarch.rpm")
fi

if [ "$RPMFUSION_NONFREE" = "yes" ] && ! rpm -q rpmfusion-nonfree-release >/dev/null 2>&1; then
    repo_rpms+=("https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${fedora_ver}.noarch.rpm")
fi

if [ "${#repo_rpms[@]}" -gt 0 ]; then
    sudo dnf install -y "${repo_rpms[@]}"
fi

if [ "$VSCODIUM" = "yes" ] && [ ! -f /etc/yum.repos.d/vscodium.repo ]; then
    echo "==> Adding VSCodium repository..."
    sudo rpmkeys --import https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg
    sudo tee /etc/yum.repos.d/vscodium.repo > /dev/null <<'EOF'
[vscodium]
name=VSCodium
baseurl=https://download.vscodium.com/rpms/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg
metadata_expire=1h
EOF
fi

echo "==> Upgrading system packages..."
sudo dnf upgrade --refresh -y

base_pkgs=(git curl wget unzip tar xz)
if [ "$FLATHUB" = "yes" ]; then
    base_pkgs+=(flatpak)
fi

echo "==> Installing base packages..."
sudo dnf install -y "${base_pkgs[@]}"

if [ "$FLATHUB" = "yes" ]; then
    echo "==> Adding Flathub remote..."
    sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
fi
