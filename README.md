# Universal Linux Provisioning

Minimalist, interactive provisioning scripts and dotfiles for Linux distributions.

## Install (One-Liner)

### Recommended (`curl`)
```bash
curl -fsSL https://raw.githubusercontent.com/NGxID18/LinuxSetup/main/install.sh | bash
```

### Alternative (`wget`)
```bash
wget -qO- https://raw.githubusercontent.com/NGxID18/LinuxSetup/main/install.sh | bash
```

> Do not run `install.sh` as `root` or with `sudo`; it prompts for `sudo` once and keeps the session alive during installation.

## Supported Distributions

- **Fedora** — Implemented (`dnf5`, RPM Fusion, VSCodium, Flathub)
- **Arch Linux** — Planned (`scripts/distro/arch/setup.sh` stub)
- **Debian** — Planned (`scripts/distro/debian/setup.sh` stub)

## Interactive Workflow (Fedora)

1. **Repositories**: Auto-detects active repos (`dnf -C`, with `.repo` and `dnf5` override file fallback including `/usr/share/dnf5/repos.override.d` masking) and configures RPM Fusion Free/Nonfree, VSCodium, and system Flathub.
2. **GPU Driver**: Auto-detects GPU hardware (`lspci` with `/sys/bus/pci` fallback) and installs AMD (`mesa-va-drivers-freeworld` and `mesa-vulkan-drivers-freeworld` when RPM Fusion Free is enabled) or NVIDIA (`akmod-nvidia`, `cuda`, `openssl` + Secure Boot MOK enrollment, signed module verification).
3. **Desktop Environment**: Minimal GNOME & GDM with optional wallpapers (gracefully skipped if download fails or configured image is missing), extensions (`Blur My Shell`, `Vitals`, `AppIndicator`), and system-wide `dconf` defaults.
4. **System Stack & Services**: CLI stack (`fastfetch`, `kitty`, JetBrainsMono Nerd Font, `zsh` + plugins), Cockpit (`9090`), `zram-generator`, `tuned-ppd`, filesystem tools, and full RPM Fusion `ffmpeg`.
5. **Applications & Confirmation**: Native apps (`flatseal`, `codium`), system-scoped Flatpak apps from Flathub, and a pre-install summary confirmation screen.

## Structure

```text
.
├── install.sh
├── config/
│   ├── cli/
│   │   ├── fastfetch/config.jsonc
│   │   ├── shell/{.bashrc,.zshrc,config.fish}
│   │   └── terminal/kitty/{kitty.conf,current-theme.conf}
│   └── de/
│       └── gnome/settings.dconf
└── scripts/
    ├── tui.sh
    ├── common/
    │   ├── cli.sh
    │   ├── cockpit.sh
    │   ├── flatpak.sh
    │   ├── zram.sh
    │   └── de/gnome.sh
    └── distro/
        ├── arch/setup.sh
        ├── debian/setup.sh
        └── fedora/
            ├── setup.sh
            ├── repo.sh
            ├── apps/{desktop.sh,services.sh}
            ├── de/{gnome.sh,kde.sh}
            └── driver/{amd.sh,nvidia.sh}
```
