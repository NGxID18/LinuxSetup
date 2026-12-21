#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Refuse root execution so user configs target the normal user's home directory.
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    echo "ERROR: Do not run install.sh as root or with sudo." >&2
    exit 1
fi

if [ ! -f /etc/os-release ]; then
    echo "ERROR: Cannot detect distribution (/etc/os-release missing)." >&2
    exit 1
fi

# shellcheck source=/dev/null
. /etc/os-release

# Match exact distro ID.
case "${ID:-}" in
    fedora) DISTRO="fedora" ;;
    debian) DISTRO="debian" ;;
    arch)   DISTRO="arch" ;;
    *)
        echo "ERROR: Unsupported distribution: ${ID:-unknown}" >&2
        exit 1
        ;;
esac

DISTRO_DIR="$ROOT_DIR/scripts/distro/$DISTRO"

if [ ! -s "$DISTRO_DIR/setup.sh" ]; then
    echo "ERROR: Setup script for '$DISTRO' is not implemented yet." >&2
    exit 1
fi

# Source setup.sh so exported choices remain available for subsequent scripts.
source "$DISTRO_DIR/setup.sh"

sudo -v
"$DISTRO_DIR/repo.sh"
