#!/usr/bin/env bash
set -euo pipefail

pkgs=(
    gdm
    gnome-shell
    gnome-session
    gnome-settings-daemon
    gnome-control-center
    gnome-keyring
    gnome-keyring-pam
    gvfs-mtp
    gnome-tweaks
    nautilus
    xdg-desktop-portal-gnome
    xdg-user-dirs-gtk
)

# Extra sensor dependencies for the Vitals extension in scripts/common/de/gnome.sh.
if [ "${INSTALL_GNOME_CONFIG:-no}" = "yes" ]; then
    pkgs+=(libgtop2 lm_sensors)
fi

# Skip packages already installed (including ones pulled in as dependencies).
missing_pkgs=()
for pkg in "${pkgs[@]}"; do
    if ! rpm -q "$pkg" >/dev/null 2>&1; then
        missing_pkgs+=("$pkg")
    fi
done

if [ "${#missing_pkgs[@]}" -gt 0 ]; then
    echo "==> Installing Minimal GNOME Packages: ${missing_pkgs[*]}"
    sudo dnf --exclude=gnome-tour,malcontent-control install -y "${missing_pkgs[@]}"
else
    echo "==> All Minimal GNOME Packages Are Already Installed. Skipping dnf."
fi

bloat_pkgs=(
    gnome-tour
    malcontent-control
)
installed_bloat=()
for pkg in "${bloat_pkgs[@]}"; do
    if rpm -q "$pkg" >/dev/null 2>&1; then
        installed_bloat+=("$pkg")
    fi
done

if [ "${#installed_bloat[@]}" -gt 0 ]; then
    echo "==> Removing Unwanted GNOME Packages: ${installed_bloat[*]}"
    sudo dnf remove -y "${installed_bloat[@]}"
fi

echo "==> Enabling GDM & Graphical Boot Target..."
sudo systemctl enable -f gdm
sudo systemctl set-default graphical.target
