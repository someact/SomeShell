#!/usr/bin/env bash
# Lets the lock screen and the login screen restart into Android without a
# password, on devices that dual boot through the A/B slots (the Xiaomi Pad
# 6). Neither can ask for one, so a root service does the switch:
#   someshell-android.service  runs a root-owned copy of shell/lib/android.sh go
#                              (sets the other slot active, then restarts)
#   polkit rule                wheel users in an active local session may start
#                              that one unit (the lock screen, the power page)
#   someshell-android.path     SDDM's greeter writes /run/someshell-sddm/android
#                              to start it (the folder belongs to the sddm user;
#                              /run is emptied at boot, so a leftover file can
#                              never send a later boot to Android)
#   sudo android/install.sh            install or update (again after android.sh changes)
#   sudo android/install.sh --remove   take it all away
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(dirname "$here")
lib=/usr/local/lib/someshell
unit=/etc/systemd/system/someshell-android.service
path=/etc/systemd/system/someshell-android.path
rules=/etc/polkit-1/rules.d/50-someshell-android.rules
tmpfiles=/etc/tmpfiles.d/someshell-sddm.conf

[ "$(id -u)" = 0 ] || { echo "Run with sudo: sudo $0 $*" >&2; exit 1; }

if [ "${1:-}" = "--remove" ]; then
    systemctl disable --now someshell-android.path 2>/dev/null || true
    rm -f "$unit" "$path" "$rules" "$tmpfiles" "$lib/android.sh"
    rm -rf /run/someshell-sddm
    systemctl daemon-reload
    # The login screen's button too
    theme=/usr/share/sddm/themes/someshell/theme.conf
    [ -f "$theme" ] && sed -i 's/^android=true$/android=false/' "$theme"
    echo "Removed: the lock screen and SDDM no longer offer Android."
    exit 0
fi

[ "$("$repo/shell/lib/android.sh" check)" = android ] \
    || { echo "This machine does not dual boot with Android through A/B slots (or qbootctl is missing)." >&2; exit 1; }

install -Dm755 "$repo/shell/lib/android.sh" "$lib/android.sh"

cat > "$unit" <<UNIT
# Written by SomeShell's android/install.sh
[Unit]
Description=SomeShell: restart into Android (the other A/B slot)

[Service]
Type=oneshot
# The login screen's request is used up first, whatever happens next
ExecStartPre=-/usr/bin/rm -f /run/someshell-sddm/android
ExecStart=$lib/android.sh go
UNIT

cat > "$rules" <<'RULES'
// Written by SomeShell's android/install.sh: wheel users at the machine may
// start the unit that restarts into Android (nothing else)
polkit.addRule(function (action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        action.lookup("unit") == "someshell-android.service" &&
        action.lookup("verb") == "start" &&
        subject.isInGroup("wheel") && subject.local && subject.active) {
        return polkit.Result.YES;
    }
});
RULES
chmod 644 "$rules"

# The login screen: only where SDDM's user exists
if getent passwd sddm >/dev/null; then
    echo "d /run/someshell-sddm 0700 sddm sddm -" > "$tmpfiles"
    systemd-tmpfiles --create "$tmpfiles"
    cat > "$path" <<'PATHUNIT'
# Written by SomeShell's android/install.sh
[Unit]
Description=SomeShell: Android from the login screen

[Path]
PathExists=/run/someshell-sddm/android
Unit=someshell-android.service

[Install]
WantedBy=multi-user.target
PATHUNIT
fi

systemctl daemon-reload
[ -f "$path" ] && systemctl enable --now someshell-android.path
echo "Installed. Restart the shell to show Android on the lock screen;"
[ -f "$path" ] && echo "run sudo sddm/install.sh again to show it on the login screen."
exit 0
