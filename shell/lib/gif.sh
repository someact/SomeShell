#!/usr/bin/env bash
# GIFs for /gif (services/Gifs.qml). Results are JSON:
#   {"items":[{"id","title","link","thumb","file"}],"more":true|false}  or  {"error":"…"}
# `thumb` is a local file to play, `link` its address, `file` the saved file ("" online).
#   gif.sh find <words> <page> <filter>   search (no words: what is trending); the
#                                         key comes in SOMESHELL_GIF_KEY
#   gif.sh saved <folder>                 the GIFs saved in a folder ("" = the first)
#   gif.sh folders                        the folders, one a line
#   gif.sh new <folder>
#   gif.sh save <folder> <id> <title> <link>
#   gif.sh remove <file>                  (into the trash)
#   gif.sh copy <link> <id>               copies the GIF as a file
# SOMESHELL_GIF_API: another server, for tests.
set -u
api=${SOMESHELL_GIF_API:-https://api.klipy.com}
cache=${XDG_CACHE_HOME:-$HOME/.cache}/someshell/gif
home=$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/GIFs
per_page=12

fail() { jq -cn --arg e "$1" '{error: $e}'; exit 0; }
# Ids and names become file names: only plain characters
plain() { tr -c 'A-Za-z0-9._-' '_' <<<"$1" | cut -c1-80 | sed 's/^\.*//; s/_*$//'; }
folder() { [ -n "$1" ] && printf '%s/%s' "$home" "$(tr '/' '_' <<<"$1" | sed 's/^\.*//')" || printf '%s' "$home"; }

case ${1:-} in
find)
    words=$2 number=${3:-1} filter=${4:-medium}
    [ -n "${SOMESHELL_GIF_KEY:-}" ] || fail key
    mkdir -p "$cache"
    where=trending
    [ -n "$words" ] && where=search
    # The key is part of the address: through stdin, so no process list shows it
    answer=$(printf 'url = "%s/api/v1/%s/gifs/%s"\n' "$api" "$(jq -rn --arg k "$SOMESHELL_GIF_KEY" '$k | @uri')" "$where" \
        | curl -sS --max-time 10 -G --config - --data-urlencode "page=$number" --data-urlencode "per_page=$per_page" \
            --data-urlencode "content_filter=$filter" ${words:+--data-urlencode "q=$words"} 2>/dev/null) || fail offline
    # A picture of a size: {"url":…} or the address itself
    list=$(jq -c '
        def address: if type == "object" then .url else . end | strings | select(startswith("https://") or startswith("http://127.0.0.1"));
        def pick($sizes; $kinds): first(. as $f | $sizes[] as $s | $kinds[] as $k | $f[$s][$k]? | address) // "";
        if .result == false then {error: ((.errors.message // ["refused"]) | if type == "array" then .[0] else . end)}
        else (.data // {}) as $d | (if ($d | type) == "array" then $d else ($d.data // []) end) as $all
            | {items: [$all[] | select((.type // "gif") != "ad" and .file) | {id: ((.id // .slug) | tostring), title: (.title // ""),
                link: (.file | pick(["md", "hd", "sm"]; ["gif", "webp"])), small: (.file | pick(["sm", "xs", "md"]; ["webp", "gif"]))}
                | select(.link != "" and .small != "")], more: ($d.has_next // false)} end' <<<"$answer" 2>/dev/null) || fail "unexpected answer"
    [ -n "$list" ] || fail "unexpected answer"
    if jq -e .error <<<"$list" >/dev/null; then printf '%s\n' "$list"; exit 0; fi
    # The previews, all at once; those here already are only touched
    fetch=()
    page=$(mktemp) || fail "no room"
    trap 'rm -f "$page"' EXIT
    while IFS=$'\t' read -r id small; do
        f=$cache/$(plain "$id").${small##*.}
        [[ $f =~ \.(webp|gif)$ ]] || f=${f%.*}.gif
        if [ -s "$f" ]; then touch "$f"; else fetch+=(-o "$f" "$small"); fi
        printf '%s\t%s\n' "$id" "$f"
    done < <(jq -r '.items[] | [.id, .small] | @tsv' <<<"$list") >"$page"
    [ ${#fetch[@]} -gt 0 ] && curl -sSL --max-time 20 --max-filesize 8M --parallel --fail "${fetch[@]}" 2>/dev/null
    jq -c --rawfile page "$page" '($page | split("\n") | map(select(. != "") | split("\t") | {(.[0]): .[1]}) | add // {}) as $at
        | .items |= map({id, title, link, thumb: $at[.id], file: ""})' <<<"$list"
    # Previews nobody looked at for a week go
    find "$cache" -maxdepth 1 -type f -mtime +7 -delete 2>/dev/null
    ;;
saved)
    at=$(folder "${2:-}")
    [ -d "$at" ] || { echo '{"items":[],"more":false}'; exit 0; }
    find "$at" -maxdepth 1 -type f \( -iname '*.gif' -o -iname '*.webp' \) -printf '%T@\t%p\n' | sort -rn | cut -f2- \
        | jq -Rcn --rawfile links <(cat "$at/.links" 2>/dev/null) '($links | split("\n") | map(select(. != "") | split("\t") | {(.[0]): .[1]}) | add // {}) as $l
            | {items: [inputs | (split("/") | last) as $n | {id: $n, title: ($n | sub("\\.[^.]*$"; "")), link: ($l[$n] // ""), thumb: ., file: .}], more: false}'
    ;;
folders)
    [ -d "$home" ] && find "$home" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -printf '%f\n' | sort
    exit 0
    ;;
new)
    mkdir -p "$(folder "$2")"
    ;;
save)
    at=$(folder "$2") id=$(plain "$3") link=$5
    mkdir -p "$at"
    name=$(plain "${4:-gif}")
    name=${name:-gif}-$id.gif
    curl -sSL --max-time 40 --max-filesize 40M --fail -o "$at/.$name.part" "$link" || { rm -f "$at/.$name.part"; exit 1; }
    mv "$at/.$name.part" "$at/$name"
    printf '%s\t%s\n' "$name" "$link" >>"$at/.links"
    printf '%s\n' "$at/$name"
    ;;
remove)
    case $2 in "$home"/*) gio trash -- "$2" ;; *) exit 1 ;; esac
    ;;
copy)
    if [ -f "$2" ]; then
        f=$2
    else
        mkdir -p "$cache"
        f=$cache/$(plain "$3")-full.gif
        [ -s "$f" ] || curl -sSL --max-time 40 --max-filesize 40M --fail -o "$f" "$2" || exit 1
    fi
    printf 'file://%s\r\n' "$(jq -rn --arg p "$f" '$p | split("/") | map(@uri) | join("/")')" | wl-copy --type text/uri-list
    ;;
*)
    echo "usage: gif.sh find | saved | folders | new | save | remove | copy (see the top)" >&2
    exit 2
    ;;
esac
