#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

RUNTIME="${XDG_RUNTIME_DIR:-/tmp}"
BUS_CACHE="$RUNTIME/mangobar-ddc-buses"
VAL_CACHE="$RUNTIME/mangobar-ddc-val"
LOCK_FILE="$RUNTIME/mangobar-ddc.lock"

find_backlight_dir() {
    local d
    for d in /sys/class/backlight/*; do
        [ -d "$d" ] || continue
        if [ -r "$d/brightness" ] && [ -r "$d/max_brightness" ]; then
            printf '%s\n' "$d"
            return 0
        fi
    done
    return 1
}

read_backlight() {
    local d="$1" cur max
    cur=$(cat "$d/brightness" 2>/dev/null || echo "")
    max=$(cat "$d/max_brightness" 2>/dev/null || echo "")
    if [[ "$cur" =~ ^[0-9]+$ ]] && [[ "$max" =~ ^[0-9]+$ ]] && (( max > 0 )); then
        echo $(( (cur * 100 + max / 2) / max ))
        return 0
    fi
    return 1
}

apply_backlight() {
    local d="$1" target="$2" max raw
    (( target < 10 )) && target=10
    (( target > 100 )) && target=100
    if command -v brightnessctl >/dev/null 2>&1; then
        brightnessctl -q set "${target}%" >/dev/null 2>&1 || true
    elif [ -w "$d/brightness" ]; then
        max=$(cat "$d/max_brightness" 2>/dev/null || echo 0)
        if [[ "$max" =~ ^[0-9]+$ ]] && (( max > 0 )); then
            raw=$(( (target * max + 50) / 100 ))
            (( raw < 1 )) && raw=1
            printf '%s' "$raw" > "$d/brightness" 2>/dev/null || true
        fi
    fi
    "$SCRIPT_DIR/mango-shell" refresh brightness >/dev/null 2>&1 || true
}

get_buses() {
    command -v ddcutil >/dev/null 2>&1 || return 0
    if [ ! -s "$BUS_CACHE" ]; then
        ddcutil detect --brief 2>/dev/null \
            | awk '/I2C bus:/ { sub(/.*i2c-/, "", $NF); print $NF }' > "$BUS_CACHE.tmp" || true
        mv -f "$BUS_CACHE.tmp" "$BUS_CACHE"
    fi
    cat "$BUS_CACHE"
}

read_val() {
    local bl_dir val
    if bl_dir="$(find_backlight_dir)"; then
        if val="$(read_backlight "$bl_dir")"; then
            echo "$val"
            return
        fi
    fi
    if ! command -v ddcutil >/dev/null 2>&1; then
        echo "—"
        return
    fi
    if [ -s "$VAL_CACHE" ]; then
        local now mtime
        now=$(date +%s)
        mtime=$(stat -c %Y "$VAL_CACHE" 2>/dev/null || echo 0)
        if [ $((now - mtime)) -lt 25 ]; then
            cat "$VAL_CACHE"
            return
        fi
    fi
    local first_bus
    first_bus=$(get_buses | head -n 1)
    if [ -z "$first_bus" ]; then
        echo "—"
        return
    fi
    val=$(ddcutil --bus "$first_bus" getvcp 10 --brief 2>/dev/null | awk '{print $4}')
    if [[ "$val" =~ ^[0-9]+$ ]]; then
        printf '%s\n' "$val" > "$VAL_CACHE"
        echo "$val"
    elif [ -s "$VAL_CACHE" ]; then
        cat "$VAL_CACHE"
    else
        echo "—"
    fi
}

apply_val() {
    local target="$1" bl_dir
    (( target < 10 )) && target=10
    (( target > 100 )) && target=100
    if bl_dir="$(find_backlight_dir)"; then
        apply_backlight "$bl_dir" "$target"
        return
    fi
    command -v ddcutil >/dev/null 2>&1 || return 0
    printf '%s\n' "$target" > "$VAL_CACHE"
    "$SCRIPT_DIR/mango-shell" refresh brightness >/dev/null 2>&1 || true
    (
        flock -x 9
        local latest
        latest=$(cat "$VAL_CACHE" 2>/dev/null || echo "$target")
        while IFS= read -r bus; do
            [ -n "$bus" ] && ddcutil --bus "$bus" setvcp 10 "$latest" --noverify --sleep-multiplier .2 >/dev/null 2>&1 &
        done < <(get_buses)
        wait
    ) 9>"$LOCK_FILE" >/dev/null 2>&1 &
}

case "${1:-get}" in
    get)
        val=$(read_val)
        if [[ "$val" =~ ^[0-9]+$ ]]; then
            echo "☀ ${val}%"
        else
            echo "☀ —"
        fi
        ;;
    up)
        step="${2:-5}"
        cur=$(read_val)
        [[ "$cur" =~ ^[0-9]+$ ]] || cur=50
        apply_val $((cur + step))
        ;;
    down)
        step="${2:-5}"
        cur=$(read_val)
        [[ "$cur" =~ ^[0-9]+$ ]] || cur=50
        apply_val $((cur - step))
        ;;
    set)
        val="${2:-80}"
        [[ "$val" =~ ^[0-9]+$ ]] && apply_val "$val"
        ;;
    menu)
        choice=$(printf '%s\n' "100%" "85%" "70%" "50%" "35%" "20%" \
            | fuzzel --dmenu --lines 6 --width 24 --prompt "Brightness  ")
        val="${choice%\%}"
        [[ "$val" =~ ^[0-9]+$ ]] && apply_val "$val"
        ;;
esac
