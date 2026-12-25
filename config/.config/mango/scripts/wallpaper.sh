#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANGO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
STATE_FILE="$MANGO_DIR/current-wallpaper"
DIR_FILE="$MANGO_DIR/wallpaper-dir"
CUSTOM_WP_DIR=""
if [ -f "$DIR_FILE" ]; then
    CUSTOM_WP_DIR="$(tr -d '\r\n' < "$DIR_FILE")"
    if [ "$CUSTOM_WP_DIR" = "~" ]; then
        CUSTOM_WP_DIR="$HOME"
    elif [[ "$CUSTOM_WP_DIR" == "~/"* ]]; then
        CUSTOM_WP_DIR="$HOME/${CUSTOM_WP_DIR:2}"
    fi
fi
if [ -n "${MANGO_WALLPAPER_DIR:-}" ]; then
    WALLPAPER_DIR="$MANGO_WALLPAPER_DIR"
elif [ -n "$CUSTOM_WP_DIR" ] && [ -d "$CUSTOM_WP_DIR" ]; then
    WALLPAPER_DIR="$CUSTOM_WP_DIR"
else
    WALLPAPER_DIR="$MANGO_DIR/wallpapers"
fi
DEFAULT_WP="$MANGO_DIR/wallpapers/mango-lofi-fireplace-cabin.jpg"
LOCK_FILE="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/mango-wallpaper.lock"

apply_wallpaper() {
    local target="${1:-}"
    if [ -z "$target" ] || [ ! -f "$target" ]; then
        echo "Wallpaper nicht gefunden: $target" >&2
        return 1
    fi

    local resolved
    resolved="$(realpath "$target")"

    exec 9>"$LOCK_FILE"
    flock -w 5 9

    mkdir -p "$(dirname "$STATE_FILE")"
    printf '%s\n' "$resolved" > "$STATE_FILE"

    local render_target="$resolved"
    case "${resolved,,}" in
        *.svg)
            if [ -x "$SCRIPT_DIR/render-svg-dither.py" ]; then
                render_target="$("$SCRIPT_DIR/render-svg-dither.py" "$resolved" 3840 2560 2>/dev/null || printf '%s' "$resolved")"
            fi
            ;;
    esac

    local old_pids
    old_pids="$(pgrep -x swaybg || true)"

    setsid -f swaybg -i "$render_target" -m fill </dev/null >/dev/null 2>&1 9>&-
    sleep 0.25

    if [ -n "$old_pids" ]; then
        # shellcheck disable=SC2086
        kill $old_pids 2>/dev/null || true
    fi

    exec 9>&-

    if [ -x "$SCRIPT_DIR/mango-shell" ]; then
        setsid -f "$SCRIPT_DIR/mango-shell" reload-theme </dev/null >/dev/null 2>&1
    fi
    if [ ! -f "$MANGO_DIR/disable-wallpaper-theme" ] && [ -x "$SCRIPT_DIR/wallpaper-theme.py" ]; then
        setsid -f "$SCRIPT_DIR/wallpaper-theme.py" apply "$resolved" </dev/null >/dev/null 2>&1
    fi
}

first_fallback_wp() {
    if [ -n "$DEFAULT_WP" ] && [ -f "$DEFAULT_WP" ]; then
        printf '%s\n' "$DEFAULT_WP"
        return 0
    fi
    if [ ! -d "$WALLPAPER_DIR" ]; then
        return 0
    fi
    find "$WALLPAPER_DIR" -maxdepth 1 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.svg' \) \
        | sort | head -n 1
}

get_current_wp() {
    if [ -f "$STATE_FILE" ]; then
        local saved
        saved="$(tr -d '\r\n' < "$STATE_FILE")"
        if [ -n "$saved" ] && [ -f "$saved" ]; then
            printf '%s\n' "$saved"
            return 0
        fi
    fi
    first_fallback_wp
}

cmd="${1:-get}"
case "$cmd" in
    set)
        apply_wallpaper "${2:-}"
        ;;
    restore)
        wp="$(get_current_wp)"
        if [ -n "$wp" ]; then
            apply_wallpaper "$wp"
        fi
        ;;
    get)
        get_current_wp
        ;;
    random)
        cur="$(get_current_wp || true)"
        cur_real=""
        if [ -n "$cur" ] && [ -e "$cur" ]; then
            cur_real="$(realpath "$cur")"
        fi
        mapfile -t candidates < <(
            find "$WALLPAPER_DIR" -maxdepth 1 -type f \
                \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.svg' \) \
                | sort
        )
        if [ "${#candidates[@]}" -eq 0 ]; then
            echo "No wallpapers found in $WALLPAPER_DIR." >&2
            exit 1
        fi
        filtered=()
        for f in "${candidates[@]}"; do
            if [ "${#candidates[@]}" -gt 1 ] && [ "$(realpath "$f")" = "$cur_real" ]; then
                continue
            fi
            filtered+=("$f")
        done
        if [ "${#filtered[@]}" -eq 0 ]; then
            filtered=("${candidates[@]}")
        fi
        pick="$(printf '%s\n' "${filtered[@]}" | shuf -n 1)"
        apply_wallpaper "$pick"
        ;;
    *)
        echo "Usage: wallpaper.sh {set <path>|restore|get|random}" >&2
        exit 2
        ;;
esac
