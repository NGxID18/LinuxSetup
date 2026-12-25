#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="${ROOT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
wallpapers_url="https://github.com/NGxID18/LinuxSetup/archive/refs/heads/assets.tar.gz"
dconf_settings="$ROOT_DIR/config/de/gnome/settings.dconf"

for req_cmd in curl tar unzip glib-compile-schemas dconf; do
    if ! command -v "$req_cmd" >/dev/null 2>&1; then
        echo "ERROR: Required Command Not Found: $req_cmd" >&2
        exit 1
    fi
done

# Escape special XML characters for wallpaper manifest entries.
_xml_escape() {
    local s="$1"
    s="${s//&/\&amp;}"
    s="${s//</\&lt;}"
    s="${s//>/\&gt;}"
    s="${s//\"/\&quot;}"
    s="${s//\'/\&apos;}"
    printf '%s' "$s"
}

tmp_dir=""
tmp_zip=""
trap 'rm -rf "${tmp_dir:-}" "${tmp_zip:-}"' EXIT

wallpapers_ok="no"
echo "==> Downloading Wallpapers From assets Branch & Registering With GNOME..."
wp_dest="/usr/share/backgrounds/Wallpapers"
xml_dir="/usr/share/gnome-background-properties"
xml_file="$xml_dir/linuxsetup-wallpapers.xml"

tmp_dir="$(mktemp -d /tmp/linuxsetup-wallpapers.XXXXXX)"
if curl -fsSL --retry 2 --connect-timeout 10 --max-time 180 "$wallpapers_url" | tar -xz -C "$tmp_dir" --strip-components=1; then
    if [ -d "$tmp_dir/Wallpapers" ]; then
        sudo mkdir -p "$wp_dest" "$xml_dir"
        sudo cp -r "$tmp_dir/Wallpapers/." "$wp_dest/"
        sudo chmod 755 "$wp_dest"
        sudo find "$wp_dest" -type f -exec chmod 644 {} +

        wp_files=()
        for wp in "$wp_dest"/*; do
            [ -f "$wp" ] || continue
            wp_base="$(basename "$wp")"
            case "${wp_base,,}" in
                *.jpg|*.jpeg|*.png|*.webp|*.svg|*.jxl|*.avif) wp_files+=("$wp") ;;
            esac
        done

        if [ "${#wp_files[@]}" -gt 0 ]; then
            {
                echo '<?xml version="1.0" encoding="UTF-8"?>'
                echo '<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">'
                echo '<wallpapers>'
                for wp in "${wp_files[@]}"; do
                    wp_base="$(basename "$wp")"
                    wp_name="$(_xml_escape "${wp_base%.*}")"
                    wp_path="$(_xml_escape "$wp")"
                    echo '  <wallpaper deleted="false">'
                    echo "    <name>${wp_name}</name>"
                    echo "    <filename>${wp_path}</filename>"
                    echo '    <options>zoom</options>'
                    echo '  </wallpaper>'
                done
                echo '</wallpapers>'
            } | sudo tee "$xml_file" > /dev/null
            sudo chmod 644 "$xml_file"
            wallpapers_ok="yes"
        else
            echo "  -> WARNING: No Supported Wallpaper Images Found In assets Archive. Skipping Wallpapers." >&2
        fi
    else
        echo "  -> WARNING: Wallpapers Directory Not Found In assets Archive. Skipping Wallpapers." >&2
    fi
else
    echo "  -> WARNING: Failed To Download Wallpapers From assets Branch. Continuing Without Wallpapers." >&2
fi

rm -rf "$tmp_dir"
tmp_dir=""

echo "==> Installing GNOME Extensions"
shell_ver="$(gnome-shell --version 2>/dev/null | awk '{print $3}' | cut -d. -f1 || true)"
extensions=(
    "blur-my-shell@aunetx"
    "Vitals@CoreCoding.com"
    "appindicatorsupport@rgcjonas.gmail.com"
)
installed_exts=()

sys_ext_dir="/usr/share/gnome-shell/extensions"
sudo mkdir -p "$sys_ext_dir" /usr/share/glib-2.0/schemas
schemas_copied=0

for uuid in "${extensions[@]}"; do
    dl_path=""
    if [ -n "$shell_ver" ]; then
        info_url="https://extensions.gnome.org/extension-info/?uuid=${uuid}&shell_version=${shell_ver}"
        dl_path="$(curl -fsSL --retry 2 --connect-timeout 10 --max-time 30 "$info_url" 2>/dev/null | sed -n 's/.*"download_url":[[:space:]]*"\([^"]*\)".*/\1/p' | sed 's/\\\//\//g' | head -n1 || true)"
    fi

    # Fall back to the latest release when version-specific metadata is not yet listed.
    if [ -z "$dl_path" ]; then
        info_url="https://extensions.gnome.org/extension-info/?uuid=${uuid}"
        dl_path="$(curl -fsSL --retry 2 --connect-timeout 10 --max-time 30 "$info_url" 2>/dev/null | sed -n 's/.*"download_url":[[:space:]]*"\([^"]*\)".*/\1/p' | sed 's/\\\//\//g' | head -n1 || true)"
    fi

    if [ -z "$dl_path" ]; then
        echo "  -> WARNING: Could Not Resolve Download URL For Extension: $uuid" >&2
        continue
    fi

    case "$dl_path" in
        http://*|https://*) ext_dl_url="$dl_path" ;;
        /*)                 ext_dl_url="https://extensions.gnome.org${dl_path}" ;;
        *)                  ext_dl_url="https://extensions.gnome.org/${dl_path}" ;;
    esac

    echo "  -> Downloading Extension: $uuid..."
    tmp_zip="$(mktemp "/tmp/${uuid}.XXXXXX.zip")"
    if ! curl -fsSL --retry 2 --connect-timeout 10 --max-time 60 "$ext_dl_url" -o "$tmp_zip"; then
        echo "  -> WARNING: Failed To Download Extension: $uuid. Skipping." >&2
        rm -f "$tmp_zip"
        tmp_zip=""
        continue
    fi

    target_dir="$sys_ext_dir/$uuid"
    sudo rm -rf "$target_dir"
    sudo mkdir -p "$target_dir"
    if ! sudo unzip -qo "$tmp_zip" -d "$target_dir"; then
        echo "  -> WARNING: Failed To Extract Extension: $uuid. Skipping." >&2
        sudo rm -rf "$target_dir"
        rm -f "$tmp_zip"
        tmp_zip=""
        continue
    fi
    rm -f "$tmp_zip"
    tmp_zip=""

    # Normalize permissions before compgen runs as the normal user.
    sudo chmod 755 "$target_dir"
    sudo find "$target_dir" -type d -exec chmod 755 {} +
    sudo find "$target_dir" -type f -exec chmod 644 {} +

    if compgen -G "$target_dir/schemas/*.gschema.xml" >/dev/null; then
        sudo glib-compile-schemas "$target_dir/schemas"
        sudo install -m 644 "$target_dir"/schemas/*.gschema.xml /usr/share/glib-2.0/schemas/
        schemas_copied=1
    elif [ -d "$target_dir/schemas" ]; then
        sudo glib-compile-schemas "$target_dir/schemas"
    fi

    installed_exts+=("$uuid")
done

if [ "$schemas_copied" -eq 1 ]; then
    sudo glib-compile-schemas /usr/share/glib-2.0/schemas/
fi

# Configure system-wide dconf defaults for installed extensions, wallpaper, and extension settings.
dconf_changed=0
if [ "${#installed_exts[@]}" -gt 0 ]; then
    ext_list=""
    for uuid in "${installed_exts[@]}"; do
        ext_list="${ext_list:+${ext_list}, }'${uuid}'"
    done

    sudo mkdir -p /etc/dconf/db/local.d
    sudo tee /etc/dconf/db/local.d/00-extensions > /dev/null <<EOF
[org/gnome/shell]
disable-user-extensions=false
disable-extension-version-validation=true
enabled-extensions=[${ext_list}]
EOF
    sudo chmod 644 /etc/dconf/db/local.d/00-extensions
    dconf_changed=1
fi

if [ -f "$dconf_settings" ]; then
    echo "==> Applying GNOME Wallpaper & Extension Settings..."
    sudo mkdir -p /etc/dconf/db/local.d

    apply_wallpaper_dconf="no"
    if [ "$wallpapers_ok" = "yes" ]; then
        wp_target="$(awk -F= '
            /^\[org\/gnome\/desktop\/background\]/ { in_bg = 1; next }
            /^\[/ { in_bg = 0 }
            in_bg && $1 ~ /^picture-uri[[:space:]]*$/ {
                val = substr($0, index($0, "=") + 1)
                gsub(/^[[:space:]]*'\''|'\''[[:space:]]*$/, "", val)
                sub(/^file:\/\//, "", val)
                print val
                exit
            }
        ' "$dconf_settings")"
        if [ -n "$wp_target" ] && [ -f "$wp_target" ]; then
            apply_wallpaper_dconf="yes"
        else
            echo "  -> WARNING: Configured Wallpaper File Missing (${wp_target:-unset}). Skipping Wallpaper dconf." >&2
        fi
    fi

    if [ "$apply_wallpaper_dconf" = "yes" ]; then
        sudo cp "$dconf_settings" /etc/dconf/db/local.d/01-settings
    else
        # Avoid pointing GNOME at missing wallpaper files when the assets download failed.
        awk '
            /^\[/ {
                skip = ($0 == "[org/gnome/desktop/background]" || $0 == "[org/gnome/desktop/screensaver]")
            }
            !skip { print }
        ' "$dconf_settings" | sudo tee /etc/dconf/db/local.d/01-settings > /dev/null
    fi
    sudo chmod 644 /etc/dconf/db/local.d/01-settings
    dconf_changed=1
fi

if [ "$dconf_changed" -eq 1 ]; then
    sudo mkdir -p /etc/dconf/profile
    if [ ! -f /etc/dconf/profile/user ]; then
        sudo tee /etc/dconf/profile/user > /dev/null <<'EOF'
user-db:user
system-db:local
EOF
        sudo chmod 644 /etc/dconf/profile/user
    else
        existing_profile="$(cat /etc/dconf/profile/user)"
        if ! grep -qxF "user-db:user" <<< "$existing_profile" \
            || ! grep -qxF "system-db:local" <<< "$existing_profile"; then
            {
                echo "user-db:user"
                echo "system-db:local"
                while IFS= read -r line; do
                    [ -n "$line" ] || continue
                    if [ "$line" != "user-db:user" ] && [ "$line" != "system-db:local" ]; then
                        printf '%s\n' "$line"
                    fi
                done <<< "$existing_profile"
            } | sudo tee /etc/dconf/profile/user > /dev/null
            sudo chmod 644 /etc/dconf/profile/user
        fi
    fi
    sudo dconf update
fi
