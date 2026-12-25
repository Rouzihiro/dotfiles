#!/usr/bin/env bash
set -euo pipefail

choice=$(printf '%s\n' \
    "⏻   Shut Down" \
    "↻   Restart" \
    "☾   Suspend" \
    "⇥   Log Out (Mango)" \
    | fuzzel --dmenu --hide-prompt --minimal-lines --lines 4 --width 26 \
        --horizontal-pad 20 --vertical-pad 16 --line-height 34)

case "$choice" in
    *"Shut Down"*) systemctl poweroff ;;
    *Restart*)     systemctl reboot ;;
    *Suspend*)     systemctl suspend ;;
    *"Log Out"*)   mmsg dispatch quit ;;
esac
