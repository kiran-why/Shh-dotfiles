# ASCII : https://patorjk.com/software/taag/#p=display&f=Linguaholic+Mini+Block&t=SHH-DOTFILES&x=none&v=4&h=4&w=80&we=false

#  ▄▄█ ▀  ▄▄▄ ▄█▄  ▄ ▄▄  ▄▄     ▄▄▄ █▄▄
# █  █ █ ▀▀▄▄  █   █▀   █  █   ▀▀▄▄ █  █
#  ▀▀▀ ▀ ▀▀▀    ▀▀ ▀     ▀▀  ▀ ▀▀▀  ▀  ▀
# What only KISS has (musl, busybox, runit): kiss, runit services, the login.
#
# Loaded after lib.sh by install.sh, link.sh and shh. Every distro.sh has
# the same functions.

# The groups of the user. video: seatd gives its socket to it (libseat's
# seatd.run), and the GPU. audio: the sound card. wheel: sudo.
seat_groups=audio,video,wheel
# The sites for the internet check. https, not ping: ICMP is often
# blocked. A few of them, as one can be down or blocked.
online_sites='https://kisslinux.github.io https://codeberg.org https://github.com'
pkg_remove='kiss r'
build_tools='kiss cc make meson ninja pkg-config'
pkg_query=kiss
# The root commands of power_run, for the sudoers rule (install.sh).
#
# "" means no arguments. There is no zzz here: suspend is "mem" written to
# /sys/power/state.
power_cmds='/usr/bin/poweroff "", /usr/bin/reboot "", /usr/bin/tee /sys/power/state'
# The repo files link.sh leaves out here. KISS's sway has no tray (no
# sd-bus), so 'tray_output' is an error.
distro_skip='config/swaybar/tray'

# The repos kiss builds from, cloned by kiss_repos. 'shh' holds our
# recipes and comes first: the first recipe found wins.
kiss_dir="$HOME/.local/share/kiss"
export KISS_PATH="$kiss_dir/shh:$kiss_dir/repo/core:$kiss_dir/repo/extra:$kiss_dir/repo/wayland:$kiss_dir/community/community:$kiss_dir/kiss-dbus/dbus"
export KISS_PROMPT=0
# Limit the number of parallel build jobs.
#
# kiss sets nothing here, so make runs on a single core while samurai
# (ninja) and cargo start a job for every thread. A large C++ file (the
# v8 in nodejs) needs around 2 GB to compile, which kills the build when
# memory runs out. One job per 2 GB of memory, but never more jobs than
# threads.
#
# Values set earlier (for example in /etc/profile) are kept. session_setup
# writes the same values to /etc/profile.d so 'kiss b' after login uses them.
build_jobs=$(awk -v n="$(nproc)" '/^MemTotal/ { j = int($2 / 2097152); print (j < 1 ? 1 : j > n ? n : j) }' /proc/meminfo)
export MAKEFLAGS="${MAKEFLAGS:--j$build_jobs}" SAMUFLAGS="${SAMUFLAGS:--j$build_jobs}" \
    CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-$build_jobs}"

# Power off, reboot or suspend (scripts/power).
#
# 'sudo -n' fails instead of asking for a password.
power_run() {
    case "$1" in
        suspend) echo mem | sudo -n /usr/bin/tee /sys/power/state >/dev/null ;;
        *)       sudo -n "/usr/bin/$1" ;;
    esac
}

# Stop when this system can't take the setup.
distro_check() {
    [ -d /var/service ] && command -v sv >/dev/null || error "runit is not the init system here"

    # sudo is not in base, and install.sh needs it to build anything.
    if ! command -v sudo >/dev/null; then
        info "as root: kiss U first, then kiss b sudo (the community repo must be in KISS_PATH)"
        info "then: addgroup $USER wheel, and in visudo uncomment the line %wheel ALL=(ALL:ALL) ALL"
    fi
}

# KISS builds its own kernel. Leave the running display and modules alone.
gpu_kernel_hint() {
    local opts
    case "$1" in
        amd)     opts='DRM_AMDGPU / DRM_RADEON' ;;
        intel)   opts='DRM_I915 / DRM_XE' ;;
        nvidia*) opts=DRM_NOUVEAU ;;
        *) return 0 ;;
    esac
    info "custom kernel: to omit this driver, disable $opts at the next kernel build"
    info "keep the driver for any display you still use"
}

# Only the stock Mesa build without Vulkan needs the old GL path.
nouveau_legacy_gl() {
    [ -z "${VK_DRIVER_FILES:-}${VK_ICD_FILENAMES:-}${VK_ADD_DRIVER_FILES:-}${LD_LIBRARY_PATH:-}" ] &&
        [ ! -e /usr/lib/libvulkan_nouveau.so ] &&
        grep -Fq -- "-Dvulkan-drivers=''" /var/db/kiss/installed/mesa/build 2>/dev/null
}

# █▀▀▄ ▄▀▀▄ ▄▀▀▀ █ ▄▀ ▄▀▀▄ ▄▀▀▀ █▀▀▀ ▄▀▀▀
# █▀▀  █▀▀█ █    █▀▄  █▀▀█ █ ▀█ █▀▀   ▀▀▄
# ▀    ▀  ▀  ▀▀▀ ▀  ▀ ▀  ▀  ▀▀▀ ▀▀▀▀ ▀▀▀

# Clone the repos that are missing and copy our recipes.
#
# The recipes are copied, not linked: 'kiss u' would otherwise run 'git
# pull' in the dotfiles repo. They come from the repo (install.sh) or from
# ~/.local/share/shh/repo (link.sh puts them there for shh).
#
# A recipe turned off in shh config (recipe_NAME=no) is left out, so kiss
# searches the remaining repositories in order. '-L' copies the files behind
# the links of a 'link.sh --link' install, not the links themselves.
kiss_repos() (
    local url src recipe lock work overlay
    overlay=$kiss_dir/shh
    lock=$kiss_dir/.shh-update
    mkdir -p "$kiss_dir" || error "cannot create $kiss_dir"
    mkdir "$lock" || error "overlay update in progress or interrupted: inspect $lock"
    work=''
    # The old tree can contain local edits. Only discard our staged copy.
    trap '
        if [ -n "$work" ]; then
            if [ -d "$work/previous" ]; then
                if [ ! -e "$overlay" ] && [ ! -L "$overlay" ]; then
                    mv "$work/previous" "$overlay" || error "restore $work/previous to $overlay"
                else
                    info "previous recipes preserved: $work/previous"
                fi
            fi
            rm -rf "$work/next"
            [ -d "$work/previous" ] || rmdir "$work"
        fi
        rm -f "$lock/work"
        rmdir "$lock"
    ' 0
    trap 'exit 1' HUP INT TERM
    for url in https://github.com/kiss-community/repo \
               https://github.com/kiss-community/community \
               https://codeberg.org/kiss-community/kiss-dbus; do
        [ -d "$kiss_dir/${url##*/}" ] ||
            git clone --depth 1 "$url" "$kiss_dir/${url##*/}" || error "cannot clone $url"
    done
    src="${system_dir:-${distro_file%/*}}/repo"
    [ -r "$src" ] && [ -d "$src" ] && [ -x "$src" ] || error "cannot read recipes: $src"
    [ ! -L "$overlay" ] && { [ ! -e "$overlay" ] || [ -d "$overlay" ]; } ||
        error "expected a directory: $overlay"
    work=$(mktemp -d "$kiss_dir/.shh-recipes.XXXXXX") || error "cannot stage recipes"
    echo "$work" > "$lock/work" || error "cannot record staging directory"
    mkdir "$work/next" || error "cannot prepare overlay"
    for recipe in "$src"/*; do
        [ -d "$recipe" ] || error "expected a recipe directory: $recipe"
        [ "$(setting "recipe_${recipe##*/}" yes)" = no ] && continue
        cp -RL "$recipe" "$work/next/" || error "cannot copy $recipe"
        recipe_valid "$work/next/${recipe##*/}" || error "incomplete recipe: $recipe"
    done
    [ ! -d "$overlay" ] || mv "$overlay" "$work/previous" || error "cannot save $overlay"
    mv "$work/next" "$overlay" || error "cannot activate new recipes"
)

recipe_valid() {
    local version release
    [ -f "$1/version" ] && read -r version release < "$1/version" &&
        [ -n "$release" ] && [ -f "$1/build" ] && [ -x "$1/build" ]
}

# Print the first matching directory. Missing local repositories make a miss
# inconclusive (status 2). KISS only checks version and build after selection.
recipe_find() {
    local paths base missing=1
    paths=$2:
    while [ -n "$paths" ]; do
        base=${paths%%:*} paths=${paths#*:}
        [ -n "$base" ] || continue
        if [ ! -d "$base" ] || [ ! -x "$base" ]; then
            missing=2
        elif [ -d "$base/$1" ]; then
            printf '%s\n' "$base/$1"
            return 0
        fi
    done
    return "$missing"
}

# Compare the overlay that kiss_repos last copied with the next selection.
# Only look in already-present search directories; never run kiss_repos here.
recipe_preview() {
    local dir name old new detail source rc
    for dir in "$recipes_dir"/* "$kiss_dir/shh"/*; do
        [ -d "$dir" ] || continue
        name=${dir##*/} old=off new=off detail=''
        if [ "$dir" = "$recipes_dir/$name" ]; then
            [ "$(setting "recipe_$name" yes)" = no ] || new=on
        elif [ -d "$recipes_dir/$name" ]; then
            continue
        fi
        [ ! -d "$kiss_dir/shh/$name" ] || old=on
        if [ "$new" = on ] && ! recipe_valid "$dir"; then
            echo "$name: incomplete recipe: $dir (check version and executable build)"
        fi
        if [ "$old:$new" = on:on ]; then
            rc=0
            diff -qr "$kiss_dir/shh/$name" "$dir" >/dev/null || rc=$?
            if [ "$rc" = 0 ]; then
                if [ -x "$kiss_dir/shh/$name/build" ]; then
                    [ ! -x "$dir/build" ] || continue
                else
                    [ -x "$dir/build" ] || continue
                fi
                detail='build executability changed'
            elif [ "$rc" = 1 ]; then
                detail='recipe files changed'
            else
                echo "$name: cannot compare recipes"
                continue
            fi
        elif [ "$old" = "$new" ]; then
            continue
        elif [ "$new" = off ]; then
            if source=$(recipe_find "$name" "${KISS_PATH#*:}"); then
                detail=$source
                recipe_valid "$source" ||
                    echo "$name: incomplete first replacement: $source (check version and executable build)"
            else
                rc=$?
                detail='no replacement in local repositories'
                [ "$rc" = 1 ] || detail="$detail (some repositories unavailable)"
            fi
        else
            detail="next source: shh/$name"
        fi
        if pkg_installed "$name"; then detail="$detail; possible rebuild"; fi
        printf '%s: shh %s -> %s (%s)\n' "$name" "$old" "$new" "$detail"
    done
}

xwayland_hint() {
    local header
    header=$(sed -n '\|/wlr/config\.h$|p' /var/db/kiss/installed/wlroots/manifest 2>/dev/null) || header=''
    if grep -Eq '^#define WLR_HAS_XWAYLAND[[:space:]]+0$' "$header" 2>/dev/null; then
        echo 'Unavailable: installed wlroots built without Xwayland'
    elif ! command -v Xwayland >/dev/null; then
        echo 'Xwayland executable missing; requires compatible wlroots and Sway builds'
    else
        echo 'Requires Xwayland support in both wlroots and Sway; after a relogin'
    fi
}

pkg_installed() {
    # kiss l validates the installed recipe, but also initializes cache directories.
    recipe_valid "${KISS_ROOT:-}/${pkg_db:-var/db/kiss/installed}/$1"
}

# KISS passes a private temporary output path and the source URL to KISS_GET.
kiss_build() {
    local backend="${system_dir:-${distro_file%/*}}"
    if [ -z "${KISS_GET:-}" ] && command -v curl >/dev/null; then
        KISS_GET="$backend/download" kiss "$@"
    else
        kiss "$@"
    fi
}

# Build and install a package: pkg_install TAG PKG (no tags on KISS).
#
# With KISS_PROMPT=0 'kiss b' installs the dependencies but only builds
# PKG itself, so 'kiss i' follows. '</dev/null' keeps kiss from reading
# the rest of our list. The first call can come from 'shh config', before
# distro_prepare, hence the kiss_repos.
pkg_install() {
    [ -d "$kiss_dir/shh" ] || kiss_repos || return 1
    kiss_build b "$2" </dev/null && kiss i "$2" </dev/null
}

# --check reads the active repositories. Before the first overlay copy,
# use the selected bundled recipe, as kiss_repos would on first install.
pkg_exists() {
    local paths source installed='' rc
    paths=$KISS_PATH
    if [ ! -e "$kiss_dir/shh" ] && [ ! -L "$kiss_dir/shh" ]; then
        paths=${paths#*:}
        if [ "$(setting "recipe_$2" yes)" != no ]; then
            paths=${system_dir:-${distro_file%/*}}/repo:$paths
        fi
    fi
    if pkg_installed "$2"; then installed='installed; '; fi
    if source=$(recipe_find "$2" "$paths"); then
        if recipe_valid "$source"; then
            echo "${installed}recipe: $source"
            return 0
        fi
        echo "${installed}incomplete recipe: $source"
        return 1
    else
        rc=$?
    fi
    if [ "$rc" = 2 ]; then
        echo "${installed}local repositories unavailable"
    else
        echo "${installed}no repository recipe"
    fi
    return "$rc"
}

# Print the packages that are not installed.
pkg_missing() {
    local pkg
    for pkg in "$@"; do
        pkg_installed "$pkg" || echo "$pkg"
    done
}

# Print the packages that are installed.
pkg_leftovers() {
    local pkg
    for pkg in "$@"; do
        ! pkg_installed "$pkg" || printf '%s ' "$pkg"
    done
}

# Update the repos and the whole system, before any package.
#
# Everything is built from source, so the first run takes hours.
# shortcut: a new OpenSSL soname breaks sudo during kiss U (its recipe has no depends), then: as root kiss b sudo
distro_prepare() {
    step "system update"
    kiss_repos || error "cannot prepare KISS repositories"
    kiss u </dev/null || error "cannot update the repos (no internet?)"
    kiss_build U </dev/null || error "system update failed"
    ok "system updated"
}

# Skip the VMware clipboard: the clipway fork of open-vm-tools is not
# packaged for KISS.
vmware_clipboard() {
    [ "$hardware" != vmware ] || info "VMware clipboard: not packaged for KISS, skipped"
}

# ▄▀▀▀ █▀▀▀ █▀▀▄ █   █ ▀█▀ ▄▀▀▀ █▀▀▀ ▄▀▀▀
#  ▀▀▄ █▀▀  █▀█  ▀▄ ▄▀  █  █    █▀▀   ▀▀▄
# ▀▀▀  ▀▀▀▀ ▀  ▀   ▀   ▀▀▀  ▀▀▀ ▀▀▀▀ ▀▀▀

# Turn services on and off: svc_apply ON OFF.
#
# A runit service is on while /var/service/NAME links to /etc/sv/NAME:
# runsvdir starts it within 5 s and at every boot. Without the link
# runsvdir stops it.
#
# eiwd's own service runs 'iwd -d', and the debug output floods tty1, so
# it gets our run file. It is written on every run, as 'kiss U' can bring
# the file of the package back.
svc_apply() {
    local svc
    write_root /etc/sv/eiwd/run "$(printf '#!/bin/sh\nexec iwd 2>&1')"
    sudo chmod 755 /etc/sv/eiwd/run || error "cannot chmod /etc/sv/eiwd/run"
    # Make mdevd load drivers for new devices.
    #
    # mdevd loads no drivers on its own. The MODALIAS rule goes first and
    # starts with '-' so the rules below still run for the same device.
    # The '-q' keeps modprobe quiet about drivers built into the kernel,
    # which would otherwise print hundreds of "not found" lines at boot.
    #
    # An older rule without '-q' is replaced: '1i' inserts the new rule
    # above the first line and 'd' then drops every old one.
    grep -q '^-\$MODALIAS=.*@modprobe -q ' /etc/mdevd.conf ||
        sudo sed -i -e '1i -$MODALIAS=.* 0:0 660 @modprobe -q "$MODALIAS"' \
            -e '/^-\$MODALIAS=/d' /etc/mdevd.conf ||
        error "cannot add the driver rule to /etc/mdevd.conf"

    # Run the rules for the devices that are already there at boot
    # (coldplug), not only for the ones plugged in later.
    grep -q 'mdevd -C' /etc/sv/mdevd/run ||
        sudo sed -i 's/exec mdevd /exec mdevd -C /' /etc/sv/mdevd/run ||
        error "cannot turn on coldplug in /etc/sv/mdevd/run"

    for svc in $1; do
        # Skip bluetoothd when the kernel has no bluetooth support.
        # It cannot start without it and runit would restart it forever.
        if [ "$svc" = bluetoothd ] && [ ! -d /sys/class/bluetooth ]; then
            info "skipped bluetoothd: the kernel has no bluetooth"
            continue
        fi
        [ -d "/etc/sv/$svc" ] || error "no service $svc in /etc/sv"
        # Send the output of the service to /var/log/NAME, not the console.
        #
        # runsvdir is started by init on the console, so a service without
        # a log/ prints everything over the boot messages and the login
        # prompt. svlogd keeps the last 10 files of 1 MB each. runsv sees a
        # new log/ only when it starts again, so this works after a reboot.
        if ! sudo test -e "/etc/sv/$svc/log/run"; then
            sudo mkdir -p "/var/log/$svc" || error "cannot create /var/log/$svc"
            write_root "/etc/sv/$svc/log/run" "$(printf '#!/bin/sh\nexec svlogd -tt /var/log/%s' "$svc")"
            sudo chmod 755 "/etc/sv/$svc/log/run" || error "cannot chmod /etc/sv/$svc/log/run"
        fi
        if [ ! -e "/var/service/$svc" ]; then
            sudo ln -s "/etc/sv/$svc" /var/service/ || error "cannot enable $svc"
            info "enabled $svc"
        fi
    done
    for svc in $2; do
        [ -L "/var/service/$svc" ] || continue
        sudo rm "/var/service/$svc" || error "cannot disable $svc"
        info "disabled $svc"
    done
}

# Check a service for 'shh doctor': 0 up, 1 down (prints the state), 2 not on.
#
# 'sv status' works for root only (runsv makes supervise/ 0700). A user
# looks at the processes instead: 'runsv SVC' runs the service as its
# child. Its log/ is a child too, so the logger does not count.
svc_check() {
    local state pid
    [ -e "/var/service/$1" ] || return 2
    if state=$(sv status "/var/service/$1" 2>/dev/null); then
        case "$state" in
            run:*) return 0 ;;
            *)     echo " ${state%%:*}"; return 1 ;;
        esac
    fi
    pid=$(pgrep -x -f "runsv $1") || { echo " runsv not running"; return 1; }
    # 'pgrep -l' prints "PID NAME" lines, 'grep -v' finds one that is not the
    # logger.
    pgrep -l -P "$pid" | grep -qv ' svlogd$' || { echo " down"; return 1; }
}

# Start or stop a service now, till the reboot (settings > Svc).
#
# runit has no dependencies: with dbus off bluetoothd fails and restarts.
svc_ctl() {
    local cmd=up
    [ "$1" = start ] || cmd=down
    sudo sv "$cmd" "/var/service/$2" >/dev/null
}

# Print every service, one per line (settings > Svc > All).
#
# Only the ones linked in /var/service are on (svc_check gives 2 for the
# rest).
svc_list() {
    { ls /etc/sv; ls /var/service; } | sort -u
}

# No unused consoles to turn off: the gettys are in /etc/inittab, not
# services.
svc_unused=''

# The vpn service (scripts/vpn): our own, run as root.
vpn_svc=shh-vpn

# Make the service that runs the command '$1'.
#
# runit knows it after this, but a "down" file keeps it from starting at
# boot (vpn > Start at boot removes the file). Without a log/ sing-box
# writes over the login prompt. svlogd, as KISS runs no syslog.
vpn_setup() {
    sudo sh -s -- "$1" <<'EOF' || error "cannot make the runit service shh-vpn"
set -e
mkdir -p /etc/sv/shh-vpn/log /var/log/shh-vpn
printf '%s\n' '#!/bin/sh' 'exec 2>&1' "exec $1" >/etc/sv/shh-vpn/run
printf '%s\n' '#!/bin/sh' 'exec svlogd -tt /var/log/shh-vpn' >/etc/sv/shh-vpn/log/run
chmod 755 /etc/sv/shh-vpn/run /etc/sv/shh-vpn/log/run
if [ ! -e /var/service/shh-vpn ]; then
    touch /etc/sv/shh-vpn/down
    ln -s /etc/sv/shh-vpn /var/service/
fi
EOF
}

# Start, stop or restart the vpn ('sv up', 'down', 'restart').
vpn_ctl() {
    local cmd="$1"
    case "$1" in start) cmd=up ;; stop) cmd=down ;; esac
    sudo sv "$cmd" /var/service/shh-vpn >/dev/null
}

# Check if the vpn starts at boot.
vpn_boot() {
    [ -e /var/service/shh-vpn ] && [ ! -e /etc/sv/shh-vpn/down ]
}

# Make the vpn start at boot, or not: vpn_boot_set yes | no.
vpn_boot_set() {
    if [ "$1" = yes ]; then sudo rm -f /etc/sv/shh-vpn/down; else sudo touch /etc/sv/shh-vpn/down; fi
}

# ▄▀▀▀ █▀▀▀ ▄▀▀▀ ▄▀▀▀ ▀█▀ ▄▀▀▄ █▄  █
#  ▀▀▄ █▀▀   ▀▀▄  ▀▀▄  █  █  █ █ ▀▄█
# ▀▀▀  ▀▀▀▀ ▀▀▀  ▀▀▀  ▀▀▀  ▀▀  ▀   ▀

# Set up the login session. There is no PAM and no udev here.
#
# rc.boot sources /etc/rc.d/*.boot at every boot, when /run is empty.
# Login shells read /etc/profile.d (zsh too: KISS's /etc/zprofile loads
# /etc/profile). ALSA goes through PipeWire, as firefox has only the ALSA
# backend on KISS.
# shortcut: brightness is set once at boot, a backlight that appears later needs an mdev.conf rule
session_setup() {
    local uid
    uid=$(id -u)
    write_root /etc/rc.d/shh.boot "mkdir -p -m 700 /run/user/$uid
chown $USER /run/user/$uid
for light in /sys/class/backlight/*/brightness; do
    [ -e \"\$light\" ] && chgrp video \"\$light\" && chmod g+w \"\$light\"
done"
    # Set LANG, which nothing on KISS does.
    #
    # musl always works in UTF-8, but programs look at LANG to find out:
    # btop refuses to start without a UTF-8 one. A LANG set earlier is kept.
    write_root /etc/profile.d/shh.sh "export XDG_RUNTIME_DIR=/run/user/\$(id -u)
export LANG=\"\${LANG:-C.UTF-8}\"
export KISS_PATH=$KISS_PATH
export MAKEFLAGS=\"\${MAKEFLAGS:-$MAKEFLAGS}\" SAMUFLAGS=\"\${SAMUFLAGS:-$SAMUFLAGS}\" CARGO_BUILD_JOBS=\"\${CARGO_BUILD_JOBS:-$CARGO_BUILD_JOBS}\""
    info "XDG_RUNTIME_DIR and LANG at login, brightness: group video, build jobs: $SAMUFLAGS"

    # Drop the KISS_PATH line the KISS install guide adds to /etc/profile.
    #
    # /etc/profile reads profile.d first and sets its own KISS_PATH after,
    # so ours (with our recipes) would never be seen. '-i.bak-DATE' keeps
    # the old file next to it, like write_root does.
    ! grep -q '^export KISS_PATH=' /etc/profile ||
        sudo sed -i".bak-$stamp" '/^export KISS_PATH=/d' /etc/profile ||
        error "cannot remove KISS_PATH from /etc/profile"

    [ -e /etc/asound.conf ] || [ -L /etc/asound.conf ] ||
        sudo ln -s /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/asound.conf ||
        error "cannot link /etc/asound.conf"
    info "alsa: through pipewire"

    # KISS's patch makes pipewire start wireplumber, and scripts/sound starts
    # it too.
    write_root /etc/pipewire/pipewire.conf.d/shh.conf 'context.properties = { exec.session-manager = false }'
}

# Add the user to GROUPS (comma-separated).
#
# busybox has no usermod, and 'addgroup USER GROUP' takes one group.
user_groups() {
    local group
    for group in $(printf %s "$1" | tr , ' '); do
        sudo addgroup "$USER" "$group" || error "cannot add $USER to $group"
    done
}

# Set the login shell of the user. busybox has no chsh.
user_shell() {
    sudo sed -i "/^$USER:/s|[^:]*\$|$1|" /etc/passwd || error "cannot edit /etc/passwd"
}

# Print what install.sh changed in the system ('link.sh --uninstall').
distro_undo() {
    echo "  packages   packages/*.csv        kiss r NAME"
    echo "  repos      $kiss_dir             rm -r it"
    echo "  services   services.txt          sudo rm /var/service/NAME"
    echo "  shell      zsh                   the last field of your line in /etc/passwd"
    echo "  groups     audio, video, wheel   sudo delgroup $(id -un) GROUP"
    echo "  /etc       rc.d/shh.boot (/run/user, brightness), profile.d/shh.sh (XDG_RUNTIME_DIR, LANG, KISS_PATH, build jobs), profile (KISS_PATH line removed), sv/eiwd/run, sv/mdevd/run, sv/*/log (output to /var/log/NAME), mdevd.conf,"
    echo "             dhcpcd.conf (denyinterfaces wl*), iwd/main.conf, modprobe.d/nobeep.conf, asound.conf, pipewire/pipewire.conf.d/shh.conf,"
    echo "             sudoers.d/shh-power (poweroff, reboot, sleep): sudo rm /etc/sudoers.d/shh-power;"
    echo "             older versions of some are next to them as FILE.bak-DATE"
    echo "  without seatd or rc.d/shh.boot sway will not start"
}

# Read installed metadata directly. Starting kiss would initialize its cache.
deb_package_class=Leaf
deb_base_packages='coreutils mdevd sudo opendoas efibootmgr dosfstools util-linux b3sum curl tar xz gzip patch sed grep awk samurai cmake meson pkgconf clang baseinit baselayout busybox bzip2 e2fsprogs gcc git grub kiss make musl runit binutils'
deb_package_reason='Leaf package; installation reason unknown'
deb_kiss_db() {
    if [ "${deb_cleaning:-0}" = 1 ]; then deb_cleanup_database
    else printf '%s/%s' "${KISS_ROOT:-}" "${pkg_db:-var/db/kiss/installed}"; fi
}

# KISS shares its binary cache across roots, so only the host database can authorize cleanup.
deb_cleanup_database() {
    local db=/var/db/kiss/installed
    case "${KISS_ROOT:-}" in *[!/]*) return 1 ;; esac
    [ "${pkg_db:-var/db/kiss/installed}" = var/db/kiss/installed ] || return 1
    shh_safe_directory "$db" 0 || return 1
    printf '%s\n' "$db"
}

# Require the installed metadata entries in every manifest before trusting an absent owner.
deb_cleanup_unowned() (
    local path=$1 pkg=$2 db owner dir metadata manifest bytes matches entry parent
    db=$(deb_cleanup_database) || return 1
    owner=$(stat -c %u "$db") || return 1
    [ ! -e "$db/$pkg" ] && [ ! -L "$db/$pkg" ] || return 1
    set --
    for dir in "$db"/.[!.]* "$db"/..?*; do
        [ ! -e "$dir" ] && [ ! -L "$dir" ] || return 1
    done
    for dir in "$db"/*; do
        manifest=$dir/manifest
        deb_pkg_name "${dir##*/}" && [ -d "$dir" ] && [ ! -L "$dir" ] &&
            [ -r "$dir" ] && [ -x "$dir" ] && [ -f "$dir/version" ] && [ ! -L "$dir/version" ] &&
            [ -s "$dir/version" ] && [ -r "$dir/version" ] &&
            [ -f "$manifest" ] && [ ! -L "$manifest" ] && [ -r "$manifest" ] && [ -s "$manifest" ] || return 1
        set -- "$@" "$manifest"
    done
    metadata=$(stat -c '%u %a %s' "$db"/* "$db"/*/version "$@") || return 1
    bytes=$(printf '%s\n' "$metadata" | awk -v owner="$owner" -v n="$#" '
        NF!=3 || $1!=owner || $2 !~ /^[0-7]*[0-7][0145][0145]$/ {exit 1}
        NR>2*n {size+=$3} END {if (NR!=3*n) exit 1; printf "%.0f",size}') || return 1
    # Count bytes including newlines so a truncated final record cannot authorize deletion.
    matches=$(LC_ALL=C DEB_ARCHIVE="$path" awk -v count="$#" -v bytes="$bytes" -v db="$db/" '
        BEGIN {name=ENVIRON["DEB_ARCHIVE"]; sub(/^.*\//,"",name)}
        function complete() {return self && version && directory && database}
        FNR==1 {
            if (++files>1 && !complete()) exit 1
            self=version=directory=database=0
            dir=FILENAME; sub(/manifest$/, "", dir)
        }
        {read_bytes+=length($0)+1}
        $0 !~ /^\// || /[[:cntrl:]\\]/ || /\/\// || /\/\.\.?(\/|$)/ {exit 1}
        $0==ENVIRON["DEB_ARCHIVE"] || $0==ENVIRON["DEB_ARCHIVE"] "/" {exit 1}
        {base=$0; sub(/^.*\//,"",base); if (base==name) print}
        $0==FILENAME {self=1}
        $0==dir "version" {version=1}
        $0==dir {directory=1}
        $0==db {database=1}
        END {if (files!=count || !complete() || read_bytes!=bytes) exit 1}' "$@") || return 1
    # A manifest can name the same directory through a different ancestor.
    while IFS= read -r entry; do
        [ -n "$entry" ] || continue
        parent=${entry%/*}
        [ -x "${parent:-/}" ] && [ ! "$entry" -ef "$path" ] || return 1
    done <<MATCHES
$matches
MATCHES
)

deb_installed_packages() {
    local db dir
    db=$(deb_kiss_db) || return 1
    [ -r "$db" ] && [ -x "$db" ] || return 1
    for dir in "$db"/*; do
        [ -d "$dir" ] || continue
        [ -r "$dir/version" ] || return 1
        printf '%s\n' "${dir##*/}"
    done
}

deb_orphans() {
    local db leaves dependencies dir file
    db=$(deb_kiss_db)
    [ "${pkg_db:-var/db/kiss/installed}" = var/db/kiss/installed ] || return 1
    leaves=$(kiss-orphans) || return 1
    set --
    for dir in "$db"/*; do
        [ -d "$dir" ] && [ -x "$dir" ] || return 1
        file=$dir/depends
        [ -e "$file" ] || continue
        [ -f "$file" ] && [ -r "$file" ] || return 1
        set -- "$@" "$file"
    done
    dependencies=''
    [ "$#" = 0 ] || dependencies=$(awk 'NF {print $1}' "$@") || return 1
    printf '%s\n' "$leaves" | DEB_DEPS="$dependencies" awk '
        BEGIN {n=split(ENVIRON["DEB_DEPS"],a,"\n"); for(i=1;i<=n;i++) dep[a[i]]=1}
        NF && !($0 in dep)'
}

deb_package_version() { awk 'NR==1 && NF==2 {print $1 "-" $2}' "$(deb_kiss_db)/$1/version"; }
deb_native_protection() {
    local db file
    db=$(deb_kiss_db)
    [ -d "$db/kiss" ] || return 0
    set --
    for file in "$db"/*/depends; do
        [ -e "$file" ] || continue
        set -- "$@" "$file"
    done
    [ "$#" = 0 ] || awk '
        {n=split(FILENAME,p,"/"); deps[p[n-1]]=deps[p[n-1]] " " $1}
        function protect(pkg,   n,a,i) {
            if (seen[pkg]++) return
            print pkg
            n=split(deps[pkg],a," "); for(i=1;i<=n;i++) protect(a[i])
        }
        END {protect("kiss")}' "$@"
}

# Read only manifest entries. The final link contributes its own length.
deb_package_sizes() (
    local db pkg file path parent checked root
    db=$(deb_kiss_db)
    root=${KISS_ROOT:-}
    for pkg in $1; do
        deb_pkg_name "$pkg" || continue
        file=$db/$pkg/manifest
        [ -f "$file" ] && [ -r "$file" ] || continue
        {
            set --
            checked=''
            while IFS= read -r path || [ -n "$path" ]; do
                case "$path/" in *'/../'*|*'/./'*|//* ) echo missing; continue ;; esac
                case "$path" in /*/) continue ;; /*) ;; *) echo missing; continue ;; esac
                parent=${path%/*}
                if [ "$parent" != "$checked" ]; then
                    checked=$parent
                    while [ -n "$parent" ]; do
                        if [ -L "$root$parent" ]; then checked=''; break; fi
                        parent=${parent%/*}
                    done
                    if [ -z "$checked" ]; then echo missing; continue; fi
                fi
                set -- "$@" "$root$path"
                if [ "$#" = 96 ]; then stat -c '%d:%i %s %f %h' "$@" || echo missing; set --; fi
            done <"$file" || echo missing
            if [ "$#" -gt 0 ]; then stat -c '%d:%i %s %f %h' "$@" || echo missing; fi
        } | awk -v pkg="$pkg" '
            NF!=4 {bad=1; next}
            $3 ~ /^4/ {next}
            !seen[$1]++ {total+=$2; n++; if ($4>1) links=links "," $1 "=" $2}
            END {if (!bad || n) printf "%s\t%.0f\t%s\t%s\n",pkg,total,bad?"Partial":"Full",links?links:"-"}'
    done
)

deb_native_plan() { return 1; }

deb_owner() {
    local db matches path physical
    db=$(deb_kiss_db)
    case "$1" in *"$deb_nl"*) return 1 ;; esac
    physical=$(CDPATH='' cd -P "${1%/*}/" && pwd -P && printf .) || return 1
    physical=${physical%"$deb_nl."}
    path=${physical%/}/${1##*/}
    matches=$(grep -lFx -- "${path#"${KISS_ROOT:-}"}" "$db"/*/manifest) || {
        [ "$?" = 1 ] && printf 'Unowned\n' && return
        return 1
    }
    case "$matches" in *"$deb_nl"*) return 1 ;; esac
    matches=${matches%/manifest}
    printf '%s\n' "${matches##*/}"
}

deb_cache_roots() { printf '%s\n' "${XDG_CACHE_HOME:-$HOME/.cache}/kiss/bin"; }
deb_archive_id() {
    local file=${1##*/} pkg version
    case "$file" in *@*.tar.gz|*@*.tar.xz|*@*.tar.zst|*@*.tar.bz2|*@*.tar.lz|*@*.tar.lzma) ;; *) return 1 ;; esac
    pkg=${file%%@*}; version=${file#*@}; version=${version%.tar.*}
    deb_pkg_name "$pkg" && deb_version_valid "$version" || return 1
    printf '%s\t%s\tnative\n' "$pkg" "$version"
}
deb_compare_versions() { return 1; }
deb_manager_names='kiss'
deb_work_root() { printf '%s\n' "${KISS_TMPDIR:-${XDG_CACHE_HOME:-$HOME/.cache}/kiss/proc}"; }
deb_source_root() { printf '%s\n' "${XDG_CACHE_HOME:-$HOME/.cache}/kiss/sources"; }
deb_builds() {
    local root dir state gate reason
    root=$(deb_work_root)
    deb_directory "$root" || return 0
    for dir in "$root"/*; do
        [ -d "$dir" ] && [ ! -L "$dir" ] || continue
        case "${dir##*/}" in ''|*[!0-9]*) continue ;; esac
        reason=$(deb_build_state "$dir"); state=${reason%%"$tab"*}; reason=${reason#*"$tab"}
        if [ ! -d "$dir/build" ] || [ -L "$dir/build" ]; then state='Unknown state'; reason='Unrecognized work directory'; fi
        gate=blocked
        [ "$state" != 'Inactive build' ] || gate=review
        deb_file "$dir" "$reason" 'Check current process tree before cleanup' N/A "$state" "$gate"
    done
}

# Compare cached names with installed and configured recipes without sourcing them.
deb_sources() {
    local root dir pkg repos repo file expected complete
    root=$(deb_source_root)
    deb_directory "$root" || return 0
    for dir in "$root"/* "$root"/.[!.]* "$root"/..?*; do
        [ -e "$dir" ] || [ -L "$dir" ] || continue
        pkg=${dir##*/}; expected=''; complete=$deb_db_ok
        if ! deb_pkg_name "$pkg" || [ -L "$dir" ] || [ ! -d "$dir" ]; then
            deb_file "$dir" 'Unrecognized source cache entry' 'Preserve unknown source' N/A 'Unknown state' blocked
            continue
        fi
        set --
        file=$(deb_kiss_db)/$pkg/sources
        [ ! -e "$file" ] || set -- "$file"
        repos=${KISS_PATH:-}:
        while [ -n "$repos" ]; do
            repo=${repos%%:*}; repos=${repos#*:}
            case "$repo" in /*) ;; *) complete=0; continue ;; esac
            [ -r "$repo" ] && [ -x "$repo" ] || { complete=0; continue; }
            [ ! -e "$repo/$pkg/sources" ] || set -- "$@" "$repo/$pkg/sources"
        done
        if [ "$#" -gt 0 ]; then
            expected=$(awk '
                /^[[:space:]]*#/ || !NF {next}
                $1 ~ /:\/\// {
                    n=split($1,a,"/"); dest=$2; sub(/\/+$/,"",dest)
                    name=a[n]; if ($1 ~ /^git\+/) sub(/[@#].*/,"",name)
                    print (dest?dest "/":"") name
                }' "$@") || complete=0
        fi
        [ "$#" -gt 0 ] || complete=0
        deb_source_entries "$dir" ''
    done
}

deb_source_entries() {
    local entry rel state reason gate
    deb_directory "$1" || return 0
    for entry in "$1"/* "$1"/.[!.]* "$1"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        rel=$2${entry##*/}
        gate=blocked; reason='No matching source in available recipes'
        case "$entry" in
            *.part|*.partial|*.download|*.aria2|*.tmp) state='Unknown state'; reason='Possible unfinished download' ;;
            *) case "$deb_nl$expected$deb_nl" in
                *"$deb_nl$rel$deb_nl"*) state='Known source'; reason='Referenced by an installed or configured recipe' ;;
                *"$deb_nl$rel/"*) if [ -d "$entry" ] && [ ! -L "$entry" ]; then
                        deb_source_entries "$entry" "$rel/"; continue
                    fi
                    state='Unknown state' ;;
                *) if [ "$complete" = 1 ] && [ -f "$entry" ] && [ ! -L "$entry" ]; then
                        state='Possibly unused'; [ "$deb_operation" != Idle ] || gate=review
                    else state='Unknown state'; fi ;;
            esac ;;
        esac
        deb_file "$entry" "$reason" "Offline recipes may use this source; package activity: $deb_operation" N/A "$state" "$gate"
    done
}

deb_archive_arch() { [ "$2" = native ]; }
