#!/usr/bin/env bash
set -euo pipefail

RPMFUSION_FREE="${RPMFUSION_FREE:-no}"
RPMFUSION_NONFREE="${RPMFUSION_NONFREE:-no}"
VSCODIUM="${VSCODIUM:-no}"
FLATHUB="${FLATHUB:-no}"

fedora_ver="$(rpm -E %fedora)"
enabled_repos="$(dnf -C repolist --enabled -q 2>/dev/null | awk '$1 == "repo" && $2 == "id" {next} NF {print $1}' || true)"

# Check if a DNF repo ID matches an enabled entry in $enabled_repos.
repo_is_enabled() {
    grep -Fxq "$1" <<< "$enabled_repos"
}

repo_rpms=()
dnf_opts=()
repos_disabled=0

# Queue install, enable, or disable actions for an RPM Fusion repo pair.
sync_rpmfusion() {
    local name="$1" want="$2"
    local pkg="${name}-release"
    local updates="${name}-updates"

    if [ "$want" = "yes" ]; then
        if ! rpm -q "$pkg" >/dev/null 2>&1; then
            local branch="${name#rpmfusion-}"
            repo_rpms+=("https://mirrors.rpmfusion.org/${branch}/fedora/${pkg}-${fedora_ver}.noarch.rpm")
        else
            if ! repo_is_enabled "$name";    then dnf_opts+=("${name}.enabled=1"); fi
            if ! repo_is_enabled "$updates"; then dnf_opts+=("${updates}.enabled=1"); fi
        fi
    else
        if repo_is_enabled "$name";    then dnf_opts+=("${name}.enabled=0");    repos_disabled=1; fi
        if repo_is_enabled "$updates"; then dnf_opts+=("${updates}.enabled=0"); repos_disabled=1; fi
    fi
}

echo "==> Syncing Fedora ${fedora_ver} repositories..."

sync_rpmfusion "rpmfusion-free"    "$RPMFUSION_FREE"
sync_rpmfusion "rpmfusion-nonfree" "$RPMFUSION_NONFREE"

if [ "$VSCODIUM" = "yes" ]; then
    if [ ! -f /etc/yum.repos.d/vscodium.repo ]; then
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
    elif ! repo_is_enabled "vscodium"; then
        dnf_opts+=("vscodium.enabled=1")
    fi
elif repo_is_enabled "vscodium"; then
    dnf_opts+=("vscodium.enabled=0")
    repos_disabled=1
fi

if [ "${#repo_rpms[@]}" -gt 0 ]; then
    sudo dnf install -y "${repo_rpms[@]}"
fi

if [ "${#dnf_opts[@]}" -gt 0 ]; then
    rpm -q dnf5-plugins >/dev/null 2>&1 || sudo dnf install -y dnf5-plugins
    sudo dnf config-manager setopt "${dnf_opts[@]}"
fi

if [ "$repos_disabled" -eq 1 ]; then
    echo "==> Repositories disabled; running distro-sync..."
    sudo dnf distro-sync --refresh -y
else
    echo "==> Upgrading system packages..."
    sudo dnf upgrade --refresh -y
fi

base_pkgs=(git curl wget unzip tar xz)
if [ "$FLATHUB" = "yes" ]; then
    base_pkgs+=(flatpak)
fi

echo "==> Installing base packages..."
sudo dnf install -y "${base_pkgs[@]}"

if [ "$FLATHUB" = "yes" ]; then
    echo "==> Enabling Flathub remote..."
    sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    sudo flatpak remote-modify --system --enable flathub
elif command -v flatpak >/dev/null 2>&1; then
    if flatpak remotes --system --columns=name 2>/dev/null | grep -Fxq "flathub"; then
        echo "==> Disabling system Flathub remote..."
        sudo flatpak remote-modify --system --disable flathub
    fi
    if flatpak remotes --user --columns=name 2>/dev/null | grep -Fxq "flathub"; then
        echo "==> Disabling user Flathub remote..."
        flatpak remote-modify --user --disable flathub
    fi
fi
