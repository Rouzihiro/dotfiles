# ============================================
# Login environment
# ============================================

# Load shared login environment, if present.
[[ -r "$HOME/.profile" ]] && source "$HOME/.profile"

# ============================================
# TTY1 session selector
# ============================================

# Run only on the first local virtual terminal, never in terminal emulators,
# SSH sessions, or an already-started graphical session.
if [[ -o interactive ]] &&
   [[ "$(tty 2>/dev/null)" == "/dev/tty1" ]] &&
   [[ -z "${WAYLAND_DISPLAY:-}" ]] &&
   [[ -z "${DISPLAY:-}" ]] &&
   [[ -x "$HOME/bin/wm-select" ]]; then
    "$HOME/bin/wm-select"
fi
