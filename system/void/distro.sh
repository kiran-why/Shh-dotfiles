# ASCII : https://patorjk.com/software/taag/#p=display&f=Linguaholic+Mini+Block&t=SHH-DOTFILES&x=none&v=4&h=4&w=80&we=false

#  ▄▄█ ▀  ▄▄▄ ▄█▄  ▄ ▄▄  ▄▄     ▄▄▄ █▄▄
# █  █ █ ▀▀▄▄  █   █▀   █  █   ▀▀▄▄ █  █
#  ▀▀▀ ▀ ▀▀▀    ▀▀ ▀     ▀▀  ▀ ▀▀▀  ▀  ▀
# What only Void has (musl, runit): xbps, runit services, the login.
#
# Loaded after lib.sh by install.sh, link.sh and shh. Every distro.sh has
# the same functions.

# The groups of the user. _seatd: screen and input for sway (the group of
# Void's seatd). audio, video: the sound card and the GPU (no elogind).
seat_groups=_seatd,audio,video
# The sites for the internet check. https, not ping: ICMP is often
# blocked. A few of them, as one can be down or blocked.
online_sites='https://voidlinux.org https://github.com'
pkg_remove='sudo xbps-remove -R'
build_tools='xbps-query xbps-install'
pkg_query=xbps-query
# The root commands of power_run, for the sudoers rule (install.sh).
# "" means no arguments.
power_cmds='/usr/bin/poweroff "", /usr/bin/reboot "", /usr/bin/zzz ""'

# Power off, reboot or suspend (scripts/power).
#
# 'sudo -n' fails instead of asking for a password. zzz prints "Zzzz...".
power_run() {
    case "$1" in
        suspend) sudo -n /usr/bin/zzz >/dev/null ;;
        *)       sudo -n "/usr/bin/$1" ;;
    esac
}

# Stop when this system can't take the setup.
distro_check() {
    [ -d /var/service ] && command -v sv >/dev/null || error "runit is not the init system here"

    case "$(xbps-uhelper arch 2>/dev/null)" in
        *-musl) ;;
        *)      warn "this setup is tested on Void musl only" ;;
    esac

    # Both drive the wifi card, and this setup uses iwd.
    if [ -e /var/service/wpa_supplicant ]; then
        warn "wpa_supplicant is on, it fights with iwd over wifi"
        info "turn it off: sudo rm /var/service/wpa_supplicant"
    fi
    # The handler.sh of Void's acpid suspends on a closed lid as root, with
    # no screen lock.
    if [ -e /var/service/acpid ]; then
        warn "acpid is on, it suspends on a closed lid without the screen lock"
        info "turn it off: sudo rm /var/service/acpid"
    fi
    if [ -e /var/service/elogind ]; then
        warn "elogind is on, this setup uses seatd instead"
        info "turn it off: sudo rm /var/service/elogind"
    fi
}

# █▀▀▄ ▄▀▀▄ ▄▀▀▀ █ ▄▀ ▄▀▀▄ ▄▀▀▀ █▀▀▀ ▄▀▀▀
# █▀▀  █▀▀█ █    █▀▄  █▀▀█ █ ▀█ █▀▀   ▀▀▄
# ▀    ▀  ▀  ▀▀▀ ▀  ▀ ▀  ▀  ▀▀▀ ▀▀▀▀ ▀▀▀

pkg_installed() {
    xbps-query "$1" >/dev/null 2>&1
}

# Install a package: pkg_install TAG PKG (no tags on Void).
#
# '</dev/null' keeps xbps from reading the rest of our list. An old xbps
# refuses to install anything until it updates itself. That happens on a
# fresh system, when 'shh config' installs fzf.
pkg_install() {
    local rc
    sudo xbps-install -y "$2" </dev/null && return 0
    rc=$?
    # EBUSY requires an XBPS upgrade, ENOTSUP an initial repository sync.
    case "$rc" in 16|95) ;; *) return "$rc" ;; esac
    sudo xbps-install -Suy xbps </dev/null && sudo xbps-install -y "$2" </dev/null
}

# Check that a package exists ('--check'): 0 found, 1 not found.
pkg_exists() {
    xbps-query -R "$2" >/dev/null 2>&1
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

# Update the package manager and the system, before any package.
#
# xbps goes first: while it is old, 'xbps-install -u' refuses to update
# anything else.
distro_prepare() {
    step "system update"
    sudo xbps-install -Suy xbps </dev/null || error "cannot update xbps (no internet?)"
    sudo xbps-install -uy </dev/null || error "system update failed"
    ok "system updated"
}

# Skip the VMware clipboard: the clipway fork of open-vm-tools is not
# packaged for Void.
vmware_clipboard() {
    [ "$hardware" != vmware ] || info "VMware clipboard: not packaged for Void, skipped"
}

# ▄▀▀▀ █▀▀▀ █▀▀▄ █   █ ▀█▀ ▄▀▀▀ █▀▀▀ ▄▀▀▀
#  ▀▀▄ █▀▀  █▀█  ▀▄ ▄▀  █  █    █▀▀   ▀▀▄
# ▀▀▀  ▀▀▀▀ ▀  ▀   ▀   ▀▀▀  ▀▀▀ ▀▀▀▀ ▀▀▀

# Turn services on and off: svc_apply ON OFF.
#
# A runit service is on while /var/service/NAME links to /etc/sv/NAME:
# runsvdir starts it within 5 s and at every boot. Without the link
# runsvdir stops it.
svc_apply() {
    local svc
    for svc in $1; do
        [ -d "/etc/sv/$svc" ] || error "no service $svc in /etc/sv"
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
# child. Its log/ is a child too (Void gives every service one), so the
# logger does not count.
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
    # 'pgrep -l' prints "PID NAME" lines, 'grep -v' finds one that is not a
    # logger.
    pgrep -l -P "$pid" | grep -qvE ' (vlogger|svlogd)$' || { echo " down"; return 1; }
}

# Start or stop a service now, till the reboot (settings > Svc).
#
# runit has no dependencies: with dbus off iwd fails and restarts.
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

# The consoles nobody uses, turned off by svc_apply. tty1 runs sway, tty2
# stays for repairs.
svc_unused='agetty-tty3 agetty-tty4 agetty-tty5 agetty-tty6'

# The vpn service (scripts/vpn): our own, run as root. The sing-box
# service of the package runs as _sing_box and can't read the root-only
# config.
vpn_svc=shh-vpn

# Make the service that runs the command '$1'.
#
# runit knows it after this, but a "down" file keeps it from starting at
# boot (vpn > Start at boot removes the file). The log/ is like the one
# of Void's own services (vlogger to syslog). Without it sing-box writes
# over the login prompt.
vpn_setup() {
    sudo sh -s -- "$1" <<'EOF' || error "cannot make the runit service shh-vpn"
set -e
mkdir -p /etc/sv/shh-vpn/log
printf '%s\n' '#!/bin/sh' 'exec 2>&1' "exec $1" >/etc/sv/shh-vpn/run
printf '%s\n' '#!/bin/sh' 'exec vlogger -t shh-vpn -p daemon' >/etc/sv/shh-vpn/log/run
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

# Set up the login session: XDG_RUNTIME_DIR at login (sway won't start
# without it) and ALSA through PipeWire.
session_setup() {
    # Void's system-login already has the line, and dumb_runtime_dir brings
    # the module.
    if grep -q pam_dumb_runtime_dir /etc/pam.d/system-login; then
        info "dumb_runtime_dir: XDG_RUNTIME_DIR at login"
    else
        warn "no pam_dumb_runtime_dir in /etc/pam.d/system-login, sway needs XDG_RUNTIME_DIR"
    fi

    # ALSA programs play through pipewire (Void handbook: PipeWire).
    local conf
    sudo mkdir -p /etc/alsa/conf.d
    for conf in 50-pipewire.conf 99-pipewire-default.conf; do
        [ -e "/etc/alsa/conf.d/$conf" ] ||
            sudo ln -s "/usr/share/alsa/alsa.conf.d/$conf" /etc/alsa/conf.d/ || error "cannot link $conf"
    done
    info "alsa: through pipewire"
}

# Add the user to GROUPS (comma-separated).
user_groups() {
    sudo usermod -aG "$1" "$USER"
}

# Set the login shell of the user.
user_shell() {
    sudo chsh -s "$1" "$USER"
}

# Print what install.sh changed in the system ('link.sh --uninstall').
distro_undo() {
    echo "  packages   packages/*.csv        sudo xbps-remove -R NAME"
    echo "  services   services.txt          sudo rm /var/service/NAME"
    echo "  shell      zsh                   chsh -s /bin/bash"
    echo "  groups     _seatd, audio, video  sudo gpasswd -d $(id -un) GROUP"
    echo "  /etc       dhcpcd.conf (denyinterfaces wl*), iwd/main.conf, modprobe.d/nobeep.conf,"
    echo "             alsa/conf.d (pipewire links), sudoers.d/shh-power (poweroff, reboot, zzz):"
    echo "             sudo rm /etc/sudoers.d/shh-power; older versions of some are next to them as FILE.bak-DATE"
    echo "  without seatd or dumb_runtime_dir sway will not start"
}

deb_package_class=Orphan
deb_base_packages='coreutils sudo opendoas eudev util-linux efibootmgr dosfstools e2fsprogs base-system base-files base-voidstrap base-devel xbps musl glibc runit void-runit linux linux-firmware grub dracut gcc make binutils'
deb_package_reason='XBPS orphan; automatically installed dependency'
deb_xbps_names() {
    local versions
    versions=$(xbps-query "$1") || return 1
    [ -z "$versions" ] || printf '%s\n' "$versions" | xargs -n 64 xbps-uhelper getpkgname
}
deb_installed_packages() {
    local rows versions
    rows=$(xbps-query -l) || return 1
    versions=$(printf '%s\n' "$rows" | awk -v mode="${1:-}" '
        NF && (NF<2 || ($1!="ii" && (mode!="observe" || $1 !~ /^(hr|uu)$/))) {exit 1}
        NF {print $2}') || return 1
    [ -n "$versions" ] || return 0
    printf '%s\n' "$versions" | xargs -n 64 xbps-uhelper getpkgname
}
deb_orphans() { deb_xbps_names -O; }
deb_leaf_packages() (
    local manual pkg reverse
    manual=$(deb_xbps_names -m) || return 1
    set -f
    for pkg in $manual; do
        deb_pkg_name "$pkg" || return 1
        reverse=$(xbps-query -X "$pkg") || return 1
        [ -n "$reverse" ] || printf '%s\n' "$pkg"
    done
)
deb_native_protection() {
    local deps
    deb_xbps_names -H && deb_xbps_names -m || return 1
    case "$deb_nl$deb_installed$deb_nl" in *"${deb_nl}xbps$deb_nl"*) ;; *) return 0 ;; esac
    deps=$(xbps-query --fulldeptree -x xbps) || return 1
    [ -z "$deps" ] || printf '%s\n' "$deps" | xargs -n 64 xbps-uhelper getpkgname
}
deb_package_version() { local v; v=$(xbps-query -p pkgver "$1") || return 1; printf '%s\n' "${v#"$1-"}"; }
deb_native_package_state() { xbps-query -p state "$1"; }
deb_owner() {
    local rows
    rows=$(xbps-query -o "$1") || return 1
    local owner
    owner=$(DEB_PATH="$1" awk '{
        i=index($0,": "); if (!i) next
        path=substr($0,i+2); sub(/ [(](regular file|configuration file)[)]$/, "", path)
        if (path==ENVIRON["DEB_PATH"]) {owner=substr($0,1,i-1); count++}
    } END {if (count!=1) exit 1; print owner}' <<ROWS
$rows
ROWS
) || return 1
    xbps-uhelper getpkgname "$owner"
}
deb_native_plan() {
    local rows versions pkgver name version
    rows=$(xbps-remove -nR -- "$@") || return 1
    versions=$(printf '%s\n' "$rows" | awk 'NF!=6 || $2!="remove" || $5 !~ /^[0-9]+$/ || $6 !~ /^[0-9]+$/ {exit 1} {print $1}') || return 1
    while IFS= read -r pkgver; do
        name=$(xbps-uhelper getpkgname "$pkgver") && version=$(xbps-uhelper getpkgversion "$pkgver") || return 1
        [ "$pkgver" = "$name-$version" ] || return 1
        printf '%s=%s\n' "$name" "$version"
    done <<VERSIONS
$versions
VERSIONS
}

deb_native_database_stamp() (
    [ -z "${XBPS_ARCH:-}${XBPS_TARGET_ARCH:-}" ] || return 1
    sha256sum /var/db/xbps/pkgdb-0.38.plist
)

# Enable only an XBPS and sudo transport verified on the target system.
deb_native_removal_available() { return 1; }
deb_native_remove() {
    exec env -i PATH=/usr/bin:/bin LC_ALL=C /usr/bin/sudo -n -- /usr/bin/xbps-remove -R -r / -- "$@"
}
deb_manager_names='xbps-install xbps-remove xbps-reconfigure xbps-rindex xbps-src'
deb_cache_roots() {
    local config
    config=$(LC_ALL=C xbps-query -d -l 2>&1 >/dev/null) || return 1
    printf '%s\n' "$config" | awk '
        /Processing configuration directory:/ {loaded=1}
        /: cachedir set to / {sub(/^.*: cachedir set to /,""); path=$0}
        /: rootdir set to / {sub(/^.*: rootdir set to /,""); root=$0}
        END {
            if (!loaded) exit 1
            if (!path) path="var/cache/xbps"
            if (path !~ /^\//) {sub(/\/$/,"",root);path=root "/" path}
            print path
        }'
}
deb_archive_id() {
    local pkgver name version arch
    case "$1" in *.xbps) ;; *) return 1 ;; esac
    pkgver=$(xbps-uhelper binpkgver "${1##*/}") && arch=$(xbps-uhelper binpkgarch "${1##*/}") &&
        name=$(xbps-uhelper getpkgname "$pkgver") && version=$(xbps-uhelper getpkgversion "$pkgver") || return 1
    printf '%s\t%s\t%s\n' "$name" "$version" "$arch"
}
deb_compare_versions() {
    local rc=0
    xbps-uhelper cmpver "$1" "$2" || rc=$?
    case "$rc" in 255) echo -1 ;; 0|1) echo "$rc" ;; *) return 1 ;; esac
}
deb_package_sizes() {
    local pkg size
    for pkg in $1; do
        deb_pkg_name "$pkg" || continue
        size=$(xbps-query -p installed_size "$pkg") || continue
        case "$size" in
            *[KMGTPE]B) case "$size" in *[!0-9.KMGTPEB]*) continue ;; esac
                printf '%s\t%s\tRounded\n' "$pkg" "$size"; continue ;;
            *B) size=${size%B} ;;
        esac
        case "$size" in ''|*[!0-9]*) continue ;; esac
        printf '%s\t%s\tFull\n' "$pkg" "$size"
    done
}
deb_builds() { deb_notice 'NOT TESTED: no verified temporary build root'; }

deb_archive_arch() { local arch; arch=$(xbps-query -p architecture "$1") && [ "$2" = "$arch" ]; }
