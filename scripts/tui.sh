#!/usr/bin/env bash

# Read one keypress into _TUI_KEY (handles arrows, Space, Enter, Esc, EOF).
_tui_read_key() {
    local _k _s1 _s2 _s3
    _TUI_KEY=""
    if ! IFS= read -rsn1 _k; then
        _TUI_KEY="EOF"
        return 0
    fi

    case "$_k" in
        "")     _TUI_KEY="ENTER" ;;
        " ")    _TUI_KEY="SPACE" ;;
        $'\x04') _TUI_KEY="EOF" ;;
        $'\e')
            _s1=""
            _s2=""
            IFS= read -rsn1 -t 0.1 _s1 || true
            if [ -z "$_s1" ]; then
                _TUI_KEY="ESC"
            elif [ "$_s1" = "[" ] || [ "$_s1" = "O" ]; then
                IFS= read -rsn1 -t 0.1 _s2 || true
                case "$_s2" in
                    A) _TUI_KEY="UP" ;;
                    B) _TUI_KEY="DOWN" ;;
                    *)
                        # Drain remaining ECMA-48 CSI parameter/intermediate bytes and final byte
                        # so keys like Ctrl+Up (\e[1;5A) or PageUp (\e[5~) never leak trailing chars.
                        if [ "$_s1" = "[" ] && [[ "$_s2" == [0-9\;:\<\=\>?] ]]; then
                            while IFS= read -rsn1 -t 0.05 _s3; do
                                case "$_s3" in
                                    [\ -?]) continue ;;
                                    *) break ;;
                                esac
                            done
                        fi
                        _TUI_KEY="OTHER"
                        ;;
                esac
            else
                _TUI_KEY="OTHER"
            fi
            ;;
        *) _TUI_KEY="$_k" ;;
    esac
}

# Pure-Bash multi-select menu (no external dependencies).
# Usage: tui_multi_select "Title" labels_array states_array
# Returns 0 on confirm, 1 on cancel/EOF.
tui_multi_select() {
    local _tui_title="$1"
    local -n _tui_labels="$2"
    local -n _tui_states="$3"

    local _tui_count="${#_tui_labels[@]}"
    [ "$_tui_count" -gt 0 ] || return 0

    local -a _tui_sel=()
    local _tui_i
    for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
        _tui_sel[_tui_i]="${_tui_states[_tui_i]:-0}"
    done

    if [ -t 0 ] && [ -t 1 ]; then
        local _tui_cursor=0 _tui_cancel=0 _tui_mark _tui_prev_int _tui_prev_term
        _tui_prev_int="$(trap -p INT)"
        _tui_prev_term="$(trap -p TERM)"

        printf '\e[?1049h\e[?25l'
        trap 'printf "\e[?25h\e[?1049l"; trap - INT TERM; exit 130' INT
        trap 'printf "\e[?25h\e[?1049l"; trap - INT TERM; exit 143' TERM

        while true; do
            printf '\e[H'
            printf '  %s\e[K\n' "$_tui_title"
            printf '  %s\e[K\n\e[K\n' "------------------------------------------------------------"

            for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
                if [ "${_tui_sel[_tui_i]}" -eq 1 ]; then _tui_mark="[x]"; else _tui_mark="[ ]"; fi
                if [ "$_tui_i" -eq "$_tui_cursor" ]; then
                    printf '  \e[7m> %s %s\e[0m\e[K\n' "$_tui_mark" "${_tui_labels[_tui_i]}"
                else
                    printf '    %s %s\e[K\n' "$_tui_mark" "${_tui_labels[_tui_i]}"
                fi
            done

            printf '\e[K\n  [Up/Down/j/k] Move  [Space] Toggle  [a] All  [n] None\e[K\n'
            printf '  [Enter] Confirm     [q/Esc] Cancel\e[K\e[J'

            _tui_read_key
            case "$_TUI_KEY" in
                ENTER)      break ;;
                SPACE)      if [ "${_tui_sel[_tui_cursor]}" -eq 1 ]; then _tui_sel[_tui_cursor]=0; else _tui_sel[_tui_cursor]=1; fi ;;
                UP|k|K)     _tui_cursor=$(( (_tui_cursor - 1 + _tui_count) % _tui_count )) ;;
                DOWN|j|J)   _tui_cursor=$(( (_tui_cursor + 1) % _tui_count )) ;;
                a|A)        for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do _tui_sel[_tui_i]=1; done ;;
                n|N)        for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do _tui_sel[_tui_i]=0; done ;;
                q|Q|ESC|EOF) _tui_cancel=1; break ;;
            esac
        done

        if [ -n "$_tui_prev_int" ]; then eval "$_tui_prev_int"; else trap - INT; fi
        if [ -n "$_tui_prev_term" ]; then eval "$_tui_prev_term"; else trap - TERM; fi
        printf '\e[?25h\e[?1049l'
        [ "$_tui_cancel" -eq 0 ] || return 1
    else
        local _tui_mark _tui_input _tui_tok _tui_idx
        while true; do
            printf '\n%s\n' "$_tui_title"
            for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
                if [ "${_tui_sel[_tui_i]}" -eq 1 ]; then _tui_mark="[x]"; else _tui_mark="[ ]"; fi
                printf '  %d) %s %s\n' "$((_tui_i + 1))" "$_tui_mark" "${_tui_labels[_tui_i]}"
            done

            if ! read -rp "Toggle number(s) (or Enter to confirm, q to cancel): " _tui_input; then
                return 1
            fi

            case "${_tui_input,,}" in
                "") break ;;
                q)  return 1 ;;
                a)  for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do _tui_sel[_tui_i]=1; done ;;
                n)  for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do _tui_sel[_tui_i]=0; done ;;
                *)
                    for _tui_tok in ${_tui_input//,/ }; do
                        if [[ "$_tui_tok" =~ ^[0-9]+$ ]] && [ "$_tui_tok" -ge 1 ] && [ "$_tui_tok" -le "$_tui_count" ]; then
                            _tui_idx=$((_tui_tok - 1))
                            if [ "${_tui_sel[_tui_idx]}" -eq 1 ]; then _tui_sel[_tui_idx]=0; else _tui_sel[_tui_idx]=1; fi
                        else
                            printf '  Invalid selection: %s\n' "$_tui_tok"
                        fi
                    done
                    ;;
            esac
        done
    fi

    _tui_states=("${_tui_sel[@]}")
    return 0
}

# Pure-Bash single-select menu (no external dependencies).
# Usage: tui_select "Title" labels_array selected_index_var
# Returns 0 on confirm, 1 on cancel/EOF.
tui_select() {
    local _tui_title="$1"
    local -n _tui_labels="$2"
    local -n _tui_out="$3"

    local _tui_count="${#_tui_labels[@]}"
    [ "$_tui_count" -gt 0 ] || return 0

    local _tui_cursor="${_tui_out:-0}"
    if [ "$_tui_cursor" -lt 0 ] || [ "$_tui_cursor" -ge "$_tui_count" ]; then
        _tui_cursor=0
    fi

    if [ -t 0 ] && [ -t 1 ]; then
        local _tui_cancel=0 _tui_i _tui_prev_int _tui_prev_term
        _tui_prev_int="$(trap -p INT)"
        _tui_prev_term="$(trap -p TERM)"

        printf '\e[?1049h\e[?25l'
        trap 'printf "\e[?25h\e[?1049l"; trap - INT TERM; exit 130' INT
        trap 'printf "\e[?25h\e[?1049l"; trap - INT TERM; exit 143' TERM

        while true; do
            printf '\e[H'
            printf '  %s\e[K\n' "$_tui_title"
            printf '  %s\e[K\n\e[K\n' "------------------------------------------------------------"

            for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
                if [ "$_tui_i" -eq "$_tui_cursor" ]; then
                    printf '  \e[7m> (*) %s\e[0m\e[K\n' "${_tui_labels[_tui_i]}"
                else
                    printf '    ( ) %s\e[K\n' "${_tui_labels[_tui_i]}"
                fi
            done

            printf '\e[K\n  [Up/Down/j/k] Move  [Enter] Confirm  [q/Esc] Cancel\e[K\e[J'

            _tui_read_key
            case "$_TUI_KEY" in
                ENTER)       break ;;
                UP|k|K)      _tui_cursor=$(( (_tui_cursor - 1 + _tui_count) % _tui_count )) ;;
                DOWN|j|J)    _tui_cursor=$(( (_tui_cursor + 1) % _tui_count )) ;;
                q|Q|ESC|EOF) _tui_cancel=1; break ;;
            esac
        done

        if [ -n "$_tui_prev_int" ]; then eval "$_tui_prev_int"; else trap - INT; fi
        if [ -n "$_tui_prev_term" ]; then eval "$_tui_prev_term"; else trap - TERM; fi
        printf '\e[?25h\e[?1049l'
        [ "$_tui_cancel" -eq 0 ] || return 1
    else
        local _tui_i _tui_input
        while true; do
            printf '\n%s\n' "$_tui_title"
            for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
                if [ "$_tui_i" -eq "$_tui_cursor" ]; then
                    printf '  %d) (*) %s\n' "$((_tui_i + 1))" "${_tui_labels[_tui_i]}"
                else
                    printf '  %d) ( ) %s\n' "$((_tui_i + 1))" "${_tui_labels[_tui_i]}"
                fi
            done

            if ! read -rp "Select number (Enter for current, q to cancel): " _tui_input; then
                return 1
            fi

            case "${_tui_input,,}" in
                "") break ;;
                q)  return 1 ;;
                *)
                    if [[ "$_tui_input" =~ ^[0-9]+$ ]] && [ "$_tui_input" -ge 1 ] && [ "$_tui_input" -le "$_tui_count" ]; then
                        _tui_cursor=$((_tui_input - 1))
                        break
                    else
                        printf '  Invalid selection: %s\n' "$_tui_input"
                    fi
                    ;;
            esac
        done
    fi

    _tui_out="$_tui_cursor"
    return 0
}

# Pure-Bash confirmation screen (no external dependencies).
# Usage: tui_confirm "Title" lines_array
# Returns 0 on proceed, 1 on cancel/EOF.
tui_confirm() {
    local _tui_title="$1"
    local -n _tui_lines="$2"
    local _tui_count="${#_tui_lines[@]}" _tui_i

    if [ -t 0 ] && [ -t 1 ]; then
        local _tui_cancel=0 _tui_prev_int _tui_prev_term
        _tui_prev_int="$(trap -p INT)"
        _tui_prev_term="$(trap -p TERM)"

        printf '\e[?1049h\e[?25l'
        trap 'printf "\e[?25h\e[?1049l"; trap - INT TERM; exit 130' INT
        trap 'printf "\e[?25h\e[?1049l"; trap - INT TERM; exit 143' TERM

        printf '\e[H'
        printf '  %s\e[K\n' "$_tui_title"
        printf '  %s\e[K\n\e[K\n' "------------------------------------------------------------"

        for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
            printf '  %s\e[K\n' "${_tui_lines[_tui_i]}"
        done

        printf '\e[K\n  [Enter/y] Proceed    [n/q/Esc] Cancel\e[K\e[J'

        while true; do
            _tui_read_key
            case "$_TUI_KEY" in
                ENTER|y|Y)       break ;;
                n|N|q|Q|ESC|EOF) _tui_cancel=1; break ;;
            esac
        done

        if [ -n "$_tui_prev_int" ]; then eval "$_tui_prev_int"; else trap - INT; fi
        if [ -n "$_tui_prev_term" ]; then eval "$_tui_prev_term"; else trap - TERM; fi
        printf '\e[?25h\e[?1049l'
        [ "$_tui_cancel" -eq 0 ] || return 1
    else
        local _tui_input
        printf '\n%s\n' "$_tui_title"
        printf '%s\n' "------------------------------------------------------------"
        for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
            printf '  %s\n' "${_tui_lines[_tui_i]}"
        done
        while true; do
            if ! read -rp "Proceed? [Y/n]: " _tui_input; then
                return 1
            fi
            case "${_tui_input,,}" in
                ""|y|yes) return 0 ;;
                n|no|q)   return 1 ;;
                *)        printf '  Invalid selection: %s\n' "$_tui_input" ;;
            esac
        done
    fi

    return 0
}
