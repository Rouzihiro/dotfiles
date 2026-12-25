#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ACPI_PROFILE="/sys/firmware/acpi/platform_profile"

get_profile() {
    local val
    val=$(busctl get-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles org.freedesktop.UPower.PowerProfiles ActiveProfile 2>/dev/null | awk -F'"' '{print $2}' || true)
    if [ -n "$val" ]; then
        printf '%s\n' "$val"
        return 0
    fi
    val=$(busctl get-property net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles ActiveProfile 2>/dev/null | awk -F'"' '{print $2}' || true)
    if [ -n "$val" ]; then
        printf '%s\n' "$val"
        return 0
    fi
    if [ -r "$ACPI_PROFILE" ]; then
        val=$(tr -d ' \t\r\n' < "$ACPI_PROFILE" 2>/dev/null || true)
        case "$val" in
            low-power) echo "power-saver"; return 0 ;;
            balanced|balanced-performance) echo "balanced"; return 0 ;;
            performance) echo "performance"; return 0 ;;
        esac
    fi
}

set_profile() {
    local target="$1" acpi_val
    if busctl set-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles org.freedesktop.UPower.PowerProfiles ActiveProfile s "$target" 2>/dev/null; then
        :
    elif busctl set-property net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles ActiveProfile s "$target" 2>/dev/null; then
        :
    elif [ -w "$ACPI_PROFILE" ]; then
        case "$target" in
            power-saver) acpi_val="low-power" ;;
            *) acpi_val="$target" ;;
        esac
        printf '%s' "$acpi_val" > "$ACPI_PROFILE" 2>/dev/null || true
    fi
    "$SCRIPT_DIR/mango-shell" refresh powerprofile >/dev/null 2>&1 || true
}

case "${1:-status}" in
    status)
        case "$(get_profile)" in
            performance) echo "⚡ Perf" ;;
            balanced)    echo "◐ Bal" ;;
            power-saver) echo "○ Eco" ;;
            *)           echo "◆ —" ;;
        esac
        ;;
    cycle)
        case "$(get_profile)" in
            power-saver) set_profile balanced ;;
            balanced)    set_profile performance ;;
            *)           set_profile power-saver ;;
        esac
        ;;
    menu)
        cur="$(get_profile)"
        m_perf="   ⚡ Performance"
        m_bal="   ◐ Balanced"
        m_eco="   ○ Eco (Power Saver)"
        case "$cur" in
            performance) m_perf="●  ⚡ Performance" ;;
            balanced)    m_bal="●  ◐ Balanced" ;;
            power-saver) m_eco="●  ○ Eco (Power Saver)" ;;
        esac
        choice=$(printf '%s\n' "$m_perf" "$m_bal" "$m_eco" \
            | fuzzel --dmenu --hide-prompt --minimal-lines --lines 3 --width 30 \
                --horizontal-pad 20 --vertical-pad 16 --line-height 34)
        case "$choice" in
            *Performance*) set_profile performance ;;
            *Balanced*)    set_profile balanced ;;
            *Eco*)         set_profile power-saver ;;
        esac
        ;;
esac
