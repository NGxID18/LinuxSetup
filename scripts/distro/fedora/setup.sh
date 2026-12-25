#!/usr/bin/env bash
set -euo pipefail

_SETUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_SETUP_DIR/../../tui.sh"
source "$_SETUP_DIR/repo.sh"

# Check if a DNF repo ID matches an enabled entry in $enabled_repos.
_is_dnf_repo_enabled() {
    grep -Fxq "$1" <<< "$enabled_repos"
}

# Check if flatpak is installed and the system flathub remote is enabled.
_is_flathub_enabled() {
    command -v flatpak >/dev/null 2>&1 \
        && flatpak remotes --system --columns=name 2>/dev/null | grep -Fx "flathub" >/dev/null
}

# Detect active repos, prompt user selection, and export yes/no flags.
setup_repos() {
    local enabled_repos=""
    enabled_repos="$(fedora_enabled_repos)"

    local -a labels=(
        "RPM Fusion Free     - Multimedia Codecs & FOSS tools"
        "RPM Fusion Nonfree  - NVIDIA drivers & Proprietary Codecs"
        "VSCodium            - Open-source VS Code RPM repository"
        "Flathub             - Flatpak & Flathub remote"
    )
    local -a states=(0 0 0 0)

    if _is_dnf_repo_enabled "rpmfusion-free";    then states[0]=1; fi
    if _is_dnf_repo_enabled "rpmfusion-nonfree"; then states[1]=1; fi
    if _is_dnf_repo_enabled "vscodium";          then states[2]=1; fi
    if _is_flathub_enabled;                      then states[3]=1; fi

    tui_multi_select "Fedora Repositories" labels states || return 1

    if [ "${states[0]}" -eq 1 ]; then RPMFUSION_FREE="yes";    else RPMFUSION_FREE="no"; fi
    if [ "${states[1]}" -eq 1 ]; then RPMFUSION_NONFREE="yes"; else RPMFUSION_NONFREE="no"; fi
    if [ "${states[2]}" -eq 1 ]; then VSCODIUM="yes";          else VSCODIUM="no"; fi
    if [ "${states[3]}" -eq 1 ]; then FLATHUB="yes";           else FLATHUB="no"; fi

    export RPMFUSION_FREE RPMFUSION_NONFREE VSCODIUM FLATHUB
}

# Detect GPU vendors using lspci with a /sys/bus/pci fallback for minimal installs.
_detect_gpu_vendors() {
    local gpu_info=""
    if command -v lspci >/dev/null 2>&1; then
        gpu_info="$(lspci 2>/dev/null | grep -iE 'vga|3d|display' || true)"
        if [ -n "$gpu_info" ]; then
            printf '%s\n' "$gpu_info"
            return 0
        fi
    fi

    local dev cls vendor
    for dev in /sys/bus/pci/devices/*; do
        [ -r "$dev/class" ] && [ -r "$dev/vendor" ] || continue
        cls="$(<"$dev/class")"
        case "$cls" in
            0x03*)
                vendor="$(<"$dev/vendor")"
                case "${vendor,,}" in
                    0x10de) echo "nvidia" ;;
                    0x1002) echo "amd" ;;
                    0x8086) echo "intel" ;;
                esac
                ;;
        esac
    done
}

# Detect GPU hardware, prompt driver choice, and export GPU_DRIVER.
setup_gpu() {
    local amd_label="AMD    - Mesa Vulkan & Firmware (RPM Fusion Free for codecs)"
    if [ "${RPMFUSION_FREE:-no}" = "yes" ]; then
        amd_label="AMD    - Mesa Vulkan & Freeworld VA-API/Vulkan Video"
    fi

    local -a ids=("none" "amd")
    local -a labels=(
        "Skip   - Do not install GPU drivers"
        "$amd_label"
    )
    local title="Fedora GPU Driver"
    if [ "${RPMFUSION_NONFREE:-no}" = "yes" ]; then
        ids+=("nvidia")
        labels+=("NVIDIA - Akmod, Nvidia Open Kernel, CUDA & Secure Boot MOK")
    else
        title="Fedora GPU Driver (NVIDIA requires RPM Fusion Nonfree)"
    fi

    local selected=0 gpu_info=""
    gpu_info="$(_detect_gpu_vendors)"
    if [ "${RPMFUSION_NONFREE:-no}" = "yes" ] && grep -qi "nvidia" <<< "$gpu_info"; then
        selected=2
    elif grep -qiE "amd|ati|radeon" <<< "$gpu_info"; then
        selected=1
    fi

    tui_select "$title" labels selected || return 1

    GPU_DRIVER="${ids[$selected]}"
    export GPU_DRIVER
}

# Prompt GNOME installation and optional wallpapers/extensions config.
setup_gnome() {
    INSTALL_GNOME="no"
    INSTALL_GNOME_CONFIG="no"

    local -a gnome_opts=(
        "No  - Skip GNOME desktop"
        "Yes - Install minimal GNOME & GDM"
    )
    local gnome_sel=0
    if rpm -q gnome-shell >/dev/null 2>&1; then
        gnome_sel=1
    fi

    tui_select "GNOME Desktop" gnome_opts gnome_sel || return 1
    if [ "$gnome_sel" -eq 1 ]; then
        INSTALL_GNOME="yes"

        local -a cfg_opts=(
            "No  - Skip extra GNOME config"
            "Yes - Install Wallpapers, Extensions (Blur My Shell, Vitals, AppIndicator) & dconf"
        )
        local cfg_sel=0
        tui_select "GNOME Extra Configuration (Optional)" cfg_opts cfg_sel || return 1
        if [ "$cfg_sel" -eq 1 ]; then
            INSTALL_GNOME_CONFIG="yes"
        fi
    fi

    export INSTALL_GNOME INSTALL_GNOME_CONFIG
}

# Prompt CLI stack, Cockpit, and zRAM swap size, pre-checking already installed ones.
setup_system() {
    SYS_CLI="no"
    SYS_COCKPIT="no"
    SYS_ZRAM="no"
    ZRAM_SIZE=""

    local -a labels=(
        "CLI Stack     - Fastfetch, Kitty, Nerd Font, Zsh + Plugins"
        "Cockpit       - Web admin console (port 9090)"
    )
    local -a states=(0 0)

    if rpm -q fastfetch kitty fontconfig zsh zsh-autosuggestions zsh-syntax-highlighting >/dev/null 2>&1; then
        states[0]=1
    fi
    if rpm -q cockpit >/dev/null 2>&1; then
        states[1]=1
    fi

    tui_multi_select "Fedora System Stack" labels states || return 1

    if [ "${states[0]}" -eq 1 ]; then SYS_CLI="yes"; fi
    if [ "${states[1]}" -eq 1 ]; then SYS_COCKPIT="yes"; fi

    local -a zram_sizes=("" "2048" "4096" "8192" "16384" "32768")
    local -a zram_labels=(
        "Skip  - Keep current/default zRAM config"
        "2 GB  - 2048 MB (zstd, priority 150)"
        "4 GB  - 4096 MB (zstd, priority 150)"
        "8 GB  - 8192 MB (zstd, priority 150)"
        "16 GB - 16384 MB (zstd, priority 150)"
        "32 GB - 32768 MB (zstd, priority 150)"
    )
    local zram_title="zRAM Swap Size (zstd)" ram_gib=""
    if [ -r /proc/meminfo ]; then
        ram_gib="$(awk '/^MemTotal:/ {printf "%.1f", $2 / 1048576}' /proc/meminfo 2>/dev/null || true)"
        if [ -n "$ram_gib" ]; then
            zram_title="zRAM Swap Size (zstd) - Detected RAM: ${ram_gib} GiB"
        fi
    fi

    local zram_sel=0
    if [ -f /etc/systemd/zram-generator.conf ]; then
        local current_zram i
        current_zram="$(awk -F= '/^[[:space:]]*zram-size[[:space:]]*=/{sub(/[[:space:]]*#.*/, "", $2); gsub(/[[:space:]]/, "", $2); print $2; exit}' /etc/systemd/zram-generator.conf)"
        for ((i = 1; i < ${#zram_sizes[@]}; i++)); do
            if [ "${zram_sizes[$i]}" = "$current_zram" ]; then
                zram_sel="$i"
                break
            fi
        done
    fi

    tui_select "$zram_title" zram_labels zram_sel || return 1
    if [ "$zram_sel" -gt 0 ]; then
        SYS_ZRAM="yes"
        ZRAM_SIZE="${zram_sizes[$zram_sel]}"
    fi

    export SYS_CLI SYS_COCKPIT SYS_ZRAM ZRAM_SIZE
}

# Prompt background services and CLI utilities, pre-checking already installed ones.
setup_services() {
    SVC_TUNED="no"
    SVC_FS_TOOLS="no"
    SVC_FFMPEG="no"

    local -a ids=("tuned" "fs-tools")
    local -a labels=(
        "Tuned + PPD   - Power & Performance Daemon"
        "FS Tools      - Btrfs, XFS, exFAT, ext4, FAT, NTFS, LVM2"
    )
    local -a states=(0 0)

    if rpm -q tuned tuned-ppd >/dev/null 2>&1; then states[0]=1; fi
    if rpm -q util-linux udisks2 udisks2-btrfs udisks2-lvm2 btrfs-progs lvm2 ntfs-3g exfatprogs xfsprogs dosfstools e2fsprogs >/dev/null 2>&1; then states[1]=1; fi

    local title="Fedora Background Services & Utilities"
    if [ "${RPMFUSION_FREE:-no}" = "yes" ]; then
        ids+=("ffmpeg")
        labels+=("FFmpeg        - Full Multimedia Codecs From RPM Fusion Free")
        if rpm -q ffmpeg >/dev/null 2>&1; then states+=(1); else states+=(0); fi
    else
        title="Fedora Background Services (FFmpeg requires RPM Fusion Free)"
    fi

    tui_multi_select "$title" labels states || return 1

    local i
    for ((i = 0; i < ${#ids[@]}; i++)); do
        if [ "${states[$i]}" -eq 1 ]; then
            case "${ids[$i]}" in
                tuned)    SVC_TUNED="yes" ;;
                fs-tools) SVC_FS_TOOLS="yes" ;;
                ffmpeg)   SVC_FFMPEG="yes" ;;
            esac
        fi
    done

    export SVC_TUNED SVC_FS_TOOLS SVC_FFMPEG
}

# Prompt native desktop apps, pre-checking already installed ones.
setup_desktop_apps() {
    APP_CODIUM="no"
    APP_FLATSEAL="no"

    local -a ids=("flatseal")
    local -a labels=("Flatseal      - Flatpak Permissions Manager")
    local -a states=(0)
    if rpm -q flatseal >/dev/null 2>&1; then states[0]=1; fi

    local title="Fedora Native Desktop Apps"
    if [ "${VSCODIUM:-no}" = "yes" ]; then
        ids+=("codium")
        labels+=("VSCodium      - Open-source VS Code")
        if rpm -q codium >/dev/null 2>&1; then states+=(1); else states+=(0); fi
    else
        title="Fedora Native Desktop Apps (VSCodium requires vscodium repo)"
    fi

    tui_multi_select "$title" labels states || return 1

    local i
    for ((i = 0; i < ${#ids[@]}; i++)); do
        if [ "${states[$i]}" -eq 1 ]; then
            case "${ids[$i]}" in
                flatseal) APP_FLATSEAL="yes" ;;
                codium)   APP_CODIUM="yes" ;;
            esac
        fi
    done

    export APP_CODIUM APP_FLATSEAL
}

# Prompt Flatpak apps when Flathub is enabled, pre-checking already installed ones.
setup_flatpak_apps() {
    FP_DISCORD="no"
    FP_STEAM="no"
    FP_ZAPZAP="no"
    FP_EXTENSION_MANAGER="no"
    FP_GDM_SETTINGS="no"
    FP_LOUPE="no"
    FP_SHOWTIME="no"
    FP_TEXT_EDITOR="no"
    FP_CALCULATOR="no"
    FP_PAPERS="no"
    FP_LIBREWOLF="no"

    if [ "${FLATHUB:-no}" = "yes" ]; then
        local installed_flatpaks=""
        if command -v flatpak >/dev/null 2>&1; then
            installed_flatpaks="$(flatpak list --system --app --columns=application 2>/dev/null || true)"
        fi

        local -a ids=(
            "com.discordapp.Discord"
            "com.valvesoftware.Steam"
            "com.rtosta.zapzap"
            "com.mattjakeman.ExtensionManager"
            "io.github.realmazharhussain.GdmSettings"
            "org.gnome.Loupe"
            "org.gnome.Showtime"
            "org.gnome.TextEditor"
            "org.gnome.Calculator"
            "org.gnome.Papers"
            "io.gitlab.librewolf-community"
        )
        local -a labels=(
            "Discord            - Voice & Text Chat"
            "Steam              - Valve Gaming Platform"
            "ZapZap             - WhatsApp Desktop Client"
            "Extension Manager  - GNOME Extensions Manager"
            "GDM Settings       - GNOME Login Screen Customizer"
            "Loupe              - GNOME Image Viewer"
            "Showtime           - GNOME Video Player"
            "Text Editor        - GNOME Text Editor"
            "Calculator         - GNOME Calculator"
            "Papers             - GNOME Document Viewer (PDF)"
            "LibreWolf          - Privacy Browser"
        )
        local -a states=(0 0 0 0 0 0 0 0 0 0 0)
        local i
        for ((i = 0; i < ${#ids[@]}; i++)); do
            if grep -Fxq "${ids[$i]}" <<< "$installed_flatpaks"; then
                states[$i]=1
            fi
        done

        tui_multi_select "Flatpak Apps (Flathub)" labels states || return 1

        if [ "${states[0]}" -eq 1 ]; then FP_DISCORD="yes"; fi
        if [ "${states[1]}" -eq 1 ]; then FP_STEAM="yes"; fi
        if [ "${states[2]}" -eq 1 ]; then FP_ZAPZAP="yes"; fi
        if [ "${states[3]}" -eq 1 ]; then FP_EXTENSION_MANAGER="yes"; fi
        if [ "${states[4]}" -eq 1 ]; then FP_GDM_SETTINGS="yes"; fi
        if [ "${states[5]}" -eq 1 ]; then FP_LOUPE="yes"; fi
        if [ "${states[6]}" -eq 1 ]; then FP_SHOWTIME="yes"; fi
        if [ "${states[7]}" -eq 1 ]; then FP_TEXT_EDITOR="yes"; fi
        if [ "${states[8]}" -eq 1 ]; then FP_CALCULATOR="yes"; fi
        if [ "${states[9]}" -eq 1 ]; then FP_PAPERS="yes"; fi
        if [ "${states[10]}" -eq 1 ]; then FP_LIBREWOLF="yes"; fi
    fi

    export FP_DISCORD FP_STEAM FP_ZAPZAP FP_EXTENSION_MANAGER FP_GDM_SETTINGS FP_LOUPE FP_SHOWTIME FP_TEXT_EDITOR FP_CALCULATOR FP_PAPERS FP_LIBREWOLF
}

# Join array elements with ", ".
_join_comma() {
    local out="" item
    for item in "$@"; do
        out="${out:+${out}, }${item}"
    done
    printf '%s' "$out"
}

# Display a concise summary of chosen options and ask for final confirmation.
confirm_setup() {
    local -a repos=() sys_items=() svc_items=() app_items=() fp_items=() disabling=()

    [ "$RPMFUSION_FREE" = "yes" ]    && repos+=("RPM Fusion Free")
    [ "$RPMFUSION_NONFREE" = "yes" ] && repos+=("RPM Fusion Nonfree")
    [ "$VSCODIUM" = "yes" ]          && repos+=("VSCodium")
    [ "$FLATHUB" = "yes" ]           && repos+=("Flathub")

    local gpu_desc="Skip"
    case "$GPU_DRIVER" in
        amd)
            if [ "$RPMFUSION_FREE" = "yes" ]; then
                gpu_desc="AMD (Mesa Freeworld VA-API & Vulkan Video)"
            else
                gpu_desc="AMD (Mesa Vulkan & Firmware)"
            fi
            ;;
        nvidia) gpu_desc="NVIDIA (akmod + CUDA + MOK)" ;;
    esac

    local gnome_desc="Skip"
    if [ "$INSTALL_GNOME" = "yes" ]; then
        if [ "$INSTALL_GNOME_CONFIG" = "yes" ]; then
            gnome_desc="Minimal GNOME + Extra Config"
        else
            gnome_desc="Minimal GNOME (default)"
        fi
    fi

    [ "$SYS_CLI" = "yes" ]     && sys_items+=("CLI Stack")
    [ "$SYS_COCKPIT" = "yes" ] && sys_items+=("Cockpit")

    local zram_desc="Skip (keep current/default)"
    if [ "$SYS_ZRAM" = "yes" ]; then
        zram_desc="${ZRAM_SIZE} MB (zstd, prio 150)"
    fi

    [ "$SVC_TUNED" = "yes" ]    && svc_items+=("Tuned + PPD")
    [ "$SVC_FS_TOOLS" = "yes" ] && svc_items+=("FS Tools")
    [ "$SVC_FFMPEG" = "yes" ]   && svc_items+=("FFmpeg")

    [ "$APP_FLATSEAL" = "yes" ] && app_items+=("Flatseal")
    [ "$APP_CODIUM" = "yes" ]   && app_items+=("VSCodium")

    [ "$FP_DISCORD" = "yes" ]           && fp_items+=("Discord")
    [ "$FP_STEAM" = "yes" ]             && fp_items+=("Steam")
    [ "$FP_ZAPZAP" = "yes" ]            && fp_items+=("ZapZap")
    [ "$FP_EXTENSION_MANAGER" = "yes" ] && fp_items+=("Ext Manager")
    [ "$FP_GDM_SETTINGS" = "yes" ]      && fp_items+=("GDM Settings")
    [ "$FP_LOUPE" = "yes" ]             && fp_items+=("Loupe")
    [ "$FP_SHOWTIME" = "yes" ]          && fp_items+=("Showtime")
    [ "$FP_TEXT_EDITOR" = "yes" ]       && fp_items+=("Text Editor")
    [ "$FP_CALCULATOR" = "yes" ]        && fp_items+=("Calculator")
    [ "$FP_PAPERS" = "yes" ]            && fp_items+=("Papers")
    [ "$FP_LIBREWOLF" = "yes" ]         && fp_items+=("LibreWolf")

    local repos_desc="None" sys_desc="None" svc_desc="None" app_desc="None" fp_desc="None"
    [ "${#repos[@]}" -gt 0 ]     && repos_desc="$(_join_comma "${repos[@]}")"
    [ "${#sys_items[@]}" -gt 0 ] && sys_desc="$(_join_comma "${sys_items[@]}")"
    [ "${#svc_items[@]}" -gt 0 ] && svc_desc="$(_join_comma "${svc_items[@]}")"
    [ "${#app_items[@]}" -gt 0 ] && app_desc="$(_join_comma "${app_items[@]}")"
    if [ "${#fp_items[@]}" -gt 0 ]; then
        local fp_count="${#fp_items[@]}"
        if [ "$fp_count" -le 4 ]; then
            fp_desc="${fp_count} ($(_join_comma "${fp_items[@]}"))"
        else
            fp_desc="${fp_count} (${fp_items[0]}, ${fp_items[1]}, ${fp_items[2]}, +$((fp_count - 3)) more)"
        fi
    fi

    local enabled_repos=""
    enabled_repos="$(fedora_enabled_repos)"
    if [ "$RPMFUSION_FREE" = "no" ]    && _is_dnf_repo_enabled "rpmfusion-free";    then disabling+=("rpmfusion-free"); fi
    if [ "$RPMFUSION_NONFREE" = "no" ] && _is_dnf_repo_enabled "rpmfusion-nonfree"; then disabling+=("rpmfusion-nonfree"); fi
    if [ "$VSCODIUM" = "no" ]          && _is_dnf_repo_enabled "vscodium";          then disabling+=("vscodium"); fi

    local -a summary=(
        "Repos     : ${repos_desc}"
        "GPU       : ${gpu_desc}"
        "GNOME     : ${gnome_desc}"
        "System    : ${sys_desc}"
        "zRAM      : ${zram_desc}"
        "Services  : ${svc_desc}"
        "Apps      : ${app_desc}"
        "Flatpak   : ${fp_desc}"
    )

    if [ "${#disabling[@]}" -gt 0 ]; then
        summary+=("")
        summary+=("WARNING   : Disabling $(_join_comma "${disabling[@]}") will trigger dnf distro-sync")
    fi

    tui_confirm "Confirm Fedora Setup" summary || return 1
}

# Run all interactive setup prompts in order.
run_setup() {
    setup_repos        || return 1
    setup_gpu          || return 1
    setup_gnome        || return 1
    setup_system       || return 1
    setup_services     || return 1
    setup_desktop_apps || return 1
    setup_flatpak_apps || return 1
    confirm_setup      || return 1
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    run_setup || exit 1
    printf 'RPMFUSION_FREE=%s\n'       "$RPMFUSION_FREE"
    printf 'RPMFUSION_NONFREE=%s\n'    "$RPMFUSION_NONFREE"
    printf 'VSCODIUM=%s\n'             "$VSCODIUM"
    printf 'FLATHUB=%s\n'              "$FLATHUB"
    printf 'GPU_DRIVER=%s\n'           "$GPU_DRIVER"
    printf 'INSTALL_GNOME=%s\n'        "$INSTALL_GNOME"
    printf 'INSTALL_GNOME_CONFIG=%s\n' "$INSTALL_GNOME_CONFIG"
    printf 'SYS_CLI=%s\n'              "$SYS_CLI"
    printf 'SYS_COCKPIT=%s\n'          "$SYS_COCKPIT"
    printf 'SYS_ZRAM=%s\n'             "$SYS_ZRAM"
    printf 'ZRAM_SIZE=%s\n'            "$ZRAM_SIZE"
    printf 'SVC_TUNED=%s\n'            "$SVC_TUNED"
    printf 'SVC_FS_TOOLS=%s\n'         "$SVC_FS_TOOLS"
    printf 'SVC_FFMPEG=%s\n'           "$SVC_FFMPEG"
    printf 'APP_CODIUM=%s\n'           "$APP_CODIUM"
    printf 'APP_FLATSEAL=%s\n'         "$APP_FLATSEAL"
    printf 'FP_DISCORD=%s\n'           "$FP_DISCORD"
    printf 'FP_STEAM=%s\n'             "$FP_STEAM"
    printf 'FP_ZAPZAP=%s\n'            "$FP_ZAPZAP"
    printf 'FP_EXTENSION_MANAGER=%s\n' "$FP_EXTENSION_MANAGER"
    printf 'FP_GDM_SETTINGS=%s\n'      "$FP_GDM_SETTINGS"
    printf 'FP_LOUPE=%s\n'             "$FP_LOUPE"
    printf 'FP_SHOWTIME=%s\n'          "$FP_SHOWTIME"
    printf 'FP_TEXT_EDITOR=%s\n'       "$FP_TEXT_EDITOR"
    printf 'FP_CALCULATOR=%s\n'        "$FP_CALCULATOR"
    printf 'FP_PAPERS=%s\n'            "$FP_PAPERS"
    printf 'FP_LIBREWOLF=%s\n'         "$FP_LIBREWOLF"
else
    run_setup || return 1
fi
