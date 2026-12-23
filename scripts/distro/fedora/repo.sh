#!/usr/bin/env bash

# Parse enabled repo IDs from repo files and dnf5 override directories.
_fedora_enabled_repos_from_files() {
    local -a base_files=() override_files=()
    local -A override_map=()
    local f base
    for f in /usr/share/dnf5/repos.d/*.repo /etc/distro.repos.d/*.repo /etc/yum.repos.d/*.repo; do
        [ -r "$f" ] && base_files+=("$f")
    done
    [ "${#base_files[@]}" -gt 0 ] || return 0

    # Per dnf5-config-manager(8), /etc/dnf/repos.override.d masks same-named files in /usr/share/dnf5/repos.override.d.
    for f in /usr/share/dnf5/repos.override.d/*.repo; do
        [ -r "$f" ] || continue
        base="$(basename "$f")"
        override_map["$base"]="$f"
    done
    for f in /etc/dnf/repos.override.d/*.repo; do
        [ -r "$f" ] || continue
        base="$(basename "$f")"
        override_map["$base"]="$f"
    done

    if [ "${#override_map[@]}" -gt 0 ]; then
        while IFS= read -r base; do
            [ -n "$base" ] && override_files+=("${override_map[$base]}")
        done < <(printf '%s\n' "${!override_map[@]}" | LC_ALL=C sort)
    fi

    awk -v base_count="${#base_files[@]}" '
        FNR == 1 {
            file_idx++
            is_override = (file_idx > base_count)
            id = ""
        }
        {
            sub(/[[:space:]]*([#;].*)?$/, "")
            sub(/^[[:space:]]+/, "")
            sub(/[[:space:]]+$/, "")
        }
        /^$/ { next }
        /^\[[^]]+\]$/ {
            id = substr($0, 2, length($0) - 2)
            sub(/^[[:space:]]+/, "", id)
            sub(/[[:space:]]+$/, "", id)
            if (id != "" && id != "main") {
                if (!is_override) {
                    seen[id] = 1
                    if (!(id in enabled)) enabled[id] = 1
                }
            } else {
                id = ""
            }
            next
        }
        id != "" && $0 ~ /^enabled[[:space:]]*=/ {
            val = $0
            sub(/^enabled[[:space:]]*=[[:space:]]*/, "", val)
            val = tolower(val)
            if (!is_override || (id in seen)) {
                if (val == "0" || val == "false" || val == "no") {
                    enabled[id] = 0
                } else if (val == "1" || val == "true" || val == "yes") {
                    enabled[id] = 1
                }
            }
        }
        END {
            for (r in seen) {
                if (enabled[r] == 1) print r
            }
        }
    ' "${base_files[@]}" ${override_files[@]+"${override_files[@]}"} | sort -u
}

# List enabled DNF repo IDs without requiring network access or pre-built cache.
fedora_enabled_repos() {
    local out="" ids=""
    if command -v dnf >/dev/null 2>&1; then
        if out="$(dnf -C repolist --enabled -q 2>/dev/null)" && [ -n "$out" ]; then
            ids="$(awk '$1 == "repo" && $2 == "id" {next} NF {print $1}' <<< "$out")"
            if [ -n "$ids" ]; then
                printf '%s\n' "$ids"
                return 0
            fi
        fi
    fi
    _fedora_enabled_repos_from_files
}

# Return 0 if the given DNF repo ID is currently enabled.
fedora_repo_enabled() {
    grep -Fxq "$1" <<< "$(fedora_enabled_repos)"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    set -euo pipefail

    tmp_gpg=""
    trap 'rm -f "${tmp_gpg:-}"' EXIT

    RPMFUSION_FREE="${RPMFUSION_FREE:-no}"
    RPMFUSION_NONFREE="${RPMFUSION_NONFREE:-no}"
    VSCODIUM="${VSCODIUM:-no}"
    FLATHUB="${FLATHUB:-no}"

    fedora_ver="$(rpm -E %fedora)"

    # Check if a repo section ID is already defined in any base .repo file.
    repo_section_exists() {
        local target="$1" f
        for f in /usr/share/dnf5/repos.d/*.repo /etc/distro.repos.d/*.repo /etc/yum.repos.d/*.repo; do
            [ -r "$f" ] || continue
            if grep -Eq "^[[:space:]]*\\[${target}\\][[:space:]]*$" "$f"; then
                return 0
            fi
        done
        return 1
    }

    echo "==> Syncing Fedora ${fedora_ver} Repositories..."

    # Step A: Install missing RPM Fusion release packages.
    repo_rpms=()
    if [ "$RPMFUSION_FREE" = "yes" ] && ! rpm -q rpmfusion-free-release >/dev/null 2>&1; then
        repo_rpms+=("https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${fedora_ver}.noarch.rpm")
    fi
    if [ "$RPMFUSION_NONFREE" = "yes" ] && ! rpm -q rpmfusion-nonfree-release >/dev/null 2>&1; then
        repo_rpms+=("https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${fedora_ver}.noarch.rpm")
    fi
    if [ "${#repo_rpms[@]}" -gt 0 ]; then
        sudo dnf install -y "${repo_rpms[@]}"
    fi

    # Step B: Add VSCodium repository if not already defined.
    if [ "$VSCODIUM" = "yes" ] && ! repo_section_exists "vscodium"; then
        echo "==> Adding VSCodium Repository..."
        command -v curl >/dev/null 2>&1 || sudo dnf install -y curl
        tmp_gpg="$(mktemp /tmp/vscodium-gpg.XXXXXX.asc)"
        curl -fsSL --retry 2 --connect-timeout 10 --max-time 30 \
            https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg -o "$tmp_gpg"
        sudo rpmkeys --import "$tmp_gpg"
        rm -f "$tmp_gpg"
        tmp_gpg=""
        sudo tee /etc/yum.repos.d/vscodium.repo > /dev/null <<'EOF'
[vscodium]
name=VSCodium
baseurl=https://download.vscodium.com/rpms/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg
metadata_expire=1h
EOF
        sudo chmod 644 /etc/yum.repos.d/vscodium.repo
    fi

    # Step C: Refresh enabled repo list so stale overrides in repos.override.d are corrected.
    enabled_repos="$(fedora_enabled_repos)"
    repo_is_enabled() {
        grep -Fxq "$1" <<< "$enabled_repos"
    }

    dnf_opts=()
    repos_disabled=0
    sync_repo_state() {
        local id="$1" want="$2"
        if [ "$want" = "yes" ]; then
            if ! repo_is_enabled "$id"; then
                dnf_opts+=("${id}.enabled=1")
            fi
        elif repo_is_enabled "$id"; then
            dnf_opts+=("${id}.enabled=0")
            repos_disabled=1
        fi
    }

    sync_repo_state "rpmfusion-free"            "$RPMFUSION_FREE"
    sync_repo_state "rpmfusion-free-updates"    "$RPMFUSION_FREE"
    sync_repo_state "rpmfusion-nonfree"         "$RPMFUSION_NONFREE"
    sync_repo_state "rpmfusion-nonfree-updates" "$RPMFUSION_NONFREE"
    sync_repo_state "vscodium"                  "$VSCODIUM"

    # Step D: Apply enable/disable overrides.
    if [ "${#dnf_opts[@]}" -gt 0 ]; then
        rpm -q dnf5-plugins >/dev/null 2>&1 || sudo dnf install -y dnf5-plugins
        sudo dnf config-manager setopt --create-missing-dir "${dnf_opts[@]}"
    fi

    if [ "$repos_disabled" -eq 1 ]; then
        echo "==> Repositories Disabled; Running dnf distro-sync..."
        sudo dnf distro-sync --refresh -y
    else
        echo "==> Upgrading System Packages..."
        sudo dnf upgrade --refresh -y
    fi

    base_pkgs=(git curl wget unzip tar xz)
    if [ "$FLATHUB" = "yes" ]; then
        base_pkgs+=(flatpak)
    fi

    echo "==> Installing Base Packages..."
    sudo dnf install -y "${base_pkgs[@]}"

    if [ "$FLATHUB" = "yes" ]; then
        echo "==> Enabling Flathub Repository..."
        sudo flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
        sudo flatpak remote-modify --system --enable flathub
    elif command -v flatpak >/dev/null 2>&1; then
        if flatpak remotes --system --columns=name 2>/dev/null | grep -Fx "flathub" >/dev/null; then
            echo "==> Disabling System Flathub Repository..."
            sudo flatpak remote-modify --system --disable flathub
        fi
        if flatpak remotes --user --columns=name 2>/dev/null | grep -Fx "flathub" >/dev/null; then
            echo "==> Disabling User Flathub Repository..."
            flatpak remote-modify --user --disable flathub
        fi
    fi
fi
