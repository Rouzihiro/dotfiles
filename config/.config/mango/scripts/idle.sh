#!/usr/bin/env bash
set -euo pipefail

command -v swayidle >/dev/null 2>&1 || exit 0

pkill -x swayidle 2>/dev/null || true

exec swayidle -w \
    before-sleep 'swaylock -fF -i "$HOME/Pictures/lockscreen/VIM.png"' \
    timeout 300 'if ! pgrep -x "motrix" >/dev/null; then brightnessctl -s set 0; fi' \
    resume 'brightnessctl -r'
