#!/usr/bin/env bash
set -euo pipefail

_NVIDIA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_NVIDIA_DIR/../repo.sh"

# Ensure RPM Fusion Nonfree is enabled before installing NVIDIA packages.
if ! fedora_repo_enabled "rpmfusion-nonfree"; then
    echo "ERROR: 'rpmfusion-nonfree' Repository Is Not Enabled" >&2
    exit 1
fi

# Target the newest installed kernel so builds match after a dnf upgrade without rebooting first.
latest_kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core | sort -V | tail -n1)"
if [ -z "$latest_kver" ]; then
    echo "ERROR: Could Not Detect Installed kernel-core Version." >&2
    exit 1
fi

echo "==> Installing akmods & Secure Boot Prerequisites For Kernel ${latest_kver}..."
sudo dnf install -y \
    "kernel-devel-${latest_kver}" \
    kernel-headers \
    kmodtool \
    akmods \
    mokutil

sb_enabled="no"
mok_generated="no"
mok_pending="no"
mok_key="/etc/pki/akmods/certs/public_key.der"
mok_priv="/etc/pki/akmods/private/private_key.priv"

# Prepare and verify the akmods MOK signing key before installing akmod-nvidia.
if mokutil --sb-state 2>/dev/null | grep -i "enabled" >/dev/null; then
    sb_enabled="yes"
    echo "==> UEFI Secure Boot Is Enabled."
    echo "==> Installing openssl For MOK Key Generation..."
    sudo dnf install -y openssl

    if ! sudo test -f "$mok_key" || ! sudo test -f "$mok_priv"; then
        echo "==> Generating akmods MOK Signing Key..."
        sudo kmodgenca -a --force
        mok_generated="yes"
    fi

    if ! sudo test -f "$mok_key" || ! sudo test -f "$mok_priv"; then
        echo "ERROR: Failed To Generate akmods MOK Key Pair In /etc/pki/akmods/." >&2
        sudo ls -la /etc/pki/akmods /etc/pki/akmods/certs /etc/pki/akmods/private >&2 || true
        exit 1
    fi

    mok_status="$(sudo mokutil --test-key "$mok_key" 2>&1 || true)"
    if grep -qi "already enrolled" <<< "$mok_status"; then
        echo "==> akmods MOK Key Is Already Enrolled."
    elif grep -qi "already in the enrollment request" <<< "$mok_status"; then
        echo "==> akmods MOK Key Is Already Queued For Enrollment."
        mok_pending="yes"
    else
        echo ""
        echo "==> [ACTION REQUIRED] MOK Key Enrollment For Secure Boot"
        echo "    Next, mokutil will ask you to create a one-time password (twice)."
        echo "    This is NOT your sudo password. Minimum 8 characters (8-16 allowed)."
        echo "    Recommended: 12345678 (easy to type; MokManager uses US QWERTY)."
        echo ""

        mok_imported="no"
        for attempt in 1 2 3; do
            if sudo mokutil --import "$mok_key"; then
                mok_imported="yes"
                break
            fi
            echo "  -> mokutil --import failed (attempt ${attempt}/3)." >&2
        done

        mok_status="$(sudo mokutil --test-key "$mok_key" 2>&1 || true)"
        if [ "$mok_imported" != "yes" ] || ! grep -qiE "already enrolled|already in the enrollment request" <<< "$mok_status"; then
            echo "ERROR: Secure Boot MOK Key Enrollment Could Not Be Verified." >&2
            echo "       mokutil output: ${mok_status}" >&2
            exit 1
        fi

        if grep -qi "already in the enrollment request" <<< "$mok_status"; then
            mok_pending="yes"
        fi
    fi
fi

echo "==> Installing NVIDIA Driver From RPM Fusion Nonfree..."
sudo dnf install -y \
    akmod-nvidia \
    xorg-x11-drv-nvidia-cuda \
    xorg-x11-drv-nvidia-power \
    nvidia-settings \
    nvidia-persistenced \
    libva-nvidia-driver

echo "==> Enabling NVIDIA systemd Services..."
nvidia_svcs=(
    nvidia-persistenced.service
    nvidia-suspend.service
    nvidia-resume.service
    nvidia-hibernate.service
    nvidia-powerd.service
)
present_svcs=()
for svc in "${nvidia_svcs[@]}"; do
    if [ -e "/usr/lib/systemd/system/${svc}" ] \
        || [ -e "/etc/systemd/system/${svc}" ] \
        || systemctl list-unit-files "$svc" --no-legend 2>/dev/null | grep -q .; then
        present_svcs+=("$svc")
    else
        echo "  -> WARNING: systemd Unit Not Found, Skipping: ${svc}" >&2
    fi
done
if [ "${#present_svcs[@]}" -gt 0 ]; then
    sudo systemctl enable "${present_svcs[@]}"
fi

# Wait for any background akmods build triggered by %posttrans to avoid lock contention.
# akmods.service uses Type=oneshot + RemainAfterExit=yes ("active (exited)" after boot),
# so only wait while an akmods unit is activating/starting or akmods processes are running.
waited=0
akmods_timeout=600
while [ "$waited" -lt "$akmods_timeout" ] && (
    [ "$(systemctl show -p SubState --value akmods.service 2>/dev/null || true)" = "start" ] \
    || systemctl list-units --type=service --state=activating --no-legend 'akmods*.service' 2>/dev/null | grep -q . \
    || pgrep -x akmods >/dev/null 2>&1 \
    || pgrep -x akmodsbuild >/dev/null 2>&1
); do
    if [ "$waited" -eq 0 ]; then
        echo "==> Waiting For Background akmods Build To Finish..."
    fi
    sleep 3
    waited=$((waited + 3))
done
if [ "$waited" -ge "$akmods_timeout" ]; then
    echo "  -> WARNING: Timed Out Waiting For Background akmods Build After ${akmods_timeout}s." >&2
fi

need_build="no"
need_rebuild="no"
if ! modinfo -k "$latest_kver" nvidia >/dev/null 2>&1; then
    need_build="yes"
elif [ "$mok_generated" = "yes" ]; then
    need_build="yes"
    need_rebuild="yes"
elif [ "$sb_enabled" = "yes" ] && [ -z "$(modinfo -k "$latest_kver" -F signer nvidia 2>/dev/null || true)" ]; then
    need_build="yes"
    need_rebuild="yes"
fi

if [ "$need_build" = "yes" ]; then
    akmods_args=(--force --akmod nvidia --kernels "$latest_kver")
    if [ "$need_rebuild" = "yes" ]; then
        akmods_args=(--rebuild "${akmods_args[@]}")
        echo "==> Rebuilding & Signing NVIDIA Kernel Module For Kernel ${latest_kver}..."
    else
        echo "==> Building NVIDIA Kernel Module For Kernel ${latest_kver}..."
    fi
    if ! sudo akmods "${akmods_args[@]}"; then
        echo "  -> WARNING: akmods Returned A Non-Zero Exit Code; Verifying Output..." >&2
    fi
fi

# akmods can exit 0 even when a build fails, so verify both module presence and signature.
if ! modinfo -k "$latest_kver" nvidia >/dev/null 2>&1; then
    echo "ERROR: NVIDIA Kernel Module For ${latest_kver} Was Not Built." >&2
    failed_log="$(sudo find /var/cache/akmods/nvidia -maxdepth 1 -name '*.failed.log' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2- || true)"
    if [ -n "$failed_log" ] && sudo test -r "$failed_log"; then
        echo "Last 40 lines of ${failed_log}:" >&2
        sudo tail -n 40 "$failed_log" >&2
    fi
    exit 1
fi

if [ "$sb_enabled" = "yes" ]; then
    mod_signer="$(modinfo -k "$latest_kver" -F signer nvidia 2>/dev/null || true)"
    if [ -z "$mod_signer" ]; then
        echo "ERROR: NVIDIA Kernel Module For ${latest_kver} Is Unsigned While Secure Boot Is Enabled." >&2
        exit 1
    fi
    echo "==> Verified Signed NVIDIA Module (Signer: ${mod_signer})."
fi

echo "==> Rebuilding initramfs For Kernel ${latest_kver}..."
sudo dracut --force --kver "$latest_kver"

echo "==> NVIDIA Driver Installation Complete. Reboot To Load The New Kernel & Driver."
if [ "$mok_pending" = "yes" ]; then
    echo ""
    echo "==> [SECURE BOOT REMINDER] After rebooting, in the blue MokManager screen:"
    echo "    1. Select 'Enroll MOK'"
    echo "    2. Select 'Continue' -> 'Yes'"
    echo "    3. Enter the temporary password you just created for mokutil"
    echo "    4. Select 'Reboot'"
fi
