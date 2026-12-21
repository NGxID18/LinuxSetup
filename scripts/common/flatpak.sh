#!/usr/bin/env bash
set -euo pipefail

FP_DISCORD="${FP_DISCORD:-no}"
FP_STEAM="${FP_STEAM:-no}"
FP_ZAPZAP="${FP_ZAPZAP:-no}"
FP_EXTENSION_MANAGER="${FP_EXTENSION_MANAGER:-no}"
FP_GDM_SETTINGS="${FP_GDM_SETTINGS:-no}"
FP_LOUPE="${FP_LOUPE:-no}"
FP_SHOWTIME="${FP_SHOWTIME:-no}"

apps=()
if [ "$FP_DISCORD" = "yes" ];           then apps+=("com.discordapp.Discord"); fi
if [ "$FP_STEAM" = "yes" ];             then apps+=("com.valvesoftware.Steam"); fi
if [ "$FP_ZAPZAP" = "yes" ];            then apps+=("com.rtosta.zapzap"); fi
if [ "$FP_EXTENSION_MANAGER" = "yes" ]; then apps+=("com.mattjakeman.ExtensionManager"); fi
if [ "$FP_GDM_SETTINGS" = "yes" ];      then apps+=("io.github.realmazharhussain.GdmSettings"); fi
if [ "$FP_LOUPE" = "yes" ];             then apps+=("org.gnome.Loupe"); fi
if [ "$FP_SHOWTIME" = "yes" ];          then apps+=("org.gnome.Showtime"); fi

if [ "${#apps[@]}" -eq 0 ]; then
    echo "==> No Flatpak apps selected. Skipping."
    exit 0
fi

if ! command -v flatpak >/dev/null 2>&1; then
    echo "ERROR: flatpak is not installed. Run the distro repo.sh with FLATHUB=yes first." >&2
    exit 1
fi

if ! flatpak remotes --system --columns=name 2>/dev/null | grep -Fxq "flathub"; then
    echo "ERROR: System 'flathub' remote is not enabled. Enable Flathub in repo.sh first." >&2
    exit 1
fi

echo "==> Installing Flatpak apps: ${apps[*]}"

# Install in one batch first; fall back per app so one failure does not block the rest.
if ! sudo flatpak install -y --noninteractive flathub "${apps[@]}"; then
    failed=0
    for app in "${apps[@]}"; do
        if ! sudo flatpak install -y --noninteractive flathub "$app"; then
            echo "ERROR: Failed to install Flatpak app: $app" >&2
            failed=1
        fi
    done
    exit "$failed"
fi
