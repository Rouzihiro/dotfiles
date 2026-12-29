#!/usr/bin/env bash

# Allow local user access to the X server
xhost "+SI:localuser:$(whoami)"

# Keep touchpad active while typing
xinput list --name-only | while read -r dev; do
    if xinput list-props "$dev" 2>/dev/null | grep -qF "libinput Disable While Typing Enabled"; then
        xinput set-prop "$dev" "libinput Disable While Typing Enabled" 0
        echo "Disabled typing lockout on: $dev"
    fi
done

xinput list --name-only | while read -r dev; do
    if xinput list-props "$dev" 2>/dev/null | grep -qF "libinput Tapping Enabled"; then
        xinput set-prop "$dev" "libinput Tapping Enabled" 1
        echo "Enabled tap-to-click on: $dev"
    fi
done
