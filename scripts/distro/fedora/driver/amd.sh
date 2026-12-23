#!/usr/bin/env bash
set -euo pipefail

_AMD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_AMD_DIR/../repo.sh"

pkgs=(
    amd-gpu-firmware
    mesa-dri-drivers
)

# Install freeworld VA-API and Vulkan Video drivers for patented codecs when RPM Fusion Free is enabled.
if fedora_repo_enabled "rpmfusion-free"; then
    if rpm -q mesa-va-drivers >/dev/null 2>&1; then
        echo "==> Swapping mesa-va-drivers To mesa-va-drivers-freeworld..."
        sudo dnf swap -y mesa-va-drivers mesa-va-drivers-freeworld --allowerasing
    else
        pkgs+=(mesa-va-drivers-freeworld)
    fi

    if rpm -q mesa-vulkan-drivers >/dev/null 2>&1; then
        echo "==> Swapping mesa-vulkan-drivers To mesa-vulkan-drivers-freeworld..."
        sudo dnf swap -y mesa-vulkan-drivers mesa-vulkan-drivers-freeworld --allowerasing
    else
        pkgs+=(mesa-vulkan-drivers-freeworld)
    fi
elif ! rpm -q mesa-vulkan-drivers-freeworld >/dev/null 2>&1; then
    pkgs+=(mesa-vulkan-drivers)
fi

missing_pkgs=()
for pkg in "${pkgs[@]}"; do
    if ! rpm -q "$pkg" >/dev/null 2>&1; then
        missing_pkgs+=("$pkg")
    fi
done

if [ "${#missing_pkgs[@]}" -gt 0 ]; then
    echo "==> Installing AMD GPU Driver & Packages: ${missing_pkgs[*]}"
    sudo dnf install -y "${missing_pkgs[@]}" --allowerasing
else
    echo "==> All AMD GPU Driver Packages Are Already Installed. Skipping."
fi
