#!/usr/bin/env bash
set -euo pipefail

echo "==> Enabling Cockpit Socket..."
sudo systemctl daemon-reload
sudo systemctl enable --now cockpit.socket

echo "==> Configuring Firewall For Cockpit (Port 9090)..."
if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
    if ! sudo firewall-cmd --query-service=cockpit --permanent >/dev/null 2>&1; then
        sudo firewall-cmd --add-service=cockpit --permanent
        sudo firewall-cmd --reload
        echo "  -> Firewalld: Cockpit Service Allowed."
    else
        echo "  -> Firewalld: Cockpit Service Already Allowed."
    fi
elif command -v ufw >/dev/null 2>&1 && sudo ufw status 2>/dev/null | grep "Status: active" >/dev/null; then
    sudo ufw allow 9090/tcp comment 'Cockpit Web Console'
    echo "  -> UFW: Port 9090/tcp Allowed."
fi
