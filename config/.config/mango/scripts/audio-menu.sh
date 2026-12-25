#!/usr/bin/env bash
set -euo pipefail

python3 - <<'PY'
import json, re, subprocess, sys

def_out = subprocess.check_output(["wpctl", "inspect", "@DEFAULT_AUDIO_SINK@"], text=True)
m = re.search(r"id\s+(\d+),", def_out)
default_id = int(m.group(1)) if m else -1

nodes = json.loads(subprocess.check_output(["pw-dump"], text=True))
sinks = []
for obj in nodes:
    if obj.get("type") == "PipeWire:Interface:Node":
        props = obj.get("info", {}).get("props", {})
        if props.get("media.class") == "Audio/Sink":
            sid = obj["id"]
            desc = props.get("node.description") or props.get("node.nick") or props.get("node.name") or f"Sink {sid}"
            prefix = "● " if sid == default_id else "  "
            sinks.append((sid, f"{prefix}{desc}"))

if not sinks:
    sys.exit(0)

menu_input = "\n".join(label for _, label in sinks) + "\n"
proc = subprocess.run(
    [
        "fuzzel", "--dmenu", "--index", "--minimal-lines",
        "--lines", str(min(len(sinks), 8)),
        "--width", "48",
        "--prompt", "♪  ",
        "--placeholder", "Select output device...",
        "--horizontal-pad", "22",
        "--vertical-pad", "18",
        "--line-height", "32",
    ],
    input=menu_input,
    text=True,
    capture_output=True,
)
if proc.returncode != 0 or not proc.stdout.strip():
    sys.exit(0)
idx = int(proc.stdout.strip())
if 0 <= idx < len(sinks):
    subprocess.run(["wpctl", "set-default", str(sinks[idx][0])], check=False)
PY
