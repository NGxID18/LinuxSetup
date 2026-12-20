#!/usr/bin/env bash
set -euo pipefail

_SETUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_SETUP_DIR/../../tui.sh"

# Check if a DNF repo ID matches an enabled entry in $enabled_repos.
_is_dnf_repo_enabled() {
    grep -Fxq "$1" <<< "$enabled_repos"
}

# Check if flatpak is installed and the flathub remote is enabled.
_is_flathub_enabled() {
    command -v flatpak >/dev/null 2>&1 \
        && flatpak remotes --columns=name 2>/dev/null | grep -Fxq "flathub"
}

# Detect active repos, prompt user selection, and export yes/no flags.
setup_repos() {
    local enabled_repos=""
    if command -v dnf >/dev/null 2>&1; then
        enabled_repos="$(dnf -C repolist --enabled -q 2>/dev/null | awk '$1 == "repo" && $2 == "id" {next} NF {print $1}' || true)"
    fi

    local -a labels=(
        "RPM Fusion Free     - Multimedia codecs & FOSS tools"
        "RPM Fusion Nonfree  - NVIDIA drivers, Steam & proprietary codecs"
        "VSCodium            - Open-source VS Code RPM repository"
        "Flathub             - Flatpak & Flathub remote"
    )
    local -a states=(0 0 0 0)

    if _is_dnf_repo_enabled "rpmfusion-free";    then states[0]=1; fi
    if _is_dnf_repo_enabled "rpmfusion-nonfree"; then states[1]=1; fi
    if _is_dnf_repo_enabled "vscodium";          then states[2]=1; fi
    if _is_flathub_enabled;                      then states[3]=1; fi

    tui_multi_select "Fedora Repositories" labels states || return 1

    if [ "${states[0]}" -eq 1 ]; then RPMFUSION_FREE="yes";    else RPMFUSION_FREE="no"; fi
    if [ "${states[1]}" -eq 1 ]; then RPMFUSION_NONFREE="yes"; else RPMFUSION_NONFREE="no"; fi
    if [ "${states[2]}" -eq 1 ]; then VSCODIUM="yes";          else VSCODIUM="no"; fi
    if [ "${states[3]}" -eq 1 ]; then FLATHUB="yes";           else FLATHUB="no"; fi

    export RPMFUSION_FREE RPMFUSION_NONFREE VSCODIUM FLATHUB
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    setup_repos || exit 1
    printf 'RPMFUSION_FREE=%s\n'    "$RPMFUSION_FREE"
    printf 'RPMFUSION_NONFREE=%s\n' "$RPMFUSION_NONFREE"
    printf 'VSCODIUM=%s\n'          "$VSCODIUM"
    printf 'FLATHUB=%s\n'           "$FLATHUB"
else
    setup_repos || return 1
fi
