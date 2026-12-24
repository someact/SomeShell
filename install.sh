#!/usr/bin/env bash
# SomeShell installer for Arch-based systems (x86_64 and aarch64).
#
#   ./install.sh               set this machine up, or bring it up to date
#   ./install.sh <step...>     only these steps:
#                              packages fonts settings builds links services
#                              colors login start
#   ./install.sh --check       report what is missing, change nothing
#   ./install.sh --dry-run     show what would run, change nothing
#   ./install.sh --rollback    remove the links, put the old configs back
#   ./install.sh --yes         answer yes to every question
#
# Safe to run again: what is already done is skipped. A config in the way is
# moved to <name>.pre-someshell, never deleted, and noted in
# ~/.local/state/someshell/install.tsv for --rollback.
set -euo pipefail

REPO=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
# matugen's outputs and the shell use these fixed folders under $HOME
CONFIG=$HOME/.config
STATE=$HOME/.local/state/someshell
LIBDIR=$HOME/.local/lib/someshell
FONTS=$HOME/.local/share/fonts/someshell
MANIFEST=$STATE/install.tsv
SUFFIX=.pre-someshell
MITR_URL=https://raw.githubusercontent.com/google/fonts/main/ofl/mitr
MIN_HYPRLAND=0.56

STEPS=(packages fonts settings builds links services colors login start)
LINKS=(
    "hypr|$CONFIG/hypr"
    "matugen|$CONFIG/matugen"
    "shell|$CONFIG/quickshell/someshell"
    "fontconfig/60-someshell-mitr.conf|$CONFIG/fontconfig/conf.d/60-someshell-mitr.conf"
)
# Files matugen writes over: the user's own are kept aside once
WRITTEN=("$CONFIG/gtk-3.0/gtk.css" "$CONFIG/gtk-4.0/gtk.css" "$CONFIG/fuzzel/fuzzel_theme.ini")

# --- Output and questions ----------------------------------------------------

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ok() { printf '  \033[32mok\033[0m    %s\n' "$*"; }
did() { printf '  \033[36mdone\033[0m  %s\n' "$*"; }
note() { printf '  \033[2m-     %s\033[0m\n' "$*"; }
TODO=()
warn() { printf '  \033[33m!\033[0m     %s\n' "$*"; TODO+=("$*"); }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

YES=0 DRY=0 CHECK=0
# Enter means yes. A dry run takes every yes, so it shows the whole path.
ask() {
    ((YES || DRY)) && return 0
    local reply
    read -r -p "  $1 [Y/n] " reply || return 1
    [[ -z $reply || $reply == [Yy]* ]]
}
run() {
    if ((DRY)); then printf '  \033[36mwould\033[0m %s\n' "$*"; else "$@"; fi
}

# --- The machine -------------------------------------------------------------

has() { command -v "$1" >/dev/null 2>&1; }
any() { compgen -G "$1" >/dev/null; }

detect() {
    ARCH=$(uname -m)
    local v
    v=$(cat /sys/class/drm/card*/device/vendor 2>/dev/null | sort -u | tr '\n' ' ') || true
    # The same rule as hypr/scripts/shell.sh: no pin on a hybrid laptop
    ONLY_NVIDIA=0; [[ $v == "0x10de " ]] && ONLY_NVIDIA=1
    BATTERY=0
    local t
    for t in /sys/class/power_supply/*; do
        [[ -e $t/type && $(<"$t/type") == Battery ]] || continue
        # A mouse's or a pen's battery is not the machine's
        [[ -e $t/scope && $(<"$t/scope") == Device ]] || BATTERY=1
    done
    BACKLIGHT=0; any '/sys/class/backlight/*' && BACKLIGHT=1
    BLUETOOTH=0; any '/sys/class/bluetooth/hci*' && BLUETOOTH=1
    # Any connector that is not a built-in panel can take a DDC monitor
    DDC=0; for t in /sys/class/drm/card*-*; do
        case $t in *eDP*|*DSI*|*LVDS*|*Writeback*|*'*'*) ;; *) DDC=1 ;; esac
    done
    TOUCH=0
    for t in /sys/class/input/event*; do
        udevadm info -q property -p "$t" 2>/dev/null | grep -x ID_INPUT_TOUCHSCREEN=1 >/dev/null && TOUCH=1
    done
    QCOM_AUDIO=0
    if grep -s adsp /sys/class/remoteproc/*/name >/dev/null && modinfo qcom_pd_mapper >/dev/null 2>&1; then QCOM_AUDIO=1; fi
    ANDROID=0; [[ $("$REPO/shell/lib/android.sh" check 2>/dev/null || true) == android ]] && ANDROID=1
    LIVE=0
    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && hyprctl version >/dev/null 2>&1; then LIVE=1; fi

    local parts=("$ARCH")
    ((ONLY_NVIDIA)) && parts+=("NVIDIA only")
    ((BATTERY)) && parts+=(battery)
    ((BACKLIGHT)) && parts+=(backlight)
    ((BLUETOOTH)) && parts+=(Bluetooth)
    ((DDC)) && parts+=("external monitor ports")
    ((TOUCH)) && parts+=("touch screen")
    ((QCOM_AUDIO)) && parts+=("Qualcomm audio")
    ((ANDROID)) && parts+=("Android dual boot")
    ((LIVE)) && parts+=("Hyprland is running")
    MACHINE=$(printf '%s, ' "${parts[@]}"); MACHINE=${MACHINE%, }
}

# --- Packages ----------------------------------------------------------------

# Without these the desktop does not work: a missing one stops the install
CORE=(hyprland quickshell matugen hypridle hyprlock hyprsunset
    grim slurp wl-clipboard cliphist imagemagick jq curl perl playerctl
    wireplumber libpulse brightnessctl gnome-keyring fuzzel ydotool libnotify
    xdg-utils xdg-user-dirs diffutils networkmanager polkit upower kitty
    qt6-wayland ttf-material-symbols-variable)

wanted_packages() {
    MORE=(dolphin plasma-integration hyprpicker btop wf-recorder tesseract
        tesseract-data-eng tesseract-data-tha yt-dlp ffmpeg qt6-imageformats
        xdg-desktop-portal-hyprland xdg-desktop-portal-gtk
        # what the builds step needs
        rust cmake ninja pkgconf gcc wayland wayland-protocols mesa lz4
        freetype2 fontconfig quickjs-ng glm libarchive qt6-webengine layer-shell-qt)
    pacman -Qq pulseaudio >/dev/null 2>&1 || MORE+=(pipewire-pulse)
    ((BLUETOOTH)) && MORE+=(bluez bluez-utils bluez-obex)
    ((DDC)) && MORE+=(ddcutil)
    ((ONLY_NVIDIA)) && MORE+=(libva-nvidia-driver)
    # tlp and power-profiles-daemon do the same job and refuse each other
    ((BATTERY)) && ! pacman -Qq tlp >/dev/null 2>&1 && MORE+=(power-profiles-daemon)
    [[ -d /usr/share/icons/Bibata-Modern-Classic ]] || MORE+=(bibata-cursor-theme)
    return 0
}
# pacman -T prints what is not installed; another package that provides it counts
missing() { pacman -T "$@" 2>/dev/null || true; }

aur_helper() { local h; for h in paru yay; do has "$h" && { echo "$h"; return; }; done; return 0; }

step_packages() {
    say "Packages"
    wanted_packages
    local need opt all
    mapfile -t need < <(missing "${CORE[@]}")
    mapfile -t opt < <(missing "${MORE[@]}")
    all=("${need[@]}" "${opt[@]}")
    if ((${#all[@]} == 0)); then ok "all ${#CORE[@]} needed and ${#MORE[@]} other packages"; return; fi
    ((${#need[@]})) && note "needed: ${need[*]}"
    ((${#opt[@]})) && note "for some features: ${opt[*]}"
    if ((CHECK)); then warn "packages missing: ${all[*]}"; return; fi

    if ask "Install them?"; then
        local p repo=() aur=() flags=(--needed) helper
        ((YES)) && flags+=(--noconfirm)
        # A fresh system has no package lists yet
        if ! any '/var/lib/pacman/sync/*.db'; then
            run sudo pacman -Syu "${flags[@]}" \
                || die "could not get the package lists (network or mirrors, see above). Nothing was changed; run ./install.sh again."
        fi
        for p in "${all[@]}"; do
            if pacman -Si "$p" >/dev/null 2>&1; then repo+=("$p")
            # The AUR has a ready-made one; the plain name builds for a long time
            elif [[ $p == bibata-cursor-theme ]]; then aur+=(bibata-cursor-theme-bin)
            else aur+=("$p"); fi
        done
        if ((${#repo[@]})) && ! run sudo pacman -S "${flags[@]}" "${repo[@]}"; then
            # Old lists point at files the mirrors no longer have. Arch does
            # not support refreshing the lists without upgrading, so it is both.
            note "pacman failed; when the package lists are old, a full upgrade fixes it"
            if ask "Upgrade the whole system and try again (pacman -Syu)?"; then
                run sudo pacman -Syu "${flags[@]}" "${repo[@]}" || warn "pacman failed for: ${repo[*]}"
            fi
        fi
        if ((${#aur[@]})); then
            helper=$(aur_helper)
            if [[ -n $helper ]]; then
                run "$helper" -S "${flags[@]}" "${aur[@]}" || warn "$helper failed for: ${aur[*]}"
            else
                warn "not in the repositories, install from the AUR by hand: ${aur[*]}"
            fi
        fi
    fi
    ((DRY)) && return
    mapfile -t need < <(missing "${CORE[@]}")
    ((${#need[@]})) && die "SomeShell cannot run without: ${need[*]}. Nothing was linked."
    mapfile -t opt < <(missing "${MORE[@]}")
    if ((${#opt[@]})); then warn "some features stay off without: ${opt[*]}"; else did "packages"; fi
}

# --- Fonts -------------------------------------------------------------------

step_fonts() {
    say "Fonts"
    local face lack=() tmp
    for face in Light Regular Medium SemiBold Bold; do
        [[ -s $FONTS/Mitr-$face.ttf ]] || lack+=("$face")
    done
    if ((${#lack[@]} == 0)); then ok "Mitr"; return; fi
    if ((CHECK)); then warn "Mitr is missing: ${lack[*]}"; return; fi
    if ((DRY)); then run curl "$MITR_URL/Mitr-{${lack[*]}}.ttf" "->" "$FONTS"; return; fi
    mkdir -p "$FONTS"
    tmp=$(mktemp -d)
    for face in "${lack[@]}"; do
        # Moved in only when whole, so a broken download is tried again
        if curl -fsSL --retry 2 -o "$tmp/$face.ttf" "$MITR_URL/Mitr-$face.ttf"; then
            install -m 644 "$tmp/$face.ttf" "$FONTS/Mitr-$face.ttf"
        else
            warn "could not download Mitr $face; run ./install.sh fonts again"
        fi
    done
    [[ -s $FONTS/Mitr-OFL.txt ]] || curl -fsSL -o "$FONTS/Mitr-OFL.txt" "$MITR_URL/OFL.txt" || true
    rm -rf "$tmp"
    fc-cache -f "$FONTS"
    did "Mitr in $FONTS"
}

# --- Machine settings --------------------------------------------------------

valid_layouts() {
    local l list=/usr/share/X11/xkb/rules/base.lst
    [[ $1 =~ ^[a-z]+(,[a-z]+)*$ ]] || return 1
    [[ -f $list ]] || return 0
    for l in ${1//,/ }; do
        awk -v l="$l" '/^!/ { on = ($2 == "layout") } on && $1 == l { found = 1 } END { exit !found }' "$list" || return 1
    done
}

step_settings() {
    say "Machine settings"
    local file=$CONFIG/someshell/hypr.json now="" reply tmp
    if [[ -s $file ]]; then
        jq -e . "$file" >/dev/null 2>&1 || { warn "$file is not valid JSON; left alone"; return; }
        now=$(jq -r '.hyprland.input.kb_layout // empty' "$file")
    fi
    if [[ -n $now ]]; then ok "keyboard layouts: $now"; return; fi
    if ((CHECK)); then note "keyboard layouts: us (none chosen)"; return; fi
    # What the machine uses now is the suggestion
    ((LIVE)) && now=$(hyprctl getoption input:kb_layout -j 2>/dev/null | jq -r '.str // empty' 2>/dev/null) || true
    [[ -n $now ]] || now=$(localectl status 2>/dev/null | sed -n 's/^ *X11 Layout: *//p') || true
    valid_layouts "$now" || now=us
    if ! ((YES || DRY)); then
        while :; do
            read -r -p "  Keyboard layouts, comma separated (Super+Space switches) [$now] " reply || reply=""
            reply=${reply// /}
            [[ -z $reply ]] && break
            valid_layouts "$reply" && { now=$reply; break; }
            note "not a known layout list: $reply (for example us,th)"
        done
    fi
    if ((DRY)); then run set "hyprland.input.kb_layout = $now" in "$file"; return; fi
    mkdir -p "$(dirname "$file")"
    [[ -s $file ]] || echo '{}' >"$file"
    tmp=$(mktemp "$file.XXXX")
    jq --arg l "$now" '.hyprland.input.kb_layout = $l' "$file" >"$tmp" && mv "$tmp" "$file"
    did "keyboard layouts: $now"
}

# --- Builds ------------------------------------------------------------------

# build <what> <binary> <source folder> <script>: skipped while the binary is
# newer than its sources
build() {
    local what=$1 bin=$LIBDIR/$2 src=$REPO/$3 script=$REPO/$4 log
    if [[ -x $bin && -z $(find "$src" \( -name target -o -name build \) -prune -o -type f -newer "$bin" ! -name '*.xpi' -print -quit) ]]; then
        ok "$what"
        return
    fi
    if ((CHECK)); then
        if [[ -x $bin ]]; then warn "$what is older than its sources: ./install.sh builds"
        else warn "$what is not built: ./install.sh builds"; fi
        return
    fi
    if ((DRY)); then run "$script"; return; fi
    note "building: $what"
    log=$(mktemp)
    if "$script" >"$log" 2>&1; then
        did "$what"
        REBUILT=1
        rm -f "$log"
    else
        tail -n 15 "$log" | sed 's/^/        /'
        warn "$what did not build; the shell runs without it (log: $log)"
    fi
}

REBUILT=0
step_builds() {
    say "Builds"
    build "animated wallpapers" somewall wall wall/install.sh
    if [[ -d /usr/lib/cmake/Qt6WebEngineQuick && -d /usr/lib/cmake/LayerShellQt ]]; then
        build "web wallpapers" someweb wall/web wall/install.sh
    fi
    grep -qs 'ID_INPUT_TOUCHSCREEN=1' <(for d in /sys/class/input/event*; do udevadm info -q property -p "$d"; done 2>/dev/null) \
        && build "touch screen gestures" someshell-touch touch touch/install.sh
    build "game overlay's text reader (Translate)" someshell-watch watch watch/install.sh
    ((BLUETOOTH)) && build "Quick Share" someshell-share share share/install.sh
    if has zen-browser || has firefox; then
        local before=$REBUILT
        build "browser helper (music and video from tabs)" someshell-browser browser browser/install.sh
        if ((REBUILT > before)) || { ((DRY)) && [[ ! -x $LIBDIR/someshell-browser ]]; }; then
            warn "add the browser extension once: about:config, xpinstall.signatures.required = false, then about:addons, Install Add-on From File, $REPO/browser/someshell.xpi"
        fi
    fi
    return 0
}

# --- Links -------------------------------------------------------------------

record() { mkdir -p "$STATE"; printf '%s\t%s\n' "$1" "$2" >>"$MANIFEST"; }

# Move what is at $1 aside and remember where it went
set_aside() {
    local at=$1 to=$1$SUFFIX
    [[ -e $to || -L $to ]] && to=$to.$(date +%Y%m%d-%H%M%S)
    if ((DRY)); then run mv "$at" "$to"; return; fi
    # Noted first: an interrupted run then still knows where the file went
    record "$at" "$to"
    mv -T "$at" "$to"
    did "kept your $at as $to"
}

points_to() { [[ -L $1 && $(readlink -f "$1") == "$(readlink -f "$2")" ]]; }

verify_config() {
    local out
    out=$(Hyprland --verify-config -c "$REPO/hypr/hyprland.lua" 2>&1) || true
    grep '^config ok' <<<"$out" >/dev/null && return 0
    if grep 'Config parsing result' <<<"$out" >/dev/null; then sed -n '/Config parsing result/,$p' <<<"$out"
    else tail -n 5 <<<"$out"; fi
    return 1
}

RELINKED=0 NEEDS_LOGIN=0
step_links() {
    say "Links"
    local entry src dst todo=()
    for entry in "${LINKS[@]}"; do
        src=$REPO/${entry%%|*} dst=${entry#*|}
        if points_to "$dst" "$src"; then ok "$dst"; else todo+=("$entry"); fi
    done
    ((${#todo[@]} == 0)) && return
    if ((CHECK)); then
        for entry in "${todo[@]}"; do warn "${entry#*|} does not point at this repo: ./install.sh links"; done
        return
    fi

    if has Hyprland; then
        local version
        version=$(Hyprland --version 2>/dev/null | sed -nE '1s/^Hyprland v?([0-9]+\.[0-9]+).*/\1/p')
        [[ -n $version && $(printf '%s\n' "$MIN_HYPRLAND" "$version" | sort -V | head -n1) == "$MIN_HYPRLAND" ]] \
            || die "Hyprland ${version:-(unknown version)} is too old: the config needs $MIN_HYPRLAND or newer. Nothing was linked."
        verify_config || die "the Hyprland config does not verify here. Nothing was linked."
        ok "the Hyprland config verifies"
    elif ! ((DRY)); then
        die "Hyprland is not installed. Nothing was linked."
    fi

    # A session started from a hyprland.conf cannot switch to the Lua config
    ((LIVE)) && [[ ! -f $CONFIG/hypr/hyprland.lua ]] && NEEDS_LOGIN=1
    for entry in "${todo[@]}"; do
        src=$REPO/${entry%%|*} dst=${entry#*|}
        [[ -e $dst || -L $dst ]] && set_aside "$dst"
        run mkdir -p "$(dirname "$dst")"
        run ln -sT "$src" "$dst"
        ((DRY)) || did "$dst"
        LINKED_NOW+=("$entry")
    done
    RELINKED=1
    has fc-cache && run fc-cache -f
    return 0
}
LINKED_NOW=()

# Put one path back: remove what SomeShell left there, restore the last backup
restore() {
    local dst=$1 backup=""
    [[ -f $MANIFEST ]] && backup=$(awk -F'\t' -v d="$dst" '$1 == d { b = $2 } END { print b }' "$MANIFEST")
    # Set up by hand or by an older installer: no note, only the name
    # (SomeHypr was the project's first name)
    if [[ -z $backup ]]; then
        local s
        for s in "$SUFFIX" .pre-somehypr; do
            [[ -e $dst$s || -L $dst$s ]] && { backup=$dst$s; break; }
        done
    fi
    if [[ -z $backup || ( ! -e $backup && ! -L $backup ) ]]; then
        note "nothing to put back at $dst"
        return
    fi
    if ! ((DRY)) && [[ -e $dst || -L $dst ]]; then warn "$dst is in the way; your old one is still $backup"; return; fi
    run mv -T "$backup" "$dst"
    if ! ((DRY)); then
        if [[ -f $MANIFEST ]]; then
            awk -F'\t' -v b="$backup" '$2 != b' "$MANIFEST" >"$MANIFEST.new" && mv "$MANIFEST.new" "$MANIFEST"
        fi
        did "put back $dst"
    fi
}

unlink_entry() {
    local src=$REPO/${1%%|*} dst=${1#*|}
    if points_to "$dst" "$src"; then
        run rm "$dst"
    elif [[ -e $dst || -L $dst ]]; then
        note "$dst is not this repo's link; left alone"
        return
    fi
    restore "$dst"
}

# --- Services ----------------------------------------------------------------

in_group() { id -nG "$USER" | tr ' ' '\n' | grep -x "$1" >/dev/null; }

step_services() {
    say "Services"
    if ! systemctl is-system-running >/dev/null 2>&1 && [[ ! -d /run/systemd/system ]]; then
        warn "systemd is not running here; run ./install.sh services after the first boot"
        return
    fi

    # Network: the shell talks to NetworkManager, but a working connection
    # that something else manages is not taken over
    local other="" s
    for s in systemd-networkd iwd dhcpcd connman; do systemctl is-active -q "$s" && other=$s; done
    if systemctl is-active -q NetworkManager; then ok "NetworkManager"
    elif [[ -n $other ]]; then warn "$other runs the network; the shell's Internet page needs NetworkManager instead (switch by hand)"
    elif ((CHECK)); then warn "NetworkManager is not running"
    elif ask "Turn on NetworkManager?"; then run sudo systemctl enable --now NetworkManager && ok "NetworkManager"; fi

    if ((BLUETOOTH)); then
        if systemctl is-active -q bluetooth; then ok "Bluetooth"
        elif ((CHECK)); then warn "the bluetooth service is not running"
        elif ask "Turn on Bluetooth?"; then run sudo systemctl enable --now bluetooth && ok "Bluetooth"; fi
    fi
    if ((BATTERY)) && has powerprofilesctl; then
        if powerprofilesctl get >/dev/null 2>&1; then ok "power modes"
        elif ((CHECK)); then warn "power-profiles-daemon is not running"
        elif ask "Turn on power modes (power-profiles-daemon)?"; then run sudo systemctl enable --now power-profiles-daemon && ok "power modes"; fi
    fi

    # ydotool types for the on-screen keyboard through /dev/uinput (group
    # input). The touch screen watcher reads the input devices the same way.
    if in_group input; then ok "group input"
    elif ((CHECK)); then warn "$USER is not in the group input (on-screen keyboard, touch detection)"
    else
        note "The on-screen keyboard and touch detection need the group input."
        note "Every program you run can then read the keyboard and mouse directly."
        if ask "Add $USER to the group input?"; then
            run sudo usermod -aG input "$USER"
            warn "the group input applies after you log out and in"
        fi
    fi
    if systemctl --user is-active -q ydotool 2>/dev/null; then ok "ydotool"
    elif ((CHECK)); then warn "the ydotool user service is not running"
    elif ask "Turn on ydotool (the on-screen keyboard's typing)?"; then
        # Before the group applies it cannot start yet, only be enabled
        run systemctl --user enable ydotool || warn "could not enable ydotool: systemctl --user enable --now ydotool"
        id -nG | tr ' ' '\n' | grep -x input >/dev/null && { run systemctl --user start ydotool || warn "ydotool did not start: journalctl --user -u ydotool"; }
    fi

    # Qualcomm: the userspace pd-mapper can start after the audio DSP boots,
    # and then there is no sound card
    if ((QCOM_AUDIO)); then
        if [[ -f /etc/modules-load.d/qcom-pd-mapper.conf ]] && ! systemctl is-enabled -q pd-mapper 2>/dev/null; then ok "sound card at boot"
        elif ((CHECK)); then warn "the sound card can be missing after a boot (pd-mapper): ./install.sh services"
        elif ask "Use the kernel's pd-mapper, so the sound card is always there?"; then
            run sudo sh -c 'echo qcom_pd_mapper > /etc/modules-load.d/qcom-pd-mapper.conf'
            systemctl is-enabled -q pd-mapper 2>/dev/null && run sudo systemctl disable pd-mapper
            warn "restart for the sound fix"
        fi
    fi
    return 0
}

# --- First colors ------------------------------------------------------------

step_colors() {
    say "Colors"
    if [[ -s $STATE/palette.json ]]; then ok "palette"; return; fi
    if ((CHECK)); then warn "no palette yet: ./install.sh colors"; return; fi
    if ! ((DRY)) && ! points_to "$CONFIG/matugen" "$REPO/matugen"; then warn "colors need the links first: ./install.sh links colors"; return; fi
    local f
    for f in "${WRITTEN[@]}"; do
        if [[ -e $f || -L $f ]] && ! grep -s 'Written by matugen' "$f" >/dev/null; then set_aside "$f"; fi
    done
    # So Hyprland and the login screen have colors before the shell first runs
    run mkdir -p "$STATE" "$REPO/hypr/generated"
    # KDE's color tool aborts without a display (a console, ssh)
    local screen=()
    [[ -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]] || screen=(env QT_QPA_PLATFORM=offscreen)
    if run "${screen[@]}" matugen image "$REPO/shell/assets/wallpapers/poster-moon.png" -c "$CONFIG/matugen/config.toml" \
        -t scheme-smart -m dark --source-color-index 0; then
        ((DRY)) || did "colors from the moon poster (the shell makes new ones with each wallpaper)"
    else
        warn "matugen failed; the shell tries again when it starts"
    fi
}

# --- Parts that need root and touch the login --------------------------------

step_login() {
    say "Login and power"
    local any=0
    # Android first: the login theme asks whether it is there
    if ((ANDROID)); then
        any=1
        # Root runs its own copy of android.sh: a changed one is installed again
        if cmp -s "$REPO/shell/lib/android.sh" /usr/local/lib/someshell/android.sh; then ok "Android from the lock screen"
        elif ((CHECK)); then warn "Android from the lock screen is not set up or out of date: ./install.sh login"
        elif ask "Offer Android on the lock and login screens (a root service, no password)?"; then
            run sudo "$REPO/android/install.sh" || warn "android/install.sh failed"
        fi
    fi
    if ((BATTERY)); then
        any=1
        if [[ -f /etc/udev/rules.d/70-someshell-charge.rules ]]; then ok "charge limit"
        elif ((CHECK)); then note "charge limit without a password: sudo scripts/charge-access.sh"
        elif ask "Let the group wheel set the battery's charge limit (a udev rule)?"; then
            run sudo "$REPO/scripts/charge-access.sh" || warn "charge-access.sh failed"
        fi
    fi
    if has sddm; then
        any=1
        if [[ -f /etc/sddm.conf.d/someshell.conf ]]; then ok "SDDM theme (sudo sddm/install.sh again for new colors)"
        elif ((CHECK)); then note "SDDM uses another theme: sudo sddm/install.sh"
        elif ask "Use SomeShell's login screen in SDDM?"; then
            run sudo "$REPO/sddm/install.sh" || warn "sddm/install.sh failed"
        fi
    fi
    ((any)) || note "nothing for this machine (no SDDM, no battery)"
    return 0
}

# --- Start -------------------------------------------------------------------

shell_answers() { timeout 5 qs -c someshell ipc call island state >/dev/null 2>&1; }

step_start() {
    say "Start"
    if ! ((LIVE)); then
        note "Hyprland is not running: choose Hyprland on the login screen, or run start-hyprland on a console"
        return
    fi
    if ((NEEDS_LOGIN)); then warn "log out and in: this session runs your old Hyprland config"; return; fi
    if ((CHECK)); then
        local e; e=$(hyprctl configerrors)
        if [[ -z ${e//[[:space:]]/} ]]; then ok "Hyprland reports no config errors"; else warn "Hyprland config errors: $e"; fi
        if shell_answers; then ok "the shell runs"; else warn "the shell does not run: ./install.sh start"; fi
        return
    fi

    if ((RELINKED)); then
        run hyprctl reload
        if ! ((DRY)); then
            sleep 1
            local errors
            errors=$(hyprctl configerrors)
            if [[ -n ${errors//[[:space:]]/} ]]; then
                printf '%s\n' "$errors"
                for e in "${LINKED_NOW[@]}"; do unlink_entry "$e"; done
                hyprctl reload >/dev/null
                die "Hyprland reported errors, so the old configs are back."
            fi
            ok "Hyprland reports no config errors"
        fi
    fi

    # Another Quickshell desktop would draw over this one
    local own others
    own=$(readlink -f "$REPO/shell/shell.qml")
    others=$(qs list --all -j 2>/dev/null | jq -r --arg own "$own" --arg link "$CONFIG/quickshell/someshell/shell.qml" \
        '.[] | select(.config_path != $own and .config_path != $link) | "\(.pid) \(.config_path)"' 2>/dev/null) || true
    if [[ -n $others ]] && ! shell_answers; then
        note "also running: ${others//$'\n'/; }"
        if ask "Stop it, so that only SomeShell draws?"; then
            while read -r pid _; do run kill "$pid"; done <<<"$others"
        fi
    fi
    if shell_answers && ! ((RELINKED || REBUILT)); then ok "the shell runs"; return; fi
    run hyprctl eval "hl.exec_cmd(\"$CONFIG/hypr/scripts/shell.sh\")"
    ((DRY)) && return
    local i
    for i in {1..30}; do shell_answers && { did "the shell runs"; return; }; sleep 0.5; done
    warn "the shell did not answer: qs log -c someshell"
}

# --- Rollback ----------------------------------------------------------------

rollback() {
    say "Rollback"
    ask "Remove SomeShell's links and put your old configs back?" || exit 0
    local entry f
    # Only files that were kept aside: the rest are not known to be ours
    for f in "${WRITTEN[@]}"; do
        if [[ -f $MANIFEST ]] && awk -F'\t' -v d="$f" '$1 == d { y = 1 } END { exit !y }' "$MANIFEST"; then
            [[ -e $f ]] && run mv -T "$f" "$f.someshell"
            ((DRY)) && { run restore "$f"; continue; }
            restore "$f"
        fi
    done
    for entry in "${LINKS[@]}"; do unlink_entry "$entry"; done
    # Without a palette the next install starts over with the colors, and so
    # keeps the files that were just put back aside again
    [[ -e $STATE/palette.json ]] && run mv -T "$STATE/palette.json" "$STATE/palette.json.old"
    note "Kept: packages, fonts, ~/.config/someshell, $STATE"
    [[ -f /etc/sddm.conf.d/someshell.conf ]] && note "Login screen: sudo sddm/install.sh --remove"
    [[ -f /etc/systemd/system/someshell-android.service ]] && note "Android service: sudo android/install.sh --remove"
    [[ -f /etc/udev/rules.d/70-someshell-charge.rules ]] && note "Charge limit rule: sudo scripts/charge-access.sh --remove"
    [[ -e $CONFIG/hypr ]] || warn "~/.config/hypr is empty now: Hyprland will start with its own default config"
    note "Log out and in to leave SomeShell."
}

# --- Main --------------------------------------------------------------------

usage() { sed -n '2,/^set -/{/^set -/d;s/^# \{0,1\}//;p}' "${BASH_SOURCE[0]}"; }

MODE=setup CHOSEN=()
for arg in "$@"; do
    case $arg in
        -y|--yes) YES=1 ;;
        --dry-run) DRY=1 ;;
        --check) CHECK=1 ;;
        --rollback) MODE=rollback ;;
        -h|--help) usage; exit 0 ;;
        *) [[ " ${STEPS[*]} " == *" $arg "* ]] || { usage >&2; die "unknown step or option: $arg"; }
           CHOSEN+=("$arg") ;;
    esac
done
USER=${USER:-$(id -un)}

[[ $(id -u) != 0 ]] || die "run this as your own user; it asks for sudo when a step needs it"
has pacman || die "this installer needs an Arch-based system (pacman)"
((CHECK || DRY || YES)) || [[ -t 0 ]] || die "no terminal to ask questions in: add --yes, --dry-run or --check"

detect
say "SomeShell"
note "from $REPO"
note "found: $MACHINE"
if [[ $MODE == rollback ]]; then rollback; exit 0; fi
((${#CHOSEN[@]})) || CHOSEN=("${STEPS[@]}")
((CHECK)) || { note "steps: ${CHOSEN[*]}"; ask "Go ahead? Your current configs are kept." || exit 0; }

# Always in the order of STEPS: later steps need the earlier ones
for step in "${STEPS[@]}"; do
    [[ " ${CHOSEN[*]} " == *" $step "* ]] && "step_$step"
done

if ((${#TODO[@]})); then
    say "Left to do"
    printf '  - %s\n' "${TODO[@]}"
    ((CHECK)) && exit 1
else
    say "$( ((CHECK)) && echo "Everything is in place." || echo "Finished.")"
fi
exit 0
