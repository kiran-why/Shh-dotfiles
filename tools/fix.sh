# Shhware fix API 1

fix_ids='fastfetch.logo yazi.theme'

fix_recipe() {
    case "$1" in
        fastfetch.logo) fix_part=fastfetch; fix_relative=fastfetch/logos/bloody.txt ;;
        yazi.theme) fix_part=yazi; fix_relative=yazi/theme.toml ;;
        *) return 1 ;;
    esac
}

fix_block() {
    fix_reason=$1
    return 1
}

fix_regular_file() {
    local path="$1" uid="$2" entry
    shh_safe_directory "${path%/*}" "$uid" &&
        [ -f "$path" ] && [ ! -L "$path" ] && [ -r "$path" ] || return 1
    entry=$(stat -c '%u:%a' "$path") || return 1
    [ "${entry%:*}" = "$uid" ] && [ "$((0${entry#*:} & 022))" = 0 ]
}

# Match the raw anchor to the canonical checkout and check confirmed identities.
fix_link_checkout() {
    local LC_ALL=C uid="$1" anchor="$share/lib.sh" checkout identity owner
    shh_safe_directory "$share" "$uid" && [ -L "$anchor" ] &&
        identity=$(stat -c '%d:%i:%u:%a' "$anchor") || return 1
    owner=${identity#*:*:}
    [ "${owner%:*}" = "$uid" ] && [ "${2:-$identity}" = "$identity" ] || return 1
    checkout=$(linked_checkout 2>/dev/null) || return 1
    case "$checkout" in *[[:cntrl:]]*) return 1 ;; /*) ;; *) return 1 ;; esac
    if [ "$from_repo" = 1 ]; then
        [ "$repo" = "$checkout" ] || return 1
    else
        [ "$(readlink -f "$cli_dir/${0##*/}")" = "$checkout/tools/shh" ] || return 1
    fi
    shh_safe_directory "$checkout" "$uid" &&
        fix_regular_file "$checkout/lib/lib.sh" "$uid" &&
        fix_regular_file "$checkout/install.sh" "$uid" &&
        fix_regular_file "$checkout/tools/shh" "$uid" &&
        fix_regular_file "$checkout/lib/link.sh" "$uid" &&
        [ "$(readlink -n "$anchor" && printf .)" = "$checkout/lib/lib.sh." ] &&
        [ "$(stat -c '%d:%i:%u:%a' "$anchor")" = "$identity" ] || return 1
    if [ -n "${3:-}" ]; then
        [ "$(stat -c '%d:%i:%u:%a' "$checkout")" = "$3" ] || return 1
    fi
    printf '%s\n' "$checkout"
}

fix_idle() {
    local lock="$1/.link-lock"
    if [ -n "${fix_lock_identity:-}" ]; then
        [ -d "$lock" ] && [ ! -L "$lock" ] &&
            [ "$(stat -c '%d:%i:%u:%a' "$lock")" = "$fix_lock_identity" ] ||
            { fix_block 'The fix lost its link lock.'; return 1; }
    elif [ -e "$lock" ] || [ -L "$lock" ]; then
        fix_block 'A link operation is active or was interrupted.'
        return 1
    fi
    if [ -e "$1/cli-pending" ] || [ -L "$1/cli-pending" ]; then
        fix_block 'A CLI installation is pending.'
    fi
}

fix_component() {
    local uid="$1" checkout="$2" table="$components_file" row group default config_dir="${shh_config%/*}"
    local snapshot='' table_snapshot parser choice del
    case "$distro" in kiss|artix|void) ;; *) fix_block 'Unsupported distribution.'; return 1 ;; esac

    if [ "$fix_mode" = link ] && [ "$from_repo" = 0 ]; then
        [ -L "$table" ] && [ "$(stat -c '%u' "$table")" = "$uid" ] &&
            [ "$(readlink -n "$table" && printf .)" = "$checkout/components/${distro}_components.txt." ] ||
            { fix_block 'The component table link has an unexpected target.'; return 1; }
        table="$checkout/components/${distro}_components.txt"
    fi

    parser='
            $1 == part {
                count++
                if (NF != 6 || $0 ~ /[[:cntrl:]]/) exit 1
                n = split($3, paths, /[[:space:]]+/)
                for (i = 1; i <= n; i++)
                    if (src == paths[i] || index(src, paths[i] "/") == 1) enabled = 1
                print $5 "|" $6
            }
            END { if (count != 1 || !enabled) exit 1 }'
    fix_regular_file "$table" "$uid" ||
        { fix_block 'The component table is invalid or unavailable.'; return 1; }
    del=$(printf '\177')
    if [ "$fix_apply_plan" = 1 ]; then
        fix_table_identity=$(stat -c '%d:%i:%u:%a' "$table") &&
            table_snapshot=$(diagnostic_read "$table" tr '\000' '\177' && printf .) &&
            fix_regular_file "$table" "$uid" &&
            [ "$(stat -c '%d:%i:%u:%a' "$table")" = "$fix_table_identity" ] ||
            { fix_block 'The component table changed or is unavailable.'; return 1; }
        case "$table_snapshot" in
            *"$del"*) fix_block 'The component table is invalid.'; return 1 ;;
        esac
        table_snapshot=${table_snapshot%.}
        fix_table_sum=$(printf '%s' "$table_snapshot" | sha256sum) ||
            { fix_block 'The component table checksum is unavailable.'; return 1; }
        row=$(printf '%s' "$table_snapshot" |
            awk -F '|' -v part="$fix_part" -v src="config/$fix_relative" "$parser") ||
            { fix_block 'The component table is invalid.'; return 1; }
    else
        row=$(diagnostic_read "$table" awk -F '|' -v part="$fix_part" -v src="config/$fix_relative" "$parser") ||
            { fix_block 'The component table is invalid or unavailable.'; return 1; }
    fi
    group=${row%|*}
    default=${row#*|}

    if [ -e "$config_dir" ] || [ -L "$config_dir" ]; then
        [ -x "$config_dir" ] && shh_safe_directory "$config_dir" "$uid" ||
            { fix_block 'The component selection path is unsafe.'; return 1; }
    fi
    if [ -e "$shh_config" ] || [ -L "$shh_config" ]; then
        fix_regular_file "$shh_config" "$uid" ||
            { fix_block 'The component selection is unavailable.'; return 1; }
        if [ "$fix_apply_plan" = 1 ]; then
            fix_selection_identity=$(stat -c '%d:%i:%u:%a' "$shh_config") ||
                { fix_block 'The component selection is unavailable.'; return 1; }
        fi
        snapshot=$(diagnostic_read "$shh_config" tr '\000' '\177' && printf .) ||
            { fix_block 'The component selection is unavailable.'; return 1; }
        snapshot=${snapshot%.}
        case "$snapshot" in
            *"$del"*) fix_block 'The component selection is invalid.'; return 1 ;;
        esac
        if [ "$fix_apply_plan" = 1 ]; then
            fix_regular_file "$shh_config" "$uid" &&
                [ "$(stat -c '%d:%i:%u:%a' "$shh_config")" = "$fix_selection_identity" ] ||
                { fix_block 'The component selection changed.'; return 1; }
        fi
    elif [ "$fix_apply_plan" = 1 ]; then
        fix_selection_identity=missing
    fi

    if [ "$fix_apply_plan" = 1 ]; then
        fix_selection_sum=$(printf '%s' "$snapshot" | sha256sum) ||
            { fix_block 'The component selection checksum is unavailable.'; return 1; }
        choice=$(printf '%s\n' "$snapshot" | shh_config=/proc/self/fd/0 setting shh_tools yes)
        [ "$choice" = yes ] || { fix_block 'Shhware Tools is disabled.'; return 1; }
    fi

    # Read the same checked selection for validation and for 'part_on'.
    case "$fix_part:$group:$default" in
        fastfetch::|fastfetch::yes|fastfetch::no)
            choice=$(printf '%s\n' "$snapshot" | shh_config=/proc/self/fd/0 setting fastfetch "${default:-yes}")
            case "$choice" in yes|no) ;; *) fix_block 'The component selection is invalid.'; return 1 ;; esac ;;
        yazi:files:)
            choice=$(printf '%s\n' "$snapshot" | shh_config=/proc/self/fd/0 setting files broot)
            case "$choice" in yazi|broot) ;; *) fix_block 'The component selection is invalid.'; return 1 ;; esac ;;
        *) fix_block 'The component table is invalid or unavailable.'; return 1 ;;
    esac
    printf '%s\n' "$snapshot" | shh_config=/proc/self/fd/0 part_on "$fix_part" "$group" "$default" ||
        fix_block 'The component is disabled.'
}

fix_plan() {
    local LC_ALL=C uid state="${list%/*}" parent key checkout anchor_key sum rc=0 current_mode
    local diagnostic_records diagnostic_key diagnostic_dst diagnostic_state

    fix_state=unknown fix_mode=unknown fix_action=none fix_reason=
    fix_source=unavailable fix_target=unavailable fix_digest= fix_recorded= fix_actual=
    case "$HOME" in
        *[[:cntrl:]]*) fix_block 'The home path contains control characters.'; return 1 ;;
        /*) fix_target="$HOME/.config/$fix_relative" ;;
        *) fix_block 'The home path is invalid.'; return 1 ;;
    esac
    uid=$(id -u) || { fix_block 'The current user is unavailable.'; return 1; }
    [ -x "$state" ] && fix_regular_file "$list" "$uid" ||
        { fix_block 'The installation manifest is unsafe or unavailable.'; return 1; }
    fix_idle "$state" || return 1
    if [ -L "$share/lib.sh" ]; then current_mode=link; else current_mode=copy; fi
    [ "$current_mode" = "$mode_now" ] ||
        { fix_block 'The installation mode changed.'; return 1; }
    if [ "$fix_apply_plan" = 1 ]; then
        [ "$uid" != 0 ] || { fix_block 'Fix requires an unprivileged user.'; return 1; }
        fix_anchor_identity= fix_checkout_identity=
        fix_manifest_identity=$(stat -c '%d:%i:%u:%a' "$list") ||
            { fix_block 'The installation manifest is unavailable.'; return 1; }
    fi
    diagnostic_manifest || { fix_block 'The installation manifest is invalid or unreadable.'; return 1; }
    if [ "$fix_apply_plan" = 1 ]; then
        fix_regular_file "$list" "$uid" &&
            [ "$(stat -c '%d:%i:%u:%a' "$list")" = "$fix_manifest_identity" ] ||
            { fix_block 'The installation manifest changed.'; return 1; }
        fix_manifest_sum=$(printf '%s\n' "$diagnostic_records" | sha256sum) ||
            { fix_block 'The installation manifest checksum is unavailable.'; return 1; }
    fi

    key=$(printf '%s\n' "$diagnostic_records" |
        SHH_FIX_TARGET="$fix_target" awk -F '\t' '$2 == ENVIRON["SHH_FIX_TARGET"] { print $1; exit }') ||
        { fix_block 'The installation manifest is unreadable.'; return 1; }
    [ -n "$key" ] || { fix_block 'The target has no installation manifest entry.'; return 1; }
    case "$key" in
        /*) fix_mode=link; fix_action='Create missing symbolic link'; fix_recorded=$key ;;
        *) fix_mode=copy; fix_action='Create missing copy' ;;
    esac
    [ "$fix_mode" = "$current_mode" ] ||
        { fix_block 'The recorded mode differs from the current installation.'; return 1; }

    parent=${fix_target%/*}
    [ -x "$parent" ] && [ -w "$parent" ] && shh_safe_directory "$parent" "$uid" ||
        { fix_block 'Unsafe or unavailable target directory.'; return 1; }
    if [ "$fix_apply_plan" = 1 ]; then
        fix_parent_identity=$(stat -c '%d:%i:%u:%a' "$parent") ||
            { fix_block 'The target directory identity is unavailable.'; return 1; }
    fi
    diagnostic_file "$key" "$fix_target" || rc=$?
    fix_state=$diagnostic_state
    if [ -L "$fix_target" ]; then
        fix_actual=$(readlink -n "$fix_target" && printf .) ||
            { fix_block 'The current link target is unavailable.'; return 1; }
        fix_actual=${fix_actual%.}
        case "$fix_actual" in *[[:cntrl:]]*) fix_actual='(contains control characters)' ;; esac
    fi

    case "$fix_mode" in
        link)
            if [ "$fix_apply_plan" = 1 ]; then
                fix_anchor_identity=$(stat -c '%d:%i:%u:%a' "$share/lib.sh") ||
                    { fix_block 'The checkout link identity is unavailable.'; return 1; }
            fi
            checkout=$(fix_link_checkout "$uid" "${fix_anchor_identity:-}") ||
                { fix_block 'The linked checkout is unsafe or unavailable.'; return 1; }
            anchor_key=$(printf '%s\n' "$diagnostic_records" |
                SHH_FIX_ANCHOR="$share/lib.sh" awk -F '\t' '$2 == ENVIRON["SHH_FIX_ANCHOR"] { print $1; exit }') &&
                [ "$anchor_key" = "$checkout/lib/lib.sh" ] ||
                { fix_block 'The checkout link differs from the installation manifest.'; return 1; }
            if [ "$fix_apply_plan" = 1 ]; then
                fix_checkout_identity=$(stat -c '%d:%i:%u:%a' "$checkout") ||
                    { fix_block 'The checkout directory identity is unavailable.'; return 1; }
            fi ;;
        copy)
            if [ "$from_repo" = 1 ]; then checkout=$repo; else checkout="$HOME/Shh-dotfiles"; fi ;;
    esac
    fix_component "$uid" "$checkout" || return 1
    case "$checkout" in
        *[[:cntrl:]]*) fix_block 'The checkout path contains control characters.'; return 1 ;;
        /*) fix_source="$checkout/config/$fix_relative" ;;
        *) fix_block 'The checkout path is invalid.'; return 1 ;;
    esac

    case "$fix_state" in
        dangling) fix_block 'The target is a dangling link and still occupies the name.'; return 1 ;;
        present|mismatch) fix_block 'The target already exists.'; return 1 ;;
        absent) [ "$rc" = 1 ] && [ ! -e "$fix_target" ] && [ ! -L "$fix_target" ] ||
                    { fix_block 'The target state changed during this check.'; return 1; } ;;
        *) fix_block 'The target state is unknown.'; return 1 ;;
    esac

    if [ "$fix_mode" = link ] && [ "$key" != "$fix_source" ]; then
        fix_block 'The recorded link target differs from the linked checkout.'
        return 1
    fi
    [ -f "$checkout/tools/shh" ] && [ -f "$checkout/lib/link.sh" ] &&
        fix_regular_file "$fix_source" "$uid" ||
        { fix_block 'The source is unsafe or unavailable. Use a matching local checkout.'; return 1; }
    if [ "$fix_apply_plan" = 1 ]; then
        fix_source_identity=$(stat -c '%d:%i:%u:%a' "$fix_source") ||
            { fix_block 'The source identity is unavailable.'; return 1; }
    fi
    sum=$(diagnostic_read "$fix_source" sha256sum) ||
        { fix_block 'The source is unsafe or unavailable. Use a matching local checkout.'; return 1; }
    fix_digest=${sum%% *}
    if [ "$fix_mode" = copy ] && [ "$fix_digest" != "$key" ]; then
        fix_block 'The source checksum differs from the installation manifest. Use a matching local checkout.'
        return 1
    fi
    if [ "$fix_apply_plan" = 1 ]; then
        fix_regular_file "$fix_source" "$uid" &&
            [ "$(stat -c '%d:%i:%u:%a' "$fix_source")" = "$fix_source_identity" ] ||
            { fix_block 'The source changed.'; return 1; }
        shh_safe_directory "$parent" "$uid" &&
            [ "$(stat -c '%d:%i:%u:%a' "$parent")" = "$fix_parent_identity" ] &&
            [ ! -e "$fix_target" ] && [ ! -L "$fix_target" ] ||
            { fix_block 'The target directory or target state changed.'; return 1; }
        case "$fix_mode" in
            link)
                [ "$(fix_link_checkout "$uid" "$fix_anchor_identity" "$fix_checkout_identity")" = "$checkout" ] ||
                    { fix_block 'The linked checkout changed.'; return 1; } ;;
            copy)
                [ ! -L "$share/lib.sh" ] ||
                    { fix_block 'The installation mode changed.'; return 1; } ;;
        esac
        fix_uid=$uid
        fix_key=$key
    fi
    fix_idle "$state"
}

fix_view() {
    local view="$1" id="$2" status fix_part fix_relative fix_state fix_action fix_source fix_target
    local fix_mode fix_reason fix_recorded fix_actual fix_digest fix_apply_plan=0 fix_lock_identity=
    local fix_anchor_identity=
    fix_recipe "$id" || return 2
    if fix_plan; then
        status=applicable
    else
        status="blocked - $fix_reason"
        fix_action=none
    fi
    case "$view" in
        hint) if [ "$status" = applicable ]; then printf 'shh fix --check %s\n' "$id"; fi ;;
        list) printf '%s\t%s\n' "$id" "$status" ;;
        menu) printf '%s\t%s (%s) >\n' "$id" "$id" "$status" ;;
        check)
            printf '%s: %s\n' ID "$id" State "$fix_state" Action "$fix_action" \
                Source "$fix_source" Target "$fix_target" Mode "$fix_mode" \
                Risk low Privileges none Recovery 'Manual. No previous content is kept.' || return 1
            if [ -n "$fix_recorded" ]; then printf 'Recorded link target: %s\n' "$fix_recorded" || return 1; fi
            if [ -n "$fix_actual" ]; then printf 'Current link target: %s\n' "$fix_actual" || return 1; fi
            if [ -n "$fix_digest" ]; then printf 'Source SHA-256: %s\n' "$fix_digest" || return 1; fi
            printf 'Applicability: %s\n' "$status" || return 1
            if [ "$status" != applicable ]; then
                printf '%s\n' 'Review with shh diff from a trusted checkout.' || return 1
            fi ;;
    esac
}

fix_catalog() {
    local id
    for id in $fix_ids; do fix_view "$1" "$id" || return 1; done
}

fix_hints() {
    fix_catalog hint
}

fix_menu_lines() {
    printf '%s\n' "available${tab}Available fixes >" "history${tab}History >"
    printf '%s\n' "apply${tab}Apply missing $mode_now >"
    printf '%s\n' ":back${tab}Back"
}

fix_catalog_lines() {
    fix_catalog menu && printf '%s\n' ":back${tab}Back"
}

fix_menu_act() {
    local reply
    case "$1" in
        available) loop 'Available fixes' 'Enter: preview   Esc: back' fix_catalog_lines fix_menu_act; return ;;
        history) fix_history || return 1 ;;
        apply) loop "Apply missing $mode_now" 'Enter: review   Esc: back' fix_apply_lines fix_menu_act; return ;;
        apply:*) fix_apply "${1#apply:}" || : ;;
        *) fix_view check "$1" || return 1 ;;
    esac
    printf 'Press Enter to return. ' >&2
    IFS= read -r reply || :
}

fix_main() {
    local rc=0
    case "$#:${1:-}" in
        0:) command -v fzf >/dev/null || { printf '%s\n' 'Shh Fix requires fzf for the menu.' >&2; return 1; }
            loop 'Shh Fix' 'Enter: open   Esc: back' fix_menu_lines fix_menu_act ;;
        1:--list) fix_catalog list ;;
        1:--history) fix_history ;;
        1:--check) fix_catalog check ;;
        2:--check)
            fix_view check "$2" || rc=$?
            if [ "$rc" = 2 ]; then usage fix >&2; fi
            return "$rc" ;;
        2:--apply) fix_apply "$2" ;;
        *) usage fix >&2; return 2 ;;
    esac
}
