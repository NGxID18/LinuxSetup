#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="${ROOT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

echo "==> Configuring Fastfetch..."
mkdir -p "$HOME/.config/fastfetch"
cp "$ROOT_DIR/config/cli/fastfetch/config.jsonc" "$HOME/.config/fastfetch/config.jsonc"

echo "==> Configuring Kitty & JetBrainsMono Nerd Font..."
tmp_font=""
trap 'rm -f "${tmp_font:-}"' EXIT

if ! grep -qi "JetBrainsMono Nerd Font" <<< "$(fc-list 2>/dev/null || true)"; then
    echo "  -> Downloading JetBrainsMono Nerd Font..."
    font_dir="/usr/local/share/fonts/JetBrainsMonoNerd"
    tmp_font="$(mktemp /tmp/jetbrainsmono.XXXXXX.tar.xz)"
    sudo mkdir -p "$font_dir"
    curl -fsSL --retry 2 --connect-timeout 10 --max-time 180 "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz" -o "$tmp_font"
    sudo tar --no-same-owner -xJf "$tmp_font" -C "$font_dir"
    sudo chmod 755 "$font_dir"
    sudo find "$font_dir" -type d -exec chmod 755 {} +
    sudo find "$font_dir" -type f -exec chmod 644 {} +
    rm -f "$tmp_font"
    tmp_font=""
    sudo fc-cache -f
fi

mkdir -p "$HOME/.config/kitty"
cp -r "$ROOT_DIR/config/cli/terminal/kitty/." "$HOME/.config/kitty/"

echo "==> Configuring Zsh & Plugins..."
if [ ! -f /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh ] \
    && [ ! -f /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh ]; then
    echo "  -> Cloning zsh-autosuggestions..."
    sudo mkdir -p /usr/share/zsh/plugins
    sudo rm -rf /usr/share/zsh/plugins/zsh-autosuggestions
    sudo git clone --depth 1 https://github.com/zsh-users/zsh-autosuggestions /usr/share/zsh/plugins/zsh-autosuggestions
fi

if [ ! -f /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ] \
    && [ ! -f /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]; then
    echo "  -> Cloning zsh-syntax-highlighting..."
    sudo mkdir -p /usr/share/zsh/plugins
    sudo rm -rf /usr/share/zsh/plugins/zsh-syntax-highlighting
    sudo git clone --depth 1 https://github.com/zsh-users/zsh-syntax-highlighting /usr/share/zsh/plugins/zsh-syntax-highlighting
fi

if [ -f "$HOME/.zshrc" ] && ! cmp -s "$ROOT_DIR/config/cli/shell/.zshrc" "$HOME/.zshrc"; then
    cp "$HOME/.zshrc" "$HOME/.zshrc.bak"
fi
cp "$ROOT_DIR/config/cli/shell/.zshrc" "$HOME/.zshrc"

target_user="${SUDO_USER:-${USER:-$(id -un)}}"
zsh_bin="$(command -v zsh || true)"
if [ -z "$zsh_bin" ]; then
    echo "ERROR: zsh Is Not Installed." >&2
    exit 1
fi
if ! grep -qxF "$zsh_bin" /etc/shells; then
    echo "$zsh_bin" | sudo tee -a /etc/shells > /dev/null
fi
current_shell="$(getent passwd "$target_user" 2>/dev/null | cut -d: -f7 || true)"
if [ "$current_shell" != "$zsh_bin" ]; then
    if command -v usermod >/dev/null 2>&1; then
        sudo usermod -s "$zsh_bin" "$target_user"
    else
        sudo chsh -s "$zsh_bin" "$target_user"
    fi
fi
