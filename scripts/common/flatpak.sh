#!/usr/bin/env bash
set -euo pipefail

FP_DISCORD="${FP_DISCORD:-no}"
FP_STEAM="${FP_STEAM:-no}"
FP_ZAPZAP="${FP_ZAPZAP:-no}"
FP_EXTENSION_MANAGER="${FP_EXTENSION_MANAGER:-no}"
FP_GDM_SETTINGS="${FP_GDM_SETTINGS:-no}"
FP_LOUPE="${FP_LOUPE:-no}"
FP_SHOWTIME="${FP_SHOWTIME:-no}"
FP_TEXT_EDITOR="${FP_TEXT_EDITOR:-no}"
FP_CALCULATOR="${FP_CALCULATOR:-no}"
FP_PAPERS="${FP_PAPERS:-no}"
FP_LIBREWOLF="${FP_LIBREWOLF:-no}"

apps=()
if [ "$FP_DISCORD" = "yes" ];           then apps+=("com.discordapp.Discord"); fi
if [ "$FP_STEAM" = "yes" ];             then apps+=("com.valvesoftware.Steam"); fi
if [ "$FP_ZAPZAP" = "yes" ];            then apps+=("com.rtosta.zapzap"); fi
if [ "$FP_EXTENSION_MANAGER" = "yes" ]; then apps+=("com.mattjakeman.ExtensionManager"); fi
if [ "$FP_GDM_SETTINGS" = "yes" ];      then apps+=("io.github.realmazharhussain.GdmSettings"); fi
if [ "$FP_LOUPE" = "yes" ];             then apps+=("org.gnome.Loupe"); fi
if [ "$FP_SHOWTIME" = "yes" ];          then apps+=("org.gnome.Showtime"); fi
if [ "$FP_TEXT_EDITOR" = "yes" ];       then apps+=("org.gnome.TextEditor"); fi
if [ "$FP_CALCULATOR" = "yes" ];        then apps+=("org.gnome.Calculator"); fi
if [ "$FP_PAPERS" = "yes" ];            then apps+=("org.gnome.Papers"); fi
if [ "$FP_LIBREWOLF" = "yes" ];         then apps+=("io.gitlab.librewolf-community"); fi

if [ "${#apps[@]}" -eq 0 ]; then
    echo "==> No Flatpak Apps Selected. Skipping."
    exit 0
fi

if ! command -v flatpak >/dev/null 2>&1; then
    echo "ERROR: flatpak Is Not Installed. Run The Distro repo.sh With FLATHUB=yes First." >&2
    exit 1
fi

if ! flatpak remotes --system --columns=name 2>/dev/null | grep -Fx "flathub" >/dev/null; then
    echo "ERROR: System 'flathub' Remote Is Not Enabled. Enable Flathub In repo.sh First." >&2
    exit 1
fi

# Skip Flatpak apps already installed system-wide so re-runs stay fast and clean.
missing_apps=()
for app in "${apps[@]}"; do
    if ! flatpak info --system "$app" >/dev/null 2>&1; then
        missing_apps+=("$app")
    fi
done

failed=0
if [ "${#missing_apps[@]}" -gt 0 ]; then
    echo "==> Installing Flatpak Apps: ${missing_apps[*]}"

    # Install in one batch first; fall back per app so one failure does not block the rest.
    if ! sudo flatpak install --system -y --noninteractive flathub "${missing_apps[@]}"; then
        for app in "${missing_apps[@]}"; do
            if ! sudo flatpak install --system -y --noninteractive flathub "$app"; then
                echo "ERROR: Failed To Install Flatpak App: $app" >&2
                failed=1
            fi
        done
    fi
else
    echo "==> All Selected Flatpak Apps Are Already Installed. Skipping."
fi

# Grant LibreWolf and ZapZap full access to the user's home directory when installed.
# Use --user overrides (also applies to --system apps) because Flatseal only reads
# ~/.local/share/flatpak/overrides/ and does not display /var/lib/flatpak/overrides/.
if [ "$FP_LIBREWOLF" = "yes" ] && flatpak info --system io.gitlab.librewolf-community >/dev/null 2>&1; then
    echo "==> Granting LibreWolf Access To Home Directory..."
    flatpak override --user --filesystem=home io.gitlab.librewolf-community
fi

if [ "$FP_ZAPZAP" = "yes" ] && flatpak info --system com.rtosta.zapzap >/dev/null 2>&1; then
    echo "==> Granting ZapZap Access To Home Directory..."
    flatpak override --user --filesystem=home com.rtosta.zapzap
fi

exit "$failed"
