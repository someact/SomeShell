#!/usr/bin/env bash
# Default apps for the settings window's Apps page.
#   apps.sh list
#       One JSON object: per kind of file its default app and the apps that
#       say they open it: {"image/png":{"now":"a.desktop","apps":["a.desktop",…]},…}
#   apps.sh set <desktop file> <type…>
#       Makes an app the default for these types (~/.config/mimeapps.list).
set -u
types=(text/html inode/directory text/plain image/png video/mp4 audio/mpeg application/pdf)

case ${1:-} in
list)
    caches=()
    IFS=: read -ra dirs <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for d in "${dirs[@]}"; do [ -r "$d/applications/mimeinfo.cache" ] && caches+=("$d/applications/mimeinfo.cache"); done
    for t in "${types[@]}"; do
        now=$(xdg-mime query default "$t" 2>/dev/null)
        # The caches: "image/png=a.desktop;b.desktop;"
        [ ${#caches[@]} -gt 0 ] && apps=$(grep -hF "$t=" "${caches[@]}" | grep "^$t=" | cut -d= -f2- | tr ';' '\n' | awk 'NF && !seen[$0]++') || apps=""
        jq -n --arg t "$t" --arg now "$now" --arg apps "$apps" '{($t): {now: $now, apps: ($apps | split("\n") | map(select(. != "")))}}'
    done | jq -cs add
    ;;
set)
    app=$2
    shift 2
    xdg-mime default "$app" "$@"
    ;;
*)
    echo "usage: apps.sh list | set <desktop file> <type…>" >&2
    exit 2
    ;;
esac
