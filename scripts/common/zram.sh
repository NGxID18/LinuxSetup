#!/usr/bin/env bash
set -euo pipefail

# Default to physical RAM size in MB when ZRAM_SIZE is unset.
if [ -z "${ZRAM_SIZE:-}" ]; then
    ZRAM_SIZE="$(awk '/^MemTotal:/ {print int($2 / 1024)}' /proc/meminfo)"
fi

if ! [[ "$ZRAM_SIZE" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: Invalid ZRAM_SIZE Value: '$ZRAM_SIZE' (Expected Positive Integer MB)." >&2
    exit 1
fi

# swap-priority = 150 keeps zRAM preferred over disk swap (default -2) and zram-generator's default (100).
echo "==> Configuring zRAM (${ZRAM_SIZE} MB, zstd, Priority 150)..."
sudo tee /etc/systemd/zram-generator.conf > /dev/null <<EOF
[zram0]
zram-size = ${ZRAM_SIZE}
compression-algorithm = zstd
swap-priority = 150
EOF
sudo chmod 644 /etc/systemd/zram-generator.conf

echo "==> zRAM Configuration Saved & Will Take Effect After Reboot."
