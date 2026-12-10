# ASCII : https://patorjk.com/software/taag/#p=display&f=Linguaholic+Mini+Block&t=SHH-DOTFILES&x=none&v=4&h=4&w=80&we=false

#  ▄▄█ ▀  ▄▄▄ ▄█▄  ▄ ▄▄  ▄▄     ▄▄▄ █▄▄
# █  █ █ ▀▀▄▄  █   █▀   █  █   ▀▀▄▄ █  █
#  ▀▀▀ ▀ ▀▀▀    ▀▀ ▀     ▀▀  ▀ ▀▀▀  ▀  ▀
# What only Artix has (s6): pacman, the AUR, s6 services, the login.
#
# Loaded after lib.sh by install.sh, link.sh and shh. Every distro.sh has
# the same functions.

# The groups of the user. seat: screen and input for sway. audio: the
# sound card (no elogind). video: the screen brightness.
seat_groups=seat,audio,video
# The sites for the internet check. https, not ping: ICMP is often
# blocked. A few of them, as one can be down or blocked.
online_sites='https://artixlinux.org https://archlinux.org https://github.com'
pkg_remove='sudo pacman -Rs'
build_tools='pacman makepkg cc make'
pkg_query=pacman
# The root commands of power_run, for the sudoers rule (install.sh).
#
# "" means no arguments. Artix has no zzz: suspend is "mem" written to
# /sys/power/state.
power_cmds='/usr/bin/poweroff "", /usr/bin/reboot "", /usr/bin/tee /sys/power/state'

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
    command -v s6-rc >/dev/null || error "s6 is not the init system here"

    # seatd-s6 and elogind-s6 conflict, and 'pacman --noconfirm' can't swap
    # them.
    if pkg_installed elogind-s6; then
        warn "elogind-s6 is installed, this setup uses seatd instead"
        info "swap it: sudo pacman -S seatd-s6  (answer y to remove elogind-s6)"
        error "replace elogind-s6 with seatd-s6, then run install.sh again"
    fi

    # An old install guide started dhcpcd from rc.local. The s6 service does
    # it now.
    if grep -q '^[[:space:]]*dhcpcd' /etc/s6/rc.local 2>/dev/null; then
        warn "/etc/s6/rc.local starts dhcpcd too, comment that line out"
    fi
}

# █▀▀▄ ▄▀▀▄ ▄▀▀▀ █ ▄▀ ▄▀▀▄ ▄▀▀▀ █▀▀▀ ▄▀▀▀
# █▀▀  █▀▀█ █    █▀▄  █▀▀█ █ ▀█ █▀▀   ▀▀▄
# ▀    ▀  ▀  ▀▀▀ ▀  ▀ ▀  ▀  ▀▀▀ ▀▀▀▀ ▀▀▀

pkg_installed() {
    pacman -Qq "$1" >/dev/null 2>&1
}

# Install a package from the AUR.
#
# paru shows every PKGBUILD for review unless told not to. '</dev/null'
# keeps the helper from reading the rest of a list we loop over.
aur_install() {
    local helper review=''
    helper=$(setting aur_helper yay)
    [ "$helper" != paru ] || review=--skipreview
    "$helper" -S --needed --noconfirm $review "$1" </dev/null
}

# Install a package: pkg_install TAG PKG. An empty tag is pacman, A is
# the AUR.
pkg_install() {
    # '</dev/null' keeps pacman from reading the rest of our list.
    case "$1" in
        A) aur_install "$2" ;;
        *) sudo pacman -S --needed --noconfirm "$2" </dev/null ;;
    esac
}

# Check if a package is in Arch [extra]. pacman can't tell before
# distro_prepare.
in_arch() {
    curl -s -m 10 "https://archlinux.org/packages/search/json/?name=$1&repo=Extra" |
        grep -q '"pkgname"'
}

# Check that a package exists ('--check'): 0 found, 1 not found, 2 can't
# tell yet. Prints a note for the message.
pkg_exists() {
    local helper
    helper=$(setting aur_helper yay)
    if [ "$1" = "A" ] && ! command -v "$helper" >/dev/null; then
        echo "no $helper yet"
        return 2
    fi
    case "$1" in
        A) "$helper" -Si "$2" >/dev/null 2>&1 ;;
        *) pacman -Si "$2" >/dev/null 2>&1 ;;
    esac && return 0

    if [ "$1" != "A" ] && ! grep -q '^\[extra\]' /etc/pacman.conf && in_arch "$2"; then
        echo "arch [extra], install.sh enables it"
        return 0
    fi
    return 1
}

# Print the packages that are not installed ('pacman -T' knows provides).
pkg_missing() {
    pacman -T "$@" || true
}

# Print the packages that are installed (with no names: all of them).
pkg_leftovers() {
    pacman -Qq "$@" 2>/dev/null | tr '\n' ' ' || true
}

tweak_pacman() {
    step "pacman and makepkg settings"

    if [ "$(setting pacman yes)" = no ]; then
        info "skipped (shh config)"
        return 0
    fi

    sudo sed -i 's/^#Color$/Color/' /etc/pacman.conf
    sudo sed -Ei 's/^#?(ParallelDownloads).*/\1 = 5/' /etc/pacman.conf
    # Build AUR packages on all CPU cores.
    sudo sed -i "s/^#\?MAKEFLAGS=.*/MAKEFLAGS=\"-j$(nproc)\"/" /etc/makepkg.conf

    ok "Color, ParallelDownloads = 5, MAKEFLAGS = -j$(nproc)"
}

enable_arch_repos() {
    step "arch repositories"

    sudo pacman -S --needed --noconfirm artix-archlinux-support </dev/null ||
        error "cannot install artix-archlinux-support"

    # Arch [extra] goes after the Artix repos.
    if ! grep -q '^\[extra\]' /etc/pacman.conf; then
        printf '\n[extra]\nInclude = /etc/pacman.d/mirrorlist-arch\n' |
            sudo tee -a /etc/pacman.conf >/dev/null
        info "added [extra] to /etc/pacman.conf"
    fi

    sudo pacman-key --populate archlinux
    sudo pacman -Syu --noconfirm </dev/null || error "system update failed"
    ok "arch [extra] enabled, system updated"
}

install_aur_helper() {
    local helper
    helper=$(setting aur_helper yay)
    step "AUR helper: $helper"

    # The other helper is left over after a switch in 'shh config'.
    local other
    for other in yay paru; do
        [ "$other" = "$helper" ] || ! pkg_installed "$other-bin" ||
            info "$other-bin is not needed anymore: sudo pacman -Rs $other-bin"
    done

    if command -v "$helper" >/dev/null; then
        ok "already installed"
        return
    fi

    sudo pacman -S --needed --noconfirm git base-devel </dev/null ||
        error "cannot install git and base-devel"

    # The '-bin' package is prebuilt: no need to compile Go (yay) or Rust
    # (paru).
    local build_dir
    build_dir=$(mktemp -d)
    git clone --depth 1 "https://aur.archlinux.org/$helper-bin.git" "$build_dir" ||
        error "cannot download $helper"
    (cd "$build_dir" && makepkg -si --noconfirm </dev/null) ||
        error "cannot build $helper"
    rm -rf "$build_dir"

    ok "$helper installed"
}

# Set up the package manager and the repos, before any package.
distro_prepare() {
    tweak_pacman
    enable_arch_repos
    install_aur_helper
}

# Share the clipboard between VMware and the VM ('$hardware': install.sh).
# https://github.com/krisztianfekete/clipway
vmware_clipboard() {
    step "VMware clipboard support"

    if [ "$hardware" != vmware ]; then
        info "not running in VMware, skipping"
        return 0
    fi

    if command -v vmtoolsd >/dev/null 2>&1 && pkg_installed open-vm-tools-clipway; then
        ok "already present"
        return 0
    fi

    local log="$HOME/.local/state/shh/aur-open-vm-tools-clipway.log"
    mkdir -p "$(dirname "$log")"

    info "VMware detected, installing open-vm-tools-clipway (building from AUR)..."
    info "This might take some time so don't panic!"
    if aur_install open-vm-tools-clipway >"$log" 2>&1; then
        ok "open-vm-tools-clipway installed"
    else
        warn "failed to install open-vm-tools-clipway (optional) - see $log"
    fi
}

# ▄▀▀▀ █▀▀▀ █▀▀▄ █   █ ▀█▀ ▄▀▀▀ █▀▀▀ ▄▀▀▀
#  ▀▀▄ █▀▀  █▀█  ▀▄ ▄▀  █  █    █▀▀   ▀▀▄
# ▀▀▀  ▀▀▀▀ ▀  ▀   ▀   ▀▀▀  ▀▀▀ ▀▀▀▀ ▀▀▀

# Turn services on and off: svc_apply ON OFF.
#
# ON: enable, commit, live install, start. They also start at boot. OFF
# (turned off in 'shh config') is disabled and stopped if it is on. A
# one-time "unable to chdir to <svc>-srv" after it is harmless.
svc_apply() {
    local svc disabled=''
    for svc in $1; do
        sudo s6 set enable "$svc" || error "cannot enable $svc"
        info "enabled $svc"
    done
    for svc in $2; do
        # A tty is a single longrun, with no '-srv'.
        s6 set status 2>/dev/null | grep -Eqx "$svc(-srv)?/active" || continue
        sudo s6 set disable "$svc" || error "cannot disable $svc"
        info "disabled $svc"
        disabled="$disabled $svc"
    done

    # '-f': after the clock went back (chrony steps it) commit took the db
    # for up to date.
    sudo s6 set commit -f || error "s6 set commit failed"
    sudo s6 live install || error "s6 live install failed"
    # 'live install' only swaps the db. Services new to it stay down until
    # the reboot.
    sudo s6 live start $1 || error "cannot start the services"
    [ -z "$disabled" ] || sudo s6 live stop $disabled || warn "cannot stop$disabled"
}

# Check a service for 'shh doctor': 0 up, 1 down (prints the parts down),
# 2 unknown to s6, 3 can't read the state.
#
# Every part must be up (iwd is iwd-srv and iwd-log).
svc_check() {
    local active parts part down=''
    # The network doctor supplies a bounded runner; its 125 means already reported.
    local query=${2:-command}
    active=$("$query" s6-rc -a list 2>/dev/null) || {
        [ "$?" = 125 ] && [ "$query" != command ] && return 125
        return 3
    }
    parts=$("$query" s6-rc list "$1" 2>/dev/null) || {
        [ "$?" = 125 ] && [ "$query" != command ] && return 125
        return 2
    }
    for part in $parts; do
        printf '%s\n' "$active" | grep -qxF "$part" || down="$down $part"
    done
    [ -z "$down" ] || { echo "$down"; return 1; }
}

# Start or stop a service now, till the reboot (settings > Svc).
#
# s6-rc also stops what needs the service (dbus: iwd, bluetoothd) and
# starts what the service needs.
svc_ctl() {
    sudo s6 live "$1" "$2" >/dev/null
}

# Print every service, one per line (settings > Svc > All).
#
# A one-time boot step is printed as "NAME boot": stopping one takes
# down all that needs it. NAME-srv and NAME-log are one service, and the
# 's6rc-*' ones are s6-rc's own.
svc_list() {
    s6-rc-db list longruns | sed '/^s6rc-/d; /-log$/d; s/-srv$//' | sort
    s6-rc-db list oneshots | sort | sed 's/$/ boot/'
}

# The consoles nobody uses, turned off by svc_apply. tty1 runs sway, tty2
# stays for repairs.
svc_unused='tty3 tty4 tty5 tty6 ttyS'

# The vpn service (scripts/vpn): our own s6 service sing-box.
vpn_svc=sing-box

# Make the service that runs the command '$1'.
#
# Our own services go in /etc/s6/adminsv (storelist in
# /etc/s6-frontend.conf). The log part is like the one of dhcpcd-s6. s6
# knows the service after this, but does not start it at boot.
vpn_setup() {
    sudo sh -s -- "$1" <<'EOF' || error "cannot make the s6 service sing-box"
set -e
srv=/etc/s6/adminsv/sing-box-srv log=/etc/s6/adminsv/sing-box-log
mkdir -p "$srv" "$log"
echo longrun >"$srv/type"
echo sing-box-log >"$srv/producer-for"
printf '%s\n' '#!/bin/execlineb -P' 'fdmove -c 2 1' "exec $1" >"$srv/run"
echo longrun >"$log/type"
echo sing-box-srv >"$log/consumer-for"
echo sing-box >"$log/pipeline-name"
echo 3 >"$log/notification-fd"
cat >"$log/run" <<'LOG'
#!/bin/execlineb -P
ifelse { test -w /var/log } {
	foreground { install -d -o s6log -g s6log /var/log/sing-box }
	s6-setuidgid s6log exec -c s6-log -d3 -b -- n3 s2000000 T /var/log/sing-box
}
foreground { install -d -o s6log -g s6log /run/log/sing-box }
s6-setuidgid s6log exec -c s6-log -d3 -b -- n3 s2000000 T /run/log/sing-box
LOG
chmod 755 "$srv/run" "$log/run"
s6 repository sync
s6 set commit -f
s6 live install
EOF
}

# Start, stop or restart the vpn.
vpn_ctl() {
    sudo s6 live "$1" sing-box >/dev/null
}

# Check if the vpn starts at boot.
vpn_boot() {
    s6 set status 2>/dev/null | grep -qx 'sing-box-srv/active'
}

# Make the vpn start at boot, or not: vpn_boot_set yes | no.
vpn_boot_set() {
    local how=disable
    [ "$1" != yes ] || how=enable
    sudo sh -c "s6 set $how sing-box && s6 set commit -f && s6 live install" >/dev/null
}

# ▄▀▀▀ █▀▀▀ ▄▀▀▀ ▄▀▀▀ ▀█▀ ▄▀▀▄ █▄  █
#  ▀▀▄ █▀▀   ▀▀▄  ▀▀▄  █  █  █ █ ▀▄█
# ▀▀▀  ▀▀▀▀ ▀▀▀  ▀▀▀  ▀▀▀  ▀▀  ▀   ▀

# Set up the login session: XDG_RUNTIME_DIR at login. sway won't start
# without it (elogind did it before).
session_setup() {
    if ! grep -q pam_rundir /etc/pam.d/system-login; then
        echo 'session    optional   pam_rundir.so' |
            sudo tee -a /etc/pam.d/system-login >/dev/null
    fi
    info "pam_rundir: XDG_RUNTIME_DIR at login"
}

# Add the user to GROUPS (comma-separated).
user_groups() {
    sudo usermod -aG "$1" "$USER"
}

# Set the login shell of the user.
user_shell() {
    sudo chsh -s "$1" "$USER"
}

# Print the lines of this distro in shh config > settings (line, yes_no:
# shh).
distro_choices() {
    line aur_helper '' 'aur helper' "$(setting aur_helper yay) >"
}

distro_settings() {
    yes_no pacman 'Pacman colors and parallel downloads, AUR builds on all cpu cores'
}

# Print the value picked on a line of this distro in 'shh config'
# (choose: shh). Returns 1 when the line is not ours.
distro_act() {
    case "$1" in
        aur_helper) choose 'aur helper' "yay${tab}yay
paru${tab}paru" ;;
        *)          return 1 ;;
    esac
}

# Print what install.sh changed in the system ('link.sh --uninstall').
distro_undo() {
    echo "  packages   packages/*.csv        sudo pacman -Rs NAME"
    echo "  services   services.txt          sudo s6 set disable NAME, sudo s6 set commit -f, sudo s6 live install"
    echo "  shell      zsh                   chsh -s /bin/bash"
    echo "  groups     seat, audio           sudo gpasswd -d $(id -un) GROUP"
    echo "  /etc       pam.d/system-login (pam_rundir), dhcpcd.conf (denyinterfaces wl*),"
    echo "             iwd/main.conf, modprobe.d/nobeep.conf, pacman.conf, makepkg.conf;"
    echo "             sudoers.d/shh-power (poweroff, reboot, sleep): sudo rm /etc/sudoers.d/shh-power;"
    echo "             older versions of some are next to them as FILE.bak-DATE"
    echo "  without seatd or pam_rundir sway will not start"
}

deb_package_class=Orphan
deb_base_packages='sudo opendoas eudev udev s6-linux-init artix-s6 efibootmgr dosfstools e2fsprogs util-linux base base-devel pacman glibc filesystem bash coreutils linux linux-firmware grub mkinitcpio s6 s6-rc gcc make binutils'
deb_package_reason='Dependency with no required or optional consumers'
deb_installed_packages() { pacman -Qq; }
deb_pacman_names() {
    local result rc
    result=$(pacman "$1" 2>&1) || {
        rc=$?
        [ "$rc" = 1 ] && [ -z "$result" ] && [ -n "$deb_installed" ] && return 0
        return 1
    }
    printf '%s\n' "$result"
}
deb_orphans() { deb_pacman_names -Qdtq; }
deb_leaf_packages() { deb_pacman_names -Qetq; }
deb_package_version() {
    local result
    result=$(pacman -Q -- "$1") || return 1
    printf '%s\n' "${result#* }"
}
deb_owner() {
    local result
    result=$(LC_ALL=C pacman -Qqo -- "$1" 2>&1) || {
        [ "$result" = "error: No package owns $1" ] || return 1
        result=Unowned
    }
    printf '%s\n' "$result"
}
deb_native_protection() (
    local db patterns pattern pkg
    patterns=$(pacman-conf HoldPkg) || return 1
    (
        set -f
        for pattern in $patterns; do
            for pkg in $deb_installed; do
                case "$pkg" in $pattern) printf '%s\n' "$pkg" ;; esac
            done
        done
    ) || return 1
    deb_pacman_names -Qeq || return 1
    case "$deb_nl$deb_installed$deb_nl" in *"${deb_nl}pacman$deb_nl"*) ;; *) return 0 ;; esac
    db=$(pacman-conf DBPath) || return 1
    set +f
    awk '
        /^%/ {field=$0; next} !NF {next}
        field=="%NAME%" {pkg=$0; providers[pkg]=providers[pkg] " " pkg}
        field=="%PROVIDES%" {sub(/[<>=].*/,""); providers[$0]=providers[$0] " " pkg}
        field=="%DEPENDS%" {sub(/[<>=].*/,""); deps[pkg]=deps[pkg] " " $0}
        function protect(p,   a,b,n,m,i,j) {
            if (seen[p]++) return
            print p
            n=split(deps[p],a," ")
            for(i=1;i<=n;i++) {
                m=split(providers[a[i]],b," "); if(!m) bad=1
                for(j=1;j<=m;j++) protect(b[j])
            }
        }
        END {protect("pacman"); if (bad || !providers["pacman"]) exit 1}' "$db"/local/*/desc
)
deb_native_plan() { pacman -Rsp --print-format '%n=%v' -- "$@"; }

deb_native_database_stamp() (
    local db hashes
    [ "$(pacman-conf RootDir)" = / ] || return 1
    db=$(pacman-conf DBPath) && [ "${db%/}" = /var/lib/pacman ] || return 1
    set +f
    hashes=$(sha256sum "$db"/local/*/desc) || return 1
    printf '%s\n' "$hashes" | sha256sum
)

# Enable only a pacman and sudo transport verified on the target system.
deb_native_removal_available() { return 1; }
deb_native_remove() {
    exec env -i PATH=/usr/bin:/bin LC_ALL=C /usr/bin/sudo -n -- \
        /usr/bin/pacman -Rs --root / --dbpath /var/lib/pacman --color never -- "$@"
}
deb_manager_names='pacman makepkg yay paru'
deb_cache_roots() { pacman-conf CacheDir; }
deb_archive_id() {
    local info
    case "$1" in *.pkg.tar|*.pkg.tar.*) ;; *) return 1 ;; esac
    info=$(LC_ALL=C pacman -Qip -- "$1") || return 1
    printf '%s\n' "$info" | awk -F ' *: +' '
        $1=="Name" {n=$2} $1=="Version" {v=$2} $1=="Architecture" {a=$2}
        END {if (!n || !v || !a) exit 1; print n "\t" v "\t" a}'
}
deb_compare_versions() { vercmp "$1" "$2"; }
deb_package_sizes() {
    local db
    db=$(pacman-conf DBPath) || return 1
    [ -n "$db" ] && [ -d "$db/local" ] || return 1
    awk '/^%NAME%$/ {getline name} /^%SIZE%$/ {if (getline && $0 ~ /^[0-9]+$/) print name "\t" $0 "\tFull"}' "$db"/local/*/desc
}
deb_builds() { deb_notice 'NOT TESTED: no verified temporary build root'; }

deb_archive_arch() { local arch; arch=$(pacman-conf Architecture) && { [ "$2" = any ] || [ "$2" = "$arch" ]; }; }

deb_manager_locked() {
    local db
    db=$(pacman-conf DBPath) && [ -d "$db" ] || return 2
    [ -e "$db/db.lck" ]
}
