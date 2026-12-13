# Shhware fix-apply API 1

# Only the status filename changes. The intent stays private and immutable.
fix_history_dir() {
    shh_safe_directory "$1" "$2" && [ "$(stat -c %a "$1")" = 700 ] &&
        [ -r "$1" ] && [ -x "$1" ]
}

fix_history_record() {
    local file=$1 uid=$2 size
    [ -f "$file" ] && [ ! -L "$file" ] &&
        [ "$(stat -c '%u:%a:%h' "$file")" = "$uid:600:1" ] || return 1
    size=$(stat -c %s "$file") && [ "$size" -le 4352 ] || return 1
    # ash can count characters even after the dispatcher exports LC_ALL=C.
    record=$(diagnostic_read "$file" cat) && [ "$size" -eq "$(printf '%s\n' "$record" | wc -c)" ]
}

fix_history_scan() (
    local root="${list%/*}/fix" uid dir row record status version record_id target digest found=0 requested=${1:-}
    local fix_part fix_relative diagnostic_state diagnostic_key diagnostic_dst source key mode
    uid=$(id -u) || return 1
    if [ -e "$root" ] || [ -L "$root" ]; then
        fix_history_dir "$root" "$uid" || return 1
        for dir in "$root"/*; do
            [ -e "$dir" ] || [ -L "$dir" ] || continue
            case "${dir##*/}" in
                *[!A-Za-z0-9.]*) return 1 ;;
                op.????????T??????Z.??????) ;;
                *) return 1 ;;
            esac
            fix_history_dir "$dir" "$uid" || return 1
            set -- "$dir"/*
            [ "$#" = 1 ] || return 1
            row=$1
            status=${row##*/}
            fix_history_record "$row" "$uid" || return 1
            IFS="$tab" read -r version record_id target digest source <<EOF
$record
EOF
            fix_recipe "$record_id" && [ "$target" = ".config/$fix_relative" ] &&
                [ "${#digest}" = 64 ] || return 1
            case "$digest" in *[!a-f0-9]*) return 1 ;; esac
            case "$version" in
                1) [ "$record" = "1$tab$record_id$tab$target$tab$digest" ] || return 1
                   mode=copy key=$digest ;;
                2) [ "$record" = "2$tab$record_id$tab$target$tab$digest$tab$source" ] || return 1
                   case "$source" in
                       *[[:cntrl:]]*|*//*|*/../*|*/./*) return 1 ;;
                       /*/config/"$fix_relative") mode=link key=$source ;;
                       *) return 1 ;;
                   esac ;;
                *) return 1 ;;
            esac
            case "$status" in
                verified|failed) ;;
                pending|partial|unverified)
                    if [ "$record_id" = "$requested" ]; then
                        warn "Review unresolved operation ${dir##*/} with shh fix --history" >&2
                        return 1
                    fi
                    if [ -z "$requested" ]; then
                        diagnostic_file "$key" "$HOME/$target" || :
                        status="$status (current: $diagnostic_state)"
                    fi ;;
                *) return 1 ;;
            esac
            found=1
            [ -n "$requested" ] || printf '%s  %s  %s  %s\n' "${dir##*/}" "$record_id" "$mode" "$status" || return 1
        done
    fi
    if [ -z "$requested" ] && [ "$found" = 0 ]; then printf '%s\n' 'No fix history.'; fi
)

fix_history_ready() {
    fix_history_scan "$1"
}

fix_history() {
    fix_history_scan || { warn 'History is incomplete or unsafe.' >&2; return 1; }
}

fix_history_begin() {
    local root="${list%/*}/fix" uid dir stamp record
    uid=$(id -u) && stamp=$(date -u +%Y%m%dT%H%M%SZ) || return 1
    if [ ! -e "$root" ]; then mkdir -m 700 "$root" || return 1; fi
    fix_history_dir "$root" "$uid" || return 1
    dir=$(mktemp -d "$root/op.$stamp.XXXXXX") && fix_history_dir "$dir" "$uid" || return 1
    fix_operation_inode=$(stat -c '%d:%i' "$dir") || return 1
    case "${3:-}" in
        /*) fix_intent="2$tab$1$tab.config/$fix_relative$tab$2$tab$3" ;;
        *)  fix_intent="1$tab$1$tab.config/$fix_relative$tab$2" ;;
    esac
    (
        umask 077
        set -C
        cd -P "$dir" && [ "$(stat -c '%d:%i' .)" = "$fix_operation_inode" ] &&
            printf '%s\n' "$fix_intent" >pending &&
            fix_history_record pending "$uid" && [ "$record" = "$fix_intent" ] && [ "$dir" -ef . ]
    ) || return 1
    fix_operation=$dir
}

fix_history_pending() {
    local uid record
    uid=$(id -u) && fix_history_dir "$fix_operation" "$uid" &&
        cd -P "$fix_operation" && [ "$(stat -c '%d:%i' .)" = "$fix_operation_inode" ] &&
        fix_history_record pending "$uid" && [ "$record" = "$fix_intent" ] &&
        [ "$fix_operation" -ef . ]
}

fix_history_finish() (
    case "$1" in verified|failed|partial|unverified) ;; *) return 1 ;; esac
    fix_history_pending && [ ! -e "$1" ] && [ ! -L "$1" ] &&
        mv -nT pending "$1" && [ ! -e pending ] && [ ! -L pending ]
)

fix_apply_fields() {
    printf '%s: %s\n' ID "$id" State "$fix_state" Action "$fix_action" \
        Source "$fix_source" Target "$fix_target" Mode "$fix_mode" \
        Risk low Privileges none Recovery 'Manual. No previous content is kept.' \
        UID "$fix_uid" Distribution "$distro" Component "$fix_part" \
        'Manifest key' "$fix_key" 'Source SHA-256' "$fix_digest" \
        'Source identity' "$fix_source_identity" 'Target directory identity' "$fix_parent_identity" \
        'Manifest identity' "$fix_manifest_identity" 'Manifest SHA-256' "${fix_manifest_sum%% *}" \
        'Component table identity' "$fix_table_identity" 'Component table SHA-256' "${fix_table_sum%% *}" \
        'Selection identity' "$fix_selection_identity" 'Selection SHA-256' "${fix_selection_sum%% *}" || return 1
    if [ "$fix_mode" = link ]; then
        printf '%s: %s\n' 'Checkout identity' "$fix_checkout_identity" 'Checkout link identity' "$fix_anchor_identity"
    else
        printf '%s\n' 'Copy permissions: 0600'
    fi
}

fix_apply_error() {
    printf 'Fix %s: %s\n' "$id" "$*" >&2 || :
}

fix_apply_refresh() {
    fix_recipe "$id" && fix_plan || { fix_apply_error "$fix_reason"; return 1; }
    [ "$(fix_apply_fields)" = "$confirmed_plan" ] ||
        { fix_apply_error 'The confirmed plan changed. Review it again.'; return 1; }
}

fix_stage_matches() {
    [ -n "$fix_stage_identity" ] && [ -d "$fix_stage" ] && [ ! -L "$fix_stage" ] &&
        [ "$(stat -c '%d:%i:%u:%a' "$fix_stage")" = "$fix_stage_identity" ]
}

fix_apply_cleanup() {
    local rc=$1
    trap '' HUP INT TERM
    trap - EXIT

    if [ -n "$fix_stage" ]; then
        if ! { fix_stage_matches &&
            (cd -P "$fix_stage" &&
                [ "$(stat -c '%d:%i:%u:%a' .)" = "$fix_stage_identity" ] &&
                rm -f ./file) &&
            fix_stage_matches && rmdir "$fix_stage"; }; then
            fix_apply_error 'Cannot safely remove the private staging directory.'
            [ "$fix_phase" != verified ] || fix_phase=partial
            rc=1
        fi
    fi
    if [ -n "$fix_operation" ] && [ -n "$fix_phase" ]; then
        if ! fix_history_finish "$fix_phase"; then
            fix_apply_error 'Cannot finalize history. Review the pending operation before retrying.'
            rc=1
        fi
    fi
    if [ -n "$fix_lock_identity" ]; then
        if ! { [ -d "$fix_lock" ] && [ ! -L "$fix_lock" ] &&
            [ "$(stat -c '%d:%i:%u:%a' "$fix_lock")" = "$fix_lock_identity" ] &&
            rmdir "$fix_lock"; }; then
            fix_apply_error 'Cannot safely release the link lock.'
            rc=1
        fi
    fi
    if [ "$rc" = 0 ]; then
        printf 'Fix %s: verified.\n' "$id" || rc=1
    fi
    exit "$rc"
}

fix_stage_copy() {
    fix_stage=$(mktemp -d ./.shh-fix.XXXXXX) ||
        { fix_apply_error 'Cannot create private staging in the target directory.'; return 1; }
    case "$fix_stage" in
        ./.shh-fix.??????) ;;
        *) fix_stage=; fix_apply_error 'Unexpected staging directory name.'; return 1 ;;
    esac
    fix_stage_identity=$(stat -c '%d:%i:%u:%a' "$fix_stage") &&
        [ "${fix_stage_identity#*:*:}" = "$fix_uid:700" ] && fix_stage_matches ||
        { fix_stage_identity=; fix_apply_error 'Private staging is unsafe.'; return 1; }

    staged="$fix_stage/file"
    (
        umask 077
        set -C
        cd -P "$fix_stage" && [ "$(stat -c '%d:%i:%u:%a' .)" = "$fix_stage_identity" ] &&
            diagnostic_read "$fix_source" cat >./file
    ) || { fix_apply_error 'Cannot read the source into private staging.'; return 1; }
}

fix_published_matches() {
    local checkout
    if [ "$fix_mode" = copy ]; then
        [ -f "$fix_target" ] && [ ! -L "$fix_target" ] &&
            [ "$(stat -c '%d:%i:%u:%a' "$fix_target")" = "$stage_file_identity" ]
    else
        checkout=$(fix_link_checkout "$fix_uid" "$fix_anchor_identity" "$fix_checkout_identity") &&
            [ "$checkout/config/$fix_relative" = "$fix_key" ] &&
            fix_regular_file "$fix_key" "$fix_uid" &&
            [ "$(stat -c '%d:%i:%u:%a' "$fix_key")" = "$fix_source_identity" ] &&
            [ -L "$fix_target" ] && [ "$(stat -c %u "$fix_target")" = "$fix_uid" ] &&
            [ "$(readlink -n "$fix_target" && printf .)" = "$fix_key." ]
    fi
}

fix_publish_locked() {
    local parent="${fix_target%/*}" target="./${fix_target##*/}" staged
    local stage_file_identity diagnostic_state diagnostic_key diagnostic_dst rc=0

    cd -P "$parent" && [ "$(stat -c '%d:%i:%u:%a' .)" = "$fix_parent_identity" ] ||
        { fix_apply_error 'Cannot pin the confirmed target directory.'; return 1; }
    if [ "$fix_mode" = copy ]; then fix_stage_copy || return 1; fi
    fix_apply_refresh || return 1
    (fix_history_pending) || { fix_apply_error 'The pending record changed.'; return 1; }
    if [ "$fix_mode" = copy ]; then
        stage_file_identity=$(stat -c '%d:%i:%u:%a' "$staged") &&
            [ "${stage_file_identity#*:*:}" = "$fix_uid:600" ] &&
            [ -f "$staged" ] && [ ! -L "$staged" ] &&
            diagnostic_file "$fix_key" "$parent/${fix_stage#./}/file" &&
            [ "$diagnostic_state" = present ] ||
            { fix_apply_error 'The staged copy failed verification.'; return 1; }
    fi

    [ "$(stat -c '%d:%i:%u:%a' .)" = "$fix_parent_identity" ] &&
        [ "$(stat -c '%d:%i:%u:%a' "$parent")" = "$fix_parent_identity" ] &&
        [ ! -e "$target" ] && [ ! -L "$target" ] ||
        { fix_apply_error 'The directory or target changed before publication.'; return 1; }

    if [ "$fix_mode" = copy ]; then
        fix_stage_matches && [ -f "$staged" ] && [ ! -L "$staged" ] &&
            [ "$(stat -c '%d:%i:%u:%a' "$staged")" = "$stage_file_identity" ] ||
            { fix_apply_error 'The staged copy changed before publication.'; return 1; }
    fi

    # -T keeps a racing directory from becoming a destination directory.
    fix_phase=unverified
    if [ "$fix_mode" = link ]; then
        ln -sT "$fix_key" "$target" || rc=$?
    else
        ln -T "$staged" "$target" || rc=$?
    fi
    if [ "$rc" != 0 ]; then
        if [ "$rc" = 1 ]; then
            if [ "$fix_mode" = copy ]; then
                [ "$(stat -c '%h' "$staged" 2>/dev/null)" != 1 ] || fix_phase=failed
            elif [ ! -L "$target" ] || [ "$(readlink -n "$target" && printf .)" != "$fix_key." ]; then
                fix_phase=failed
            fi
        fi
        fix_apply_error 'Could not publish without replacing the target.'
        return 1
    fi

    shh_safe_directory "$parent" "$fix_uid" &&
        [ "$(stat -c '%d:%i:%u:%a' "$parent")" = "$fix_parent_identity" ] &&
        fix_published_matches &&
        diagnostic_file "$fix_key" "$fix_target" && [ "$diagnostic_state" = present ] &&
        { [ "$fix_mode" = copy ] || diagnostic_file "$fix_digest" "$fix_key"; } &&
        fix_published_matches &&
        [ "$(stat -c '%d:%i:%u:%a' "$parent")" = "$fix_parent_identity" ] &&
        fix_idle "${list%/*}" ||
        { fix_apply_error 'Postcheck failed. Review fix history.'; return 1; }
    fix_phase=verified
}

fix_apply_locked() {
    local fix_lock="${list%/*}/.link-lock" fix_lock_identity= fix_stage= fix_stage_identity=
    local fix_operation= fix_intent= fix_operation_inode= fix_phase=
    # Exit from this worker so its trap still has the lock and journal state.
    trap 'fix_apply_cleanup "$?"' EXIT
    trap 'fix_apply_error "Interrupted. Review fix history."; exit 1' HUP INT TERM

    shh_safe_directory "${list%/*}" "$fix_uid" &&
        mkdir -m 700 "$fix_lock" 2>/dev/null ||
        { fix_apply_error 'Cannot acquire the link lock. A link operation may be active or interrupted.'; exit 1; }
    fix_lock_identity=$(stat -c '%d:%i:%u:%a' "$fix_lock") &&
        [ "${fix_lock_identity#*:*:}" = "$fix_uid:700" ] ||
        { fix_lock_identity=; fix_apply_error 'Cannot identify the link lock.'; exit 1; }

    fix_apply_refresh || exit 1
    fix_history_ready "$id" || { fix_apply_error 'History requires review before applying this fix.'; exit 1; }
    fix_history_begin "$id" "$fix_digest" "$fix_key" ||
        { fix_apply_error 'Cannot record a pending fix. Nothing was published.'; exit 1; }
    fix_phase=failed
    fix_publish_locked || exit 1
    exit 0
}

fix_apply() {
    local id="$1" reply newline fix_apply_plan=1 fix_lock_identity=
    local fix_part fix_relative fix_state fix_action fix_source fix_target
    local fix_mode fix_reason fix_recorded fix_actual fix_digest fix_uid fix_key
    local fix_source_identity fix_parent_identity fix_manifest_identity fix_manifest_sum
    local fix_table_identity fix_table_sum fix_selection_identity fix_selection_sum
    local confirmed_plan fix_checkout_identity fix_anchor_identity
    fix_recipe "$id" || { usage fix >&2; return 2; }
    [ -t 0 ] && [ -t 1 ] && [ -t 2 ] || { fix_apply_error 'Apply requires a terminal on stdin, stdout and stderr.'; return 1; }
    command -v shh_acquire_operation_lock >/dev/null && command -v flock >/dev/null ||
        { fix_apply_error 'Apply requires updated Shhware libraries and flock.'; return 1; }
    fix_plan || { fix_apply_error "$fix_reason"; return 1; }
    confirmed_plan=$(fix_apply_fields) || return 1
    readonly id confirmed_plan

    printf '%s\n' "$confirmed_plan" &&
        printf 'Type FIX %s to apply, or press Enter to cancel. ' "$id" >&2 || return 1
    newline='
'
    # Preserve the line ending and reject NUL bytes dropped by the shell 'read'.
    reply=$(head -n 1 | tr '\000' '\177' && printf .) || return 1
    [ "$reply" = "FIX $id$newline." ] || { fix_apply_error 'Cancelled.'; return 1; }

    # Keep the CLI itself as the worker so signals to its PID stop the repair.
    trap 'exit 1' HUP INT TERM
    shh_acquire_operation_lock exclusive
    fix_apply_locked
}

fix_apply_lines() {
    local id
    for id in $fix_ids; do
        printf '%s\n' "apply:$id${tab}$id >"
    done
    printf '%s\n' ":back${tab}Back"
}
