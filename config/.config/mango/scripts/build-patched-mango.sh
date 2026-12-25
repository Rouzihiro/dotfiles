#!/usr/bin/env bash
set -euo pipefail

# Build and install mangowm 0.19.13 into /usr/local/bin with bundled mango-shell patches:
#   - mangowm-0.19.13-minimize-dir.patch: bar-edge-aware minimize slide directions
#   - mangowm-0.19.13-overview-workarea.patch: full work-area edge-to-edge 3x3 overview
#     respecting bar position (Top/Bottom/Left/Right), style (Full/Floating/Dock), and Auto-Hide
# (leaves the distribution /usr/bin/mango package untouched).
#
# Flags:
#   --keep-deps     Keep any build dependencies installed during this run.
#   --cleanup-deps  Also remove temporary Mango build packages even if they
#                   were already installed before this run.

KEEP_DEPS=0
CLEANUP_DEPS=0

for arg in "$@"; do
    case "$arg" in
        --keep-deps)
            KEEP_DEPS=1
            ;;
        --cleanup-deps)
            CLEANUP_DEPS=1
            ;;
        -h|--help)
            echo "Usage: $(basename "$0") [--keep-deps | --cleanup-deps]"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
MANGO_TAG="0.19.13"

shopt -s nullglob
PATCHES=("$REPO_DIR/patches/mangowm-${MANGO_TAG}-"*.patch)
shopt -u nullglob

if [ "${#PATCHES[@]}" -eq 0 ]; then
    echo "Error: no patches matching mangowm-${MANGO_TAG}-*.patch found in $REPO_DIR/patches" >&2
    exit 1
fi

mapfile -t PATCHES < <(printf '%s\n' "${PATCHES[@]}" | LC_ALL=C sort)

MISSING=()
TEMP_BUILD_DEPS=(
    meson ninja-build scenefx-devel wlroots-devel wayland-protocols-devel
    libinput-devel pixman-devel libdrm-devel libxcb-devel xcb-util-wm-devel
    cjson-devel pango-devel cairo-devel libglvnd-devel
)

if command -v dnf >/dev/null 2>&1; then
    DEPS=(
        git meson ninja-build gcc pkgconf-pkg-config
        scenefx-devel wlroots-devel wayland-devel wayland-protocols-devel
        libinput-devel libxkbcommon-devel pixman-devel pcre2-devel
        libdrm-devel libxcb-devel xcb-util-wm-devel cjson-devel
        pango-devel cairo-devel libglvnd-devel
    )
    for pkg in "${DEPS[@]}"; do
        if ! rpm -q "$pkg" >/dev/null 2>&1; then
            MISSING+=("$pkg")
        fi
    done
    if [ "${#MISSING[@]}" -gt 0 ]; then
        echo "Installing missing Fedora build dependencies: ${MISSING[*]}"
        sudo dnf install -y "${MISSING[@]}"
    fi
elif command -v pacman >/dev/null 2>&1; then
    echo "Checking Arch build dependencies (ensure git, meson, ninja, scenefx, wlroots, wayland-protocols, libinput, pixman, libdrm, libxcb, xcb-util-wm, cjson, pango, cairo, libglvnd are installed)."
fi

WORKDIR="$(mktemp -d)"
cleanup() {
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

echo "Cloning mangowm $MANGO_TAG..."
git clone --branch "$MANGO_TAG" --depth 1 https://github.com/mangowm/mango.git "$WORKDIR/mango"
cd "$WORKDIR/mango"

for patch_file in "${PATCHES[@]}"; do
    echo "Applying patch: $(basename "$patch_file")"
    git apply --check "$patch_file"
    git apply "$patch_file"
done

echo "Configuring meson build..."
meson setup build --prefix=/usr/local --buildtype=release
echo "Compiling with ninja..."
ninja -C build

echo "Installing mango and mmsg to /usr/local/bin..."
sudo install -m 755 build/mango /usr/local/bin/mango
sudo install -m 755 build/mmsg /usr/local/bin/mmsg

if command -v dnf >/dev/null 2>&1 && [ "$KEEP_DEPS" -eq 0 ]; then
    TO_REMOVE=()
    if [ "$CLEANUP_DEPS" -eq 1 ]; then
        for pkg in "${TEMP_BUILD_DEPS[@]}"; do
            if rpm -q "$pkg" >/dev/null 2>&1; then
                TO_REMOVE+=("$pkg")
            fi
        done
    else
        TO_REMOVE=("${MISSING[@]}")
    fi

    if [ "${#TO_REMOVE[@]}" -gt 0 ]; then
        echo "Removing temporary build dependencies: ${TO_REMOVE[*]}"
        sudo dnf remove -y "${TO_REMOVE[@]}"
    fi
fi

echo
echo "Done: /usr/local/bin/mango and /usr/local/bin/mmsg installed."
echo "Restart your Wayland session (log out / reboot) to run the patched /usr/local/bin/mango."
echo "Once active, mango-shell will automatically sync minimize_direction with your bar edge."
