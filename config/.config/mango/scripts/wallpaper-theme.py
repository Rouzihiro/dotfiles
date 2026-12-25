#!/usr/bin/env python3
"""
Opaque Wallpaper-Tinting Engine for MangoWM (GTK4, Brave/Chromium, Ghostty, MangoBar, Mango-Menu).
Generates subtle dark-tinted neutral surfaces from the active wallpaper with 0% blur/transparency.
"""

from __future__ import annotations

import colorsys
import fcntl
import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
from typing import Dict, List

from PIL import Image, ImageOps

RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
LOCK_PATH = os.path.join(RUNTIME_DIR, "mango-theme.lock")
DISABLE_FLAG = os.path.expanduser("~/.config/mango/disable-wallpaper-theme")
BACKUP_DIR = os.path.expanduser("~/.config/mango/theme-backup")
THEME_JSON_PATH = os.path.expanduser("~/.config/mango/theme.json")
GTK4_COLORS_PATH = os.path.expanduser("~/.config/gtk-4.0/mango-wallpaper-colors.css")
MANGOBAR_CSS_PATH = os.path.expanduser("~/.config/mangobar/style.css")
GHOSTTY_THEME_PATH = os.path.expanduser("~/.config/ghostty/themes/Neutral Dark")
MANGO_SHELL_BIN = os.path.expanduser("~/.config/mango/scripts/mango-shell")

NEUTRAL_PALETTE: Dict[str, str] = {
    "mode": "neutral",
    "bg": "#141414",
    "dialog": "#1c1c1c",
    "popover": "#1e1e1e",
    "thumb": "#202020",
    "elevated": "#242424",
    "hover_btn": "#282828",
    "border": "#2a2a2a",
    "border_strong": "#2e2e2e",
    "border_focus": "#525252",
    "sep": "#262626",
    "trough": "#2c2c2c",
    "scrollbar": "#3a3a3a",
    "scrollbar_hover": "#555555",
    "selection": "#383838",
    "active_bg": "#f2f2f2",
    "fg_main": "#ffffff",
    "fg_soft": "#d4d4d4",
    "fg_list": "#c8c8c8",
    "fg_muted": "#8c8c8c",
    "fg_dim": "#787878",
    "fg_icon": "#9a9a9a",
    "fg_dark": "#141414",
    "alert_bg": "#4a262a",
    "alert_fg": "#f2c4c9",
    "wp_frame_hover": "#7a7a7a",
    "scale_highlight": "#e0e0e0",
}


def _hls_hex(h: float, l: float, s: float) -> str:
    r, g, b = colorsys.hls_to_rgb(h % 1.0, max(0.0, min(1.0, l)), max(0.0, min(1.0, s)))
    return f"#{round(r * 255):02x}{round(g * 255):02x}{round(b * 255):02x}"


def extract_palette(image_path: str) -> Dict[str, str]:
    with Image.open(image_path) as img:
        img = ImageOps.exif_transpose(img)
        if img.mode != "RGB":
            img = img.convert("RGB")
        small = img.resize((128, 72), Image.Resampling.BILINEAR)
        pixels = list(small.get_flattened_data() if hasattr(small, "get_flattened_data") else small.getdata())

    bins = [0.0] * 36
    total_w = 0.0
    pix_data = []

    for r_i, g_i, b_i in pixels:
        rf, gf, bf = r_i / 255.0, g_i / 255.0, b_i / 255.0
        mx = max(rf, gf, bf)
        mn = min(rf, gf, bf)
        diff = mx - mn
        v = mx
        s = 0.0 if mx == 0.0 else diff / mx
        if s < 0.16 or v < 0.10 or v > 0.94 or diff == 0.0:
            continue
        if mx == rf:
            h = ((gf - bf) / diff) % 6.0
        elif mx == gf:
            h = (bf - rf) / diff + 2.0
        else:
            h = (rf - gf) / diff + 4.0
        h /= 6.0
        w = (s ** 1.25) * (0.35 + 0.65 * v)
        bidx = int(h * 36.0) % 36
        bins[bidx] += w
        total_w += w
        pix_data.append((bidx, h, s, w))

    if not pixels or (total_w / len(pixels)) < 0.025:
        pal = dict(NEUTRAL_PALETTE)
        pal["source"] = os.path.realpath(image_path)
        return pal

    peak_bin = max(
        range(36),
        key=lambda i: bins[(i - 1) % 36] + bins[i] + bins[(i + 1) % 36],
    )
    allowed = {(peak_bin - 1) % 36, peak_bin, (peak_bin + 1) % 36}

    sin_sum = 0.0
    cos_sum = 0.0
    sat_sum = 0.0
    cluster_w = 0.0
    for bidx, h, s, w in pix_data:
        if bidx in allowed:
            ang = h * 2.0 * math.pi
            sin_sum += w * math.sin(ang)
            cos_sum += w * math.cos(ang)
            sat_sum += w * s
            cluster_w += w

    if cluster_w <= 0.0:
        pal = dict(NEUTRAL_PALETTE)
        pal["source"] = os.path.realpath(image_path)
        return pal

    hue = (math.atan2(sin_sum, cos_sum) / (2.0 * math.pi)) % 1.0
    avg_s = sat_sum / cluster_w
    s_scale = max(0.55, min(1.15, avg_s / 0.55))

    s_bg = min(0.22, 0.16 * s_scale)
    s_hi = min(0.20, 0.14 * s_scale)
    s_fg = min(0.12, 0.08 * s_scale)
    s_act = min(0.14, 0.10 * s_scale)

    bg = _hls_hex(hue, 0.082, s_bg)
    return {
        "mode": "tinted",
        "hue_deg": f"{round(hue * 360.0, 1)}",
        "source": os.path.realpath(image_path),
        "bg": bg,
        "dialog": _hls_hex(hue, 0.112, s_bg),
        "popover": _hls_hex(hue, 0.122, s_bg),
        "thumb": _hls_hex(hue, 0.130, s_bg),
        "elevated": _hls_hex(hue, 0.148, s_bg),
        "hover_btn": _hls_hex(hue, 0.165, s_hi),
        "border": _hls_hex(hue, 0.185, s_hi),
        "border_strong": _hls_hex(hue, 0.215, s_hi),
        "border_focus": _hls_hex(hue, 0.340, s_hi),
        "sep": _hls_hex(hue, 0.160, s_hi),
        "trough": _hls_hex(hue, 0.180, s_hi),
        "scrollbar": _hls_hex(hue, 0.240, s_hi),
        "scrollbar_hover": _hls_hex(hue, 0.340, s_hi),
        "selection": _hls_hex(hue, 0.230, s_hi),
        "active_bg": _hls_hex(hue, 0.945, s_act),
        "fg_main": "#ffffff",
        "fg_soft": _hls_hex(hue, 0.840, s_fg),
        "fg_list": _hls_hex(hue, 0.800, s_fg),
        "fg_muted": _hls_hex(hue, 0.560, s_fg),
        "fg_dim": _hls_hex(hue, 0.480, s_fg),
        "fg_icon": _hls_hex(hue, 0.620, s_fg),
        "fg_dark": bg,
        "alert_bg": "#4a262a",
        "alert_fg": "#f2c4c9",
        "wp_frame_hover": _hls_hex(hue, 0.480, s_fg),
        "scale_highlight": _hls_hex(hue, 0.880, s_fg),
    }


def _atomic_write_text(path: str, content: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(content)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, path)


def write_palette_files(pal: Dict[str, str]) -> None:
    _atomic_write_text(THEME_JSON_PATH, json.dumps(pal, indent=2) + "\n")

    gtk_colors = (
        "/* Auto-generated by wallpaper-theme.py — do not edit manually */\n"
        f"@define-color wp_bg {pal['bg']};\n"
        f"@define-color wp_dialog {pal['dialog']};\n"
        f"@define-color wp_popover {pal['popover']};\n"
        f"@define-color wp_thumb {pal['thumb']};\n"
        f"@define-color wp_elevated {pal['elevated']};\n"
    )
    _atomic_write_text(GTK4_COLORS_PATH, gtk_colors)

    if os.path.isfile(MANGOBAR_CSS_PATH):
        with open(MANGOBAR_CSS_PATH, "r", encoding="utf-8") as fh:
            css = fh.read()
        bar_map = {
            "surface-bg": f"{pal['bg']}ff",
            "surface-subtle": f"{pal['dialog']}ff",
            "surface-hover": f"{pal['elevated']}ff",
            "surface-popover": f"{pal['popover']}ff",
            "border-subtle": f"{pal['border_strong']}ff",
            "active-bg": f"{pal['active_bg']}ff",
            "alert-bg": f"{pal['alert_bg']}ff",
            "alert-fg": f"{pal['alert_fg']}ff",
            "fg-main": f"{pal['fg_main']}ff",
            "fg-soft": f"{pal['fg_soft']}ff",
            "fg-muted": f"{pal['fg_muted']}ff",
            "fg-dark": f"{pal['fg_dark']}ff",
        }
        lines = css.splitlines(keepends=True)
        out_lines: List[str] = []
        pat = re.compile(r"^(@define-color\s+([\w-]+)\s+)#[0-9a-fA-F]{6,8}(\s*;.*)$")
        for line in lines:
            m = pat.match(line.rstrip("\r\n"))
            if m and m.group(2) in bar_map:
                eol = "\r\n" if line.endswith("\r\n") else ("\n" if line.endswith("\n") else "")
                out_lines.append(f"{m.group(1)}{bar_map[m.group(2)]}{m.group(3)}{eol}")
            else:
                out_lines.append(line)
        _atomic_write_text(MANGOBAR_CSS_PATH, "".join(out_lines))

    if os.path.isfile(GHOSTTY_THEME_PATH):
        with open(GHOSTTY_THEME_PATH, "r", encoding="utf-8") as fh:
            gtxt = fh.read()
        g_map = {
            "background": pal["bg"],
            "cursor-text": pal["bg"],
            "selection-background": pal["selection"],
        }
        glines = gtxt.splitlines(keepends=True)
        gout: List[str] = []
        gpat = re.compile(r"^(background|cursor-text|selection-background)(\s*=\s*)#[0-9a-fA-F]{6}(.*)$")
        for line in glines:
            m = gpat.match(line.rstrip("\r\n"))
            if m and m.group(1) in g_map:
                eol = "\r\n" if line.endswith("\r\n") else ("\n" if line.endswith("\n") else "")
                gout.append(f"{m.group(1)}{m.group(2)}{g_map[m.group(1)]}{m.group(3)}{eol}")
            else:
                gout.append(line)
        _atomic_write_text(GHOSTTY_THEME_PATH, "".join(gout))


def _reload_targets() -> None:
    if os.path.exists(MANGO_SHELL_BIN):
        try:
            subprocess.run(
                [MANGO_SHELL_BIN, "reload-theme"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=2,
            )
        except Exception:
            pass

    try:
        pids_raw = subprocess.check_output(["pgrep", "-x", "mangobar"], text=True).strip()
        bar_pids = [int(p) for p in pids_raw.splitlines() if p.strip()]
    except subprocess.CalledProcessError:
        bar_pids = []
    if bar_pids:
        for pid in bar_pids:
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError:
                pass
        import time
        time.sleep(0.15)
        try:
            subprocess.Popen(
                ["mangobar"],
                start_new_session=True,
                close_fds=True,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except Exception:
            pass

    try:
        gpids_raw = subprocess.check_output(["pgrep", "-x", "ghostty"], text=True).strip()
        for p in gpids_raw.splitlines():
            if p.strip():
                try:
                    os.kill(int(p), signal.SIGUSR2)
                except OSError:
                    pass
    except subprocess.CalledProcessError:
        pass


def main(argv: List[str]) -> int:
    if len(argv) < 2:
        print("Usage: wallpaper-theme.py {apply <img_path>|preview <img_path>|reset|restore-backups}", file=sys.stderr)
        return 2

    cmd = argv[1]
    if cmd == "preview":
        if len(argv) < 3 or not os.path.isfile(argv[2]):
            print("Bild nicht gefunden", file=sys.stderr)
            return 1
        print(json.dumps(extract_palette(argv[2]), indent=2))
        return 0

    os.makedirs(RUNTIME_DIR, exist_ok=True)
    with open(LOCK_PATH, "w", encoding="utf-8") as lock_fh:
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX)

        if cmd == "apply":
            if len(argv) < 3 or not os.path.isfile(argv[2]):
                print("Bild nicht gefunden", file=sys.stderr)
                return 1
            try:
                os.unlink(DISABLE_FLAG)
            except FileNotFoundError:
                pass
            pal = extract_palette(argv[2])
            write_palette_files(pal)
            _reload_targets()
            return 0

        if cmd == "reset":
            _atomic_write_text(DISABLE_FLAG, "disabled\n")
            write_palette_files(dict(NEUTRAL_PALETTE))
            _reload_targets()
            return 0

        if cmd == "restore-backups":
            _atomic_write_text(DISABLE_FLAG, "disabled\n")
            mappings = [
                (os.path.join(BACKUP_DIR, "gtk4.css.bak"), os.path.expanduser("~/.config/gtk-4.0/gtk.css")),
                (os.path.join(BACKUP_DIR, "mangobar-style.css.bak"), MANGOBAR_CSS_PATH),
                (os.path.join(BACKUP_DIR, "ghostty-neutral-dark.bak"), GHOSTTY_THEME_PATH),
            ]
            for src, dst in mappings:
                if os.path.isfile(src):
                    with open(src, "r", encoding="utf-8") as fh:
                        _atomic_write_text(dst, fh.read())
            for p in (GTK4_COLORS_PATH, THEME_JSON_PATH):
                try:
                    os.unlink(p)
                except FileNotFoundError:
                    pass
            _reload_targets()
            return 0

    print(f"Unbekannter Befehl: {cmd}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
