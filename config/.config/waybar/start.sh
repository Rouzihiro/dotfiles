#!/usr/bin/env bash

# Stop existing Waybar instances
pkill -x waybar 2>/dev/null || true

# Give Waybar a moment to exit
sleep 0.3

# Select compositor-specific configuration
if [[ -n "${SWAYSOCK:-}" ]]; then
    exec waybar -c "$HOME/.config/waybar/sway.jsonc"
else
    exec waybar -c "$HOME/.config/waybar/mango.jsonc"
fi
