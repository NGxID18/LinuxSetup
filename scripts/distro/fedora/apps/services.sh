#!/usr/bin/env bash
set -euo pipefail

# Handles non-GUI services, system utilities, CLI stack, Cockpit, zRAM, and codecs.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${ROOT_DIR:-$(cd "$SCRIPT_DIR/../../../.." && pwd)}"
source "$SCRIPT_DIR/../repo.sh"

SYS_CLI="${SYS_CLI:-no}"
SYS_COCKPIT="${SYS_COCKPIT:-no}"
SYS_ZRAM="${SYS_ZRAM:-no}"
ZRAM_SIZE="${ZRAM_SIZE:-}"

SVC_TUNED="${SVC_TUNED:-no}"
SVC_FS_TOOLS="${SVC_FS_TOOLS:-no}"
SVC_FFMPEG="${SVC_FFMPEG:-no}"

pkgs=()

if [ "$SYS_CLI" = "yes" ]; then
    pkgs+=(
        fastfetch
        kitty
        fontconfig
        zsh
        zsh-autosuggestions
        zsh-syntax-highlighting
    )
fi

if [ "$SYS_COCKPIT" = "yes" ]; then
    pkgs+=(
        cockpit
        cockpit-storaged
        cockpit-networkmanager
        cockpit-selinux
        udisks2
    )
fi

if [ "$SYS_ZRAM" = "yes" ]; then
    pkgs+=(zram-generator)
fi

if [ "$SVC_TUNED" = "yes" ]; then
    if rpm -q power-profiles-daemon >/dev/null 2>&1; then
        echo "==> Replacing power-profiles-daemon With tuned-ppd..."
        sudo dnf swap -y power-profiles-daemon tuned-ppd --allowerasing
        pkgs+=(tuned)
    else
        pkgs+=(tuned tuned-ppd)
    fi
fi

if [ "$SVC_FS_TOOLS" = "yes" ]; then
    pkgs+=(
        util-linux
        udisks2
        udisks2-btrfs
        udisks2-lvm2
        btrfs-progs
        lvm2
        ntfs-3g
        exfatprogs
        xfsprogs
        dosfstools
        e2fsprogs
    )
fi

# Skip packages already installed (and deduplicate udisks2 if both Cockpit and FS tools are enabled).
missing_pkgs=()
for pkg in "${pkgs[@]}"; do
    if ! rpm -q "$pkg" >/dev/null 2>&1 && [[ " ${missing_pkgs[*]:-} " != *" $pkg "* ]]; then
        missing_pkgs+=("$pkg")
    fi
done

if [ "${#missing_pkgs[@]}" -gt 0 ]; then
    echo "==> Installing System & Service Packages: ${missing_pkgs[*]}"
    sudo dnf install -y "${missing_pkgs[@]}"
fi

if [ "$SVC_FFMPEG" = "yes" ] && ! rpm -q ffmpeg >/dev/null 2>&1; then
    if ! fedora_repo_enabled "rpmfusion-free"; then
        echo "ERROR: 'rpmfusion-free' Repository Is Required For Full ffmpeg" >&2
        exit 1
    fi

    if rpm -q ffmpeg-free >/dev/null 2>&1; then
        echo "==> Swapping ffmpeg-free To RPM Fusion ffmpeg..."
        sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing
    else
        echo "==> Installing RPM Fusion ffmpeg..."
        sudo dnf install -y ffmpeg --allowerasing
    fi
fi

if [ "$SVC_TUNED" = "yes" ]; then
    echo "==> Enabling tuned & tuned-ppd..."
    sudo systemctl enable --now tuned tuned-ppd
fi

if [ "$SYS_CLI" = "yes" ]; then
    ROOT_DIR="$ROOT_DIR" "$ROOT_DIR/scripts/common/cli.sh"
fi

if [ "$SYS_COCKPIT" = "yes" ]; then
    "$ROOT_DIR/scripts/common/cockpit.sh"
fi

if [ "$SYS_ZRAM" = "yes" ]; then
    ZRAM_SIZE="$ZRAM_SIZE" "$ROOT_DIR/scripts/common/zram.sh"
fi
