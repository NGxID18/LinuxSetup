#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/NGxID18/LinuxSetup.git"
TARBALL_URL="https://github.com/NGxID18/LinuxSetup/archive/refs/heads/main.tar.gz"

# Refuse root execution so user configs target the normal user's home directory.
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    echo "ERROR: Do Not Run install.sh As Root Or With sudo." >&2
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
    trap 'rm -rf "$CLEANUP_DIR"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    if command -v git >/dev/null 2>&1; then
        git clone --depth 1 "$REPO_URL" "$CLEANUP_DIR" </dev/null
    elif command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1; then
        curl -fsSL --retry 2 --connect-timeout 10 --max-time 120 "$TARBALL_URL" | tar -xz -C "$CLEANUP_DIR" --strip-components=1
    elif command -v wget >/dev/null 2>&1 && command -v tar >/dev/null 2>&1; then
        wget --tries=3 --timeout=15 -qO- "$TARBALL_URL" | tar -xz -C "$CLEANUP_DIR" --strip-components=1
    else
        echo "ERROR: Neither git Nor (curl/wget + tar) Is Available." >&2
        exit 1
    fi

    chmod +x "$CLEANUP_DIR/install.sh"
    find "$CLEANUP_DIR/scripts" -type f -name '*.sh' -exec chmod +x {} +
    if [ -e /dev/tty ] && ( : </dev/tty ) 2>/dev/null; then
        "$CLEANUP_DIR/install.sh" "$@" </dev/tty
    else
        "$CLEANUP_DIR/install.sh" "$@"
    fi
    exit $?
fi

export ROOT_DIR

if [ ! -f /etc/os-release ]; then
    echo "ERROR: Cannot Detect Distribution (/etc/os-release Missing)." >&2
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
        echo "ERROR: Unsupported Distribution: ${ID:-unknown}" >&2
        exit 1
        ;;
esac

DISTRO_DIR="$ROOT_DIR/scripts/distro/$DISTRO"

if [ ! -s "$DISTRO_DIR/setup.sh" ]; then
    echo "ERROR: Setup Script For '$DISTRO' Is Not Implemented Yet." >&2
    exit 1
fi

# 1) Collect user choices via the distro's setup.sh (sourced so exported flags stay in this shell).
if ! source "$DISTRO_DIR/setup.sh"; then
    echo "==> Installation Cancelled." >&2
    exit 1
fi

# 2) Ask for sudo once and keep it alive during long installs.
sudo -v
(
    exec >/dev/null 2>&1
    sleep_pid=""
    trap 'if [ -n "${sleep_pid:-}" ]; then kill "$sleep_pid" 2>/dev/null || true; fi; exit 0' TERM INT
    while kill -0 "$$" 2>/dev/null; do
        sleep 60 &
        sleep_pid=$!
        wait "$sleep_pid" || break
        sudo -n -v 2>/dev/null || exit 0
    done
) &
SUDO_KEEPALIVE_PID=$!
trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true; wait "$SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Stage 1: Repositories & base packages.
"$DISTRO_DIR/repo.sh"

# Stage 2: GPU drivers.
case "${GPU_DRIVER:-none}" in
    amd)    "$DISTRO_DIR/driver/amd.sh" ;;
    nvidia) "$DISTRO_DIR/driver/nvidia.sh" ;;
    none)   ;;
    *)
        echo "ERROR: Unknown GPU_DRIVER Value: $GPU_DRIVER" >&2
        exit 1
        ;;
esac

# Stage 3: Desktop environment, system services & native apps.
if [ "${INSTALL_GNOME:-no}" = "yes" ]; then
    "$DISTRO_DIR/de/gnome.sh"
    if [ "${INSTALL_GNOME_CONFIG:-no}" = "yes" ]; then
        "$ROOT_DIR/scripts/common/de/gnome.sh"
    fi
fi
"$DISTRO_DIR/apps/services.sh"
"$DISTRO_DIR/apps/desktop.sh"

# Stage 4: Flatpak apps (runs after native apps).
if [ "${FLATHUB:-no}" = "yes" ]; then
    "$ROOT_DIR/scripts/common/flatpak.sh"
fi

echo ""
echo "==> Installation Complete! Reboot To Apply All Changes."

# Repeat the MokManager reminder at the end so it is not buried in install logs.
if [ "${GPU_DRIVER:-none}" = "nvidia" ] && command -v mokutil >/dev/null 2>&1; then
    mok_key="/etc/pki/akmods/certs/public_key.der"
    if mokutil --sb-state 2>/dev/null | grep -i "enabled" >/dev/null && sudo test -f "$mok_key"; then
        mok_status="$(sudo mokutil --test-key "$mok_key" 2>&1 || true)"
        if grep -qi "already in the enrollment request" <<< "$mok_status"; then
            echo ""
            echo "==> [SECURE BOOT REMINDER] After rebooting, in the blue MokManager screen:"
            echo "    1. Select 'Enroll MOK'"
            echo "    2. Select 'Continue' -> 'Yes'"
            echo "    3. Enter the temporary password you created for mokutil"
            echo "    4. Select 'Reboot'"
        fi
    fi
fi
