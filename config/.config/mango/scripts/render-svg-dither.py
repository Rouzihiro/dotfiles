#!/usr/bin/env python3
"""Render SVG wallpapers at native 32-bit float precision and dither cleanly to 8-bit PNG."""
import hashlib
import os
import sys

import cairo
import gi

gi.require_version("Rsvg", "2.0")
from gi.repository import Rsvg  # noqa: E402


def render_svg_dithered(svg_path: str, width: int, height: int, out_path: str | None = None) -> str:
    real = os.path.realpath(svg_path)
    st = os.stat(real)

    if out_path is None:
        key = f"{real}:{st.st_mtime_ns}:{st.st_size}:{width}x{height}:v2".encode("utf-8")
        digest = hashlib.sha256(key).hexdigest()[:16]
        cache_dir = os.path.expanduser("~/.cache/mango-menu/svg-dithered")
        os.makedirs(cache_dir, exist_ok=True)
        dest = os.path.join(cache_dir, f"{digest}.png")
        if os.path.isfile(dest):
            return dest
    else:
        os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
        dest = out_path

    handle = Rsvg.Handle.new_from_file(real)
    ok_sz, sw, sh = handle.get_intrinsic_size_in_pixels()
    if not ok_sz or sw <= 0 or sh <= 0:
        _, _, _, _, has_vb, vb = handle.get_intrinsic_dimensions()
        if has_vb and vb.width > 0 and vb.height > 0:
            sw, sh = float(vb.width), float(vb.height)
        else:
            sw, sh = float(width), float(height)

    # Render in full 32-bit float per channel (RGBA128F) so dark gradients have zero quantization steps
    surf_f = cairo.ImageSurface(cairo.FORMAT_RGBA128F, width, height)
    ctx_f = cairo.Context(surf_f)
    ctx_f.set_source_rgb(0.02, 0.025, 0.035)
    ctx_f.paint()

    scale = max(width / sw, height / sh)
    dw = sw * scale
    dh = sh * scale
    vp = Rsvg.Rectangle()
    vp.x = (width - dw) * 0.5
    vp.y = (height - dh) * 0.5
    vp.width = dw
    vp.height = dh
    handle.render_document(ctx_f, vp)

    # Error-diffusion / high-quality dither down to 8-bit ARGB32 (eliminates visible banding)
    surf_8 = cairo.ImageSurface(cairo.FORMAT_ARGB32, width, height)
    ctx_8 = cairo.Context(surf_8)
    pat = cairo.SurfacePattern(surf_f)
    pat.set_dither(cairo.Dither.BEST)
    ctx_8.set_source(pat)
    ctx_8.paint()

    tmp = f"{dest}.tmp.{os.getpid()}"
    surf_8.write_to_png(tmp)
    os.replace(tmp, dest)
    return dest


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: render-svg-dither.py <svg_path> [width] [height] [out_png]", file=sys.stderr)
        return 2
    svg_path = sys.argv[1]
    width = int(sys.argv[2]) if len(sys.argv) > 2 else 3840
    height = int(sys.argv[3]) if len(sys.argv) > 3 else 2560
    out_png = sys.argv[4] if len(sys.argv) > 4 else None
    result = render_svg_dithered(svg_path, width, height, out_png)
    print(result)
    return 0


if __name__ == "__main__":
    sys.exit(main())
