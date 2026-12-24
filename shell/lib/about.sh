#!/usr/bin/env bash
# What the settings window's About page shows, as one JSON object of strings.
#   about.sh <the shell's folder>
set -u
# (the config folder is a link into the repo)
repo=$(cd -P "$1" 2>/dev/null && cd .. && pwd)

cpu=$(sed -n 's/^model name[^:]*: //p' /proc/cpuinfo | head -n1)
# ARM kernels name no model: the board says what it is
[ -n "$cpu" ] || cpu=$(tr -d '\0' </proc/device-tree/model 2>/dev/null)
cpu=$(sed -E 's/\((R|TM)\)//g; s/ (CPU|Processor)//g; s/ @ .*//; s/ [0-9]+-Core$//' <<<"$cpu")
gpus=$(lspci 2>/dev/null | sed -nE 's/^[^ ]+ (VGA compatible|3D|Display) controller: //p' | sed -E 's/ \(rev .*//; s/^.*Corporation //; s/^Advanced Micro Devices, Inc\. //; s/^.*\[([^]]*(GeForce|Radeon|Arc|RTX|GTX)[^]]*)\].*/\1/' | paste -sd, | sed 's/,/, /g')
# An SoC has no PCI graphics: the kernel driver's name
[ -n "$gpus" ] || gpus=$(basename "$(readlink -f /sys/class/drm/card0/device/driver 2>/dev/null)" 2>/dev/null)
mem=$(awk '/^MemTotal/ {printf "%.0f GB", $2 / 1048576}' /proc/meminfo)
disk=$(df -B1 --output=used,size / | awk 'NR == 2 {printf "%.0f of %.0f GB used", $1 / 1e9, $2 / 1e9}')
. /etc/os-release 2>/dev/null
version() { "$@" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1; }
commit=$(git -C "$repo" log -1 --format='%h · %cs' 2>/dev/null)

jq -cn --arg cpu "$cpu, $(nproc) threads" --arg gpu "$gpus" --arg memory "$mem" --arg disk "$disk" \
    --arg system "${PRETTY_NAME:-Linux} · $(uname -m)" --arg kernel "$(uname -r)" \
    --arg hyprland "$(version Hyprland --version)" --arg quickshell "$(version qs --version)" \
    --arg commit "$commit" --arg repo "$repo" \
    '$ARGS.named'
