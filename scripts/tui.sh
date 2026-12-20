#!/usr/bin/env bash

# Pure-Bash multi-select menu (no external dependencies).
# Usage: tui_multi_select "Title" labels_array states_array
#   labels_array: array of display strings
#   states_array: array of 0/1 flags (updated in place only on confirm)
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
        local _tui_cursor=0
        local _tui_cancel=0
        local _tui_mark _tui_key _tui_s1 _tui_s2

        printf '\e[?1049h\e[?25l'
        trap 'printf "\e[?25h\e[?1049l"; trap - INT TERM; return 130' INT TERM

        while true; do
            printf '\e[H'
            printf '  %s\e[K\n' "$_tui_title"
            printf '  %s\e[K\n\e[K\n' "------------------------------------------------------------"

            for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
                if [ "${_tui_sel[_tui_i]}" -eq 1 ]; then
                    _tui_mark="[x]"
                else
                    _tui_mark="[ ]"
                fi

                if [ "$_tui_i" -eq "$_tui_cursor" ]; then
                    printf '  \e[7m> %s %s\e[0m\e[K\n' "$_tui_mark" "${_tui_labels[_tui_i]}"
                else
                    printf '    %s %s\e[K\n' "$_tui_mark" "${_tui_labels[_tui_i]}"
                fi
            done

            printf '\e[K\n  [Up/Down/j/k] Move  [Space] Toggle  [a] All  [n] None\e[K\n'
            printf '  [Enter] Confirm     [q/Esc] Cancel\e[K\e[J'

            if ! IFS= read -rsn1 _tui_key; then
                _tui_cancel=1
                break
            fi

            case "$_tui_key" in
                "")
                    break
                    ;;
                " ")
                    if [ "${_tui_sel[_tui_cursor]}" -eq 1 ]; then
                        _tui_sel[_tui_cursor]=0
                    else
                        _tui_sel[_tui_cursor]=1
                    fi
                    ;;
                k|K)
                    _tui_cursor=$(( (_tui_cursor - 1 + _tui_count) % _tui_count ))
                    ;;
                j|J)
                    _tui_cursor=$(( (_tui_cursor + 1) % _tui_count ))
                    ;;
                a|A)
                    for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do _tui_sel[_tui_i]=1; done
                    ;;
                n|N)
                    for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do _tui_sel[_tui_i]=0; done
                    ;;
                q|Q)
                    _tui_cancel=1
                    break
                    ;;
                $'\e')
                    _tui_s1=""
                    _tui_s2=""
                    IFS= read -rsn1 -t 0.05 _tui_s1 || true
                    if [ -z "$_tui_s1" ]; then
                        _tui_cancel=1
                        break
                    fi
                    if [ "$_tui_s1" = "[" ] || [ "$_tui_s1" = "O" ]; then
                        IFS= read -rsn1 -t 0.05 _tui_s2 || true
                        case "$_tui_s2" in
                            A) _tui_cursor=$(( (_tui_cursor - 1 + _tui_count) % _tui_count )) ;;
                            B) _tui_cursor=$(( (_tui_cursor + 1) % _tui_count )) ;;
                        esac
                    fi
                    ;;
            esac
        done

        trap - INT TERM
        printf '\e[?25h\e[?1049l'

        [ "$_tui_cancel" -eq 0 ] || return 1
    else
        local _tui_input _tui_tok _tui_idx
        while true; do
            printf '\n%s\n' "$_tui_title"
            for ((_tui_i = 0; _tui_i < _tui_count; _tui_i++)); do
                if [ "${_tui_sel[_tui_i]}" -eq 1 ]; then
                    _tui_mark="[x]"
                else
                    _tui_mark="[ ]"
                fi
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
                            if [ "${_tui_sel[_tui_idx]}" -eq 1 ]; then
                                _tui_sel[_tui_idx]=0
                            else
                                _tui_sel[_tui_idx]=1
                            fi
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
