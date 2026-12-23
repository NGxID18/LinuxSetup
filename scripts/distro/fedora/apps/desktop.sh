#!/usr/bin/env bash
set -euo pipefail

_DESKTOP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_DESKTOP_DIR/../repo.sh"

APP_CODIUM="${APP_CODIUM:-no}"
APP_FLATSEAL="${APP_FLATSEAL:-no}"

pkgs=()

if [ "$APP_CODIUM" = "yes" ] && ! rpm -q codium >/dev/null 2>&1; then
    if ! fedora_repo_enabled "vscodium"; then
        echo "ERROR: 'vscodium' Repository Is Not Enabled" >&2
        exit 1
    fi
    pkgs+=(codium)
fi

if [ "$APP_FLATSEAL" = "yes" ] && ! rpm -q flatseal >/dev/null 2>&1; then
    pkgs+=(flatseal)
fi

if [ "${#pkgs[@]}" -eq 0 ]; then
    echo "==> No Native Desktop Apps To Install. Skipping."
    exit 0
fi

echo "==> Installing Native Desktop Apps: ${pkgs[*]}"
sudo dnf install -y "${pkgs[@]}"
