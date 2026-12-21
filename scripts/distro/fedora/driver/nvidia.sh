#!/usr/bin/env bash
set -euo pipefail

# Ensure RPM Fusion Nonfree is enabled before installing NVIDIA packages.
if ! dnf -C repolist --enabled -q 2>/dev/null | awk '$1 == "repo" && $2 == "id" {next} NF {print $1}' | grep -Fxq "rpmfusion-nonfree"; then
    echo "ERROR: 'rpmfusion-nonfree' repository is not enabled. Enable it in repo.sh first." >&2
    exit 1
fi

# Target the newest installed kernel so builds match after a dnf upgrade without rebooting first.
latest_kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core | sort -V | tail -n1)"
echo "==> Installing akmods and Secure Boot prerequisites for kernel ${latest_kver}..."
sudo dnf install -y \
    "kernel-devel-${latest_kver}" \
    kernel-headers \
    kmodtool \
    akmods \
    mokutil

mok_pending="no"
mok_key="/etc/pki/akmods/certs/public_key.der"

# Prepare and queue the akmods MOK signing key before installing akmod-nvidia.
if mokutil --sb-state 2>/dev/null | grep -qi "enabled"; then
    echo "==> UEFI Secure Boot is enabled."
    if [ ! -f "$mok_key" ]; then
        echo "==> Generating akmods MOK signing key..."
        sudo kmodgenca -a
    fi

    mok_status="$(mokutil --test-key "$mok_key" 2>&1 || true)"
    if ! grep -qiE "already enrolled|already in the enrollment request" <<< "$mok_status"; then
        echo ""
        echo "==> [ACTION REQUIRED] MOK key enrollment for Secure Boot"
        echo "    Next, mokutil will ask you to create a temporary password (twice)."
        echo "    This is NOT your sudo password; you will type it once in the blue"
        echo "    MokManager screen after restarting to load the signed NVIDIA driver."
        echo ""
        sudo mokutil --import "$mok_key"
        mok_pending="yes"
    fi
fi

echo "==> Installing NVIDIA driver from RPM Fusion Nonfree..."
sudo dnf install -y \
    akmod-nvidia \
    xorg-x11-drv-nvidia-cuda \
    xorg-x11-drv-nvidia-power \
    nvidia-settings \
    nvidia-persistenced \
    libva-nvidia-driver

echo "==> Enabling NVIDIA systemd services..."
sudo systemctl enable \
    nvidia-persistenced.service \
    nvidia-suspend.service \
    nvidia-resume.service \
    nvidia-hibernate.service \
    nvidia-powerd.service

echo "==> Building NVIDIA kernel module and initramfs for ${latest_kver}..."
sudo akmods --force --akmod nvidia --kernels "$latest_kver"

# akmods exits 0 even when a build fails, so verify the module actually exists.
if ! modinfo -k "$latest_kver" nvidia >/dev/null 2>&1; then
    echo "ERROR: NVIDIA kernel module for ${latest_kver} was not built. Check /var/cache/akmods/nvidia/ for details." >&2
    exit 1
fi

sudo dracut --force --kver "$latest_kver"

echo "==> NVIDIA driver installation complete. Reboot to load the new kernel and driver."
if [ "$mok_pending" = "yes" ]; then
    echo ""
    echo "==> [SECURE BOOT REMINDER] After rebooting, in the blue MokManager screen:"
    echo "    1. Select 'Enroll MOK'"
    echo "    2. Select 'Continue' -> 'Yes'"
    echo "    3. Enter the temporary password you just created for mokutil"
    echo "    4. Select 'Reboot'"
fi
