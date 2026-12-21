#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/NGxID18/LinuxSetup.git"
TARBALL_URL="https://github.com/NGxID18/LinuxSetup/archive/refs/heads/main.tar.gz"

# Refuse root execution so user configs target the normal user's home directory.
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    echo "ERROR: Do not run install.sh as root or with sudo." >&2
    exit 1
fi

# BASH_SOURCE[0] is unset when executed via curl | bash.
SCRIPT_PATH="${BASH_SOURCE[0]:-}"
if [ -n "$SCRIPT_PATH" ] && [ -f "$SCRIPT_PATH" ]; then
    ROOT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"
else
    ROOT_DIR=""
fi

# Download the repository when run without the local scripts directory.
if [ -z "$ROOT_DIR" ] || [ ! -f "$ROOT_DIR/scripts/tui.sh" ]; then
    echo "==> Downloading LinuxSetup..."
    CLEANUP_DIR="$(mktemp -d /tmp/linuxsetup.XXXXXX)"
    trap 'rm -rf "$CLEANUP_DIR"' EXIT INT TERM

    if command -v git >/dev/null 2>&1; then
        git clone --depth 1 "$REPO_URL" "$CLEANUP_DIR" </dev/null
    elif command -v curl >/dev/null 2>&1; then
        curl -fsSL "$TARBALL_URL" | tar -xz -C "$CLEANUP_DIR" --strip-components=1
    elif command -v wget >/dev/null 2>&1; then
        wget -qO- "$TARBALL_URL" | tar -xz -C "$CLEANUP_DIR" --strip-components=1
    else
        echo "ERROR: Neither git, curl, nor wget is available." >&2
        exit 1
    fi

    chmod -R +x "$CLEANUP_DIR/install.sh" "$CLEANUP_DIR/scripts"
    if [ -r /dev/tty ]; then
        "$CLEANUP_DIR/install.sh" "$@" </dev/tty
    else
        "$CLEANUP_DIR/install.sh" "$@"
    fi
    exit $?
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

# 1) Collect user choices via the distro's setup.sh (sourced so exported flags stay in this shell).
source "$DISTRO_DIR/setup.sh"

# 2) Ask for sudo once after setup succeeds, then run each install stage using those flags.
sudo -v
"$DISTRO_DIR/repo.sh"
