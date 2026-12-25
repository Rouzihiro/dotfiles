#!/usr/bin/env bash
set -euo pipefail

DEV="/sys/class/ec_gmktec_k12"

if [ ! -r "$DEV/fan1/mode" ] || [ ! -r "$DEV/fan2/mode" ]; then
    # Fallback: read generic Linux hwmon fan + CPU thermal sensors
    temp=""
    rpm=""
    for hw in /sys/class/hwmon/hwmon*; do
        [ -d "$hw" ] || continue
        name=$(cat "$hw/name" 2>/dev/null || true)
        if [ -z "$temp" ]; then
            case "$name" in
                coretemp|k10temp|zenpower|acpitz)
                    for tf in "$hw"/temp*_input; do
                        [ -r "$tf" ] || continue
                        traw=$(cat "$tf" 2>/dev/null || echo "")
                        if [[ "$traw" =~ ^[0-9]+$ ]] && (( traw >= 10000 && traw < 120000 )); then
                            temp="$(( traw / 1000 ))°C"
                            break
                        fi
                    done
                    ;;
            esac
        fi
        if [ -z "$rpm" ]; then
            for ff in "$hw"/fan*_input; do
                [ -r "$ff" ] || continue
                rraw=$(cat "$ff" 2>/dev/null || echo "")
                if [[ "$rraw" =~ ^[0-9]+$ ]]; then
                    rpm="$rraw"
                    break
                fi
            done
        fi
    done
    if [ -n "$rpm" ]; then
        if [ -n "$temp" ]; then
            echo "❂ ${temp} · ${rpm} RPM"
        else
            echo "❂ ${rpm} RPM"
        fi
    else
        echo "❂ —"
    fi
    exit 0
fi

temp="—"
if [ -r "$DEV/temp1/temp" ]; then
    t_raw="$(<"$DEV/temp1/temp")"
    if [[ "$t_raw" =~ ^[0-9]+$ ]] && (( t_raw >= 10 && t_raw < 120 )); then
        temp="${t_raw}°C"
    fi
fi

m1="$(<"$DEV/fan1/mode")"
m2="$(<"$DEV/fan2/mode")"
l1="$(cat "$DEV/fan1/level" 2>/dev/null || true)"
l2="$(cat "$DEV/fan2/level" 2>/dev/null || true)"

if [ "$m1" = "auto" ] && [ "$m2" = "auto" ]; then
    echo "❂ ${temp} · Auto"
elif [ "$m1" = "curve" ] && [ "$m2" = "curve" ]; then
    echo "❂ ${temp} · Curve"
elif [ "$m1" = "fixed" ] && [ "$m2" = "fixed" ] && [ -n "$l1" ] && [ "$l1" = "$l2" ]; then
    echo "❂ ${temp} · S${l1}"
else
    echo "❂ ${temp}"
fi
