#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "$0")/.." && pwd)"
DOTFILES_DIR="$REPO_DIR/dotfiles"

NO_BACKUP=0
NO_GTK=0
NO_ICONS=0
NO_GHOSTTY=0
NO_MAKO=0
NO_GSETTINGS=0
BACKUP_DIR=""

usage() {
  cat <<'EOF'
Usage: restore-theme.sh [options]
  --backup-dir <dir>   Store pre-install backups in <dir>
  --no-backup          Skip creating backups
  --no-gtk             Skip GTK3/GTK4 configs and Colloid-Grey-Dark-Nord theme
  --no-icons           Skip Colloid-Nord-Yaru-Blue icon overlay
  --no-ghostty         Skip Ghostty config and themes
  --no-mako            Skip Mako notification config
  --no-gsettings       Skip GNOME/GTK gsettings updates
  -h, --help           Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --backup-dir)
      if [ $# -lt 2 ]; then
        echo "Error: --backup-dir requires a directory path." >&2
        exit 2
      fi
      BACKUP_DIR="$2"
      shift 2
      ;;
    --backup-dir=*)
      BACKUP_DIR="${1#--backup-dir=}"
      shift
      ;;
    --no-backup) NO_BACKUP=1; shift ;;
    --no-gtk) NO_GTK=1; shift ;;
    --no-icons) NO_ICONS=1; shift ;;
    --no-ghostty) NO_GHOSTTY=1; shift ;;
    --no-mako) NO_MAKO=1; shift ;;
    --no-gsettings) NO_GSETTINGS=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ ! -d "$DOTFILES_DIR" ]; then
  echo "Error: $DOTFILES_DIR not found." >&2
  exit 1
fi

if [ "$NO_BACKUP" -eq 0 ]; then
  STATE_BACKUPS_DIR="$HOME/.local/state/mango-shell/backups"
  if [ -z "$BACKUP_DIR" ]; then
    BACKUP_DIR="$STATE_BACKUPS_DIR/$(date +%Y%m%d-%H%M%S)"
  fi
  mkdir -p "$BACKUP_DIR/files" "$STATE_BACKUPS_DIR"
  touch "$BACKUP_DIR/entries.tsv" "$BACKUP_DIR/gsettings.tsv" "$BACKUP_DIR/manifest.env"
  ln -sfn "$BACKUP_DIR" "$STATE_BACKUPS_DIR/latest"
fi

set_manifest_var() {
  local key="$1"
  local val="$2"
  [ "$NO_BACKUP" -eq 0 ] || return 0
  local mf="$BACKUP_DIR/manifest.env"
  if [ -f "$mf" ] && grep -q "^${key}=" "$mf"; then
    local tmp="${mf}.tmp"
    grep -v "^${key}=" "$mf" > "$tmp" || true
    mv "$tmp" "$mf"
  fi
  printf '%s=%q\n' "$key" "$val" >> "$mf"
}

backup_entry() {
  local rel="$1"
  [ "$NO_BACKUP" -eq 0 ] || return 0
  local log="$BACKUP_DIR/entries.tsv"
  if awk -F'\t' -v p="$rel" '$1 == p { found=1; exit } END { exit !found }' "$log" 2>/dev/null; then
    return 0
  fi
  local src="$HOME/$rel"
  if [ -e "$src" ] || [ -L "$src" ]; then
    local dst="$BACKUP_DIR/files/$rel"
    mkdir -p "$(dirname "$dst")"
    cp -a "$src" "$dst"
    printf '%s\t1\n' "$rel" >> "$log"
  else
    printf '%s\t0\n' "$rel" >> "$log"
  fi
}

snapshot_and_set_gsetting() {
  local schema="$1"
  local key="$2"
  local val="$3"
  if [ "$NO_BACKUP" -eq 0 ]; then
    local gfile="$BACKUP_DIR/gsettings.tsv"
    if ! awk -F'\t' -v s="$schema" -v k="$key" '$1 == s && $2 == k { found=1; exit } END { exit !found }' "$gfile" 2>/dev/null; then
      local cur
      cur="$(gsettings get "$schema" "$key" 2>/dev/null || printf '__UNSET__')"
      printf '%s\t%s\t%s\n' "$schema" "$key" "$cur" >> "$gfile"
    fi
  fi
  gsettings set "$schema" "$key" "$val" 2>/dev/null || true
}

# GTK3, GTK4 & Colloid-Grey-Dark-Nord system theme
if [ "$NO_GTK" -eq 0 ]; then
  mkdir -p "$HOME/.config/gtk-4.0" "$HOME/.config/gtk-3.0" "$HOME/.local/share/themes"
  shopt -s nullglob dotglob
  for src in "$DOTFILES_DIR/gtk-4.0/"*; do
    name="$(basename "$src")"
    backup_entry ".config/gtk-4.0/$name"
    rm -rf "$HOME/.config/gtk-4.0/$name"
    cp -a "$src" "$HOME/.config/gtk-4.0/$name"
  done
  for src in "$DOTFILES_DIR/gtk-3.0/"*; do
    name="$(basename "$src")"
    backup_entry ".config/gtk-3.0/$name"
    rm -rf "$HOME/.config/gtk-3.0/$name"
    cp -a "$src" "$HOME/.config/gtk-3.0/$name"
  done
  shopt -u nullglob dotglob

  backup_entry ".local/share/themes/Colloid-Grey-Dark-Nord"
  rm -rf "$HOME/.local/share/themes/Colloid-Grey-Dark-Nord"
  cp -a "$DOTFILES_DIR/themes/Colloid-Grey-Dark-Nord" "$HOME/.local/share/themes/Colloid-Grey-Dark-Nord"
  set_manifest_var "INSTALLED_GTK" "1"
fi

# Colloid-Nord-Yaru-Blue folder & Files icon overlay
ICON_DST="$HOME/.local/share/icons/Colloid-Nord-Yaru-Blue"
ICON_BACKUP="$HOME/.local/share/icons/.Colloid-Nord-Yaru-Blue-places-orig"
if [ "$NO_ICONS" -eq 0 ] && [ -d "$DOTFILES_DIR/icons/Colloid-Nord-Yaru-Blue" ]; then
  mkdir -p "$HOME/.local/share/icons"
  backup_entry ".local/share/icons/Colloid-Nord-Yaru-Blue"
  mkdir -p "$ICON_DST"
  cp -a "$DOTFILES_DIR/icons/Colloid-Nord-Yaru-Blue/." "$ICON_DST/"
  if [ -d "$HOME/.local/share/icons/Colloid-Nord-Light" ]; then
    for ctx in actions categories devices emblems mimetypes; do
      if [ -d "$HOME/.local/share/icons/Colloid-Nord-Light/$ctx" ] && [ ! -e "$ICON_DST/$ctx" ] && [ ! -L "$ICON_DST/$ctx" ]; then
        ln -s "../Colloid-Nord-Light/$ctx" "$ICON_DST/$ctx"
      fi
    done
    mkdir -p "$ICON_DST/places" "$ICON_DST/apps"
    if [ -d "$HOME/.local/share/icons/Colloid-Nord-Light/places/symbolic" ] && [ ! -e "$ICON_DST/places/symbolic" ] && [ ! -L "$ICON_DST/places/symbolic" ]; then
      ln -s "../../Colloid-Nord-Light/places/symbolic" "$ICON_DST/places/symbolic"
    fi
    if [ -d "$HOME/.local/share/icons/Colloid-Nord-Light/apps/symbolic" ] && [ ! -e "$ICON_DST/apps/symbolic" ] && [ ! -L "$ICON_DST/apps/symbolic" ]; then
      ln -s "../../Colloid-Nord-Light/apps/symbolic" "$ICON_DST/apps/symbolic"
    fi
  fi
  if [ -d "$HOME/.local/share/icons/Colloid-Nord-Dark/status" ] && [ ! -e "$ICON_DST/status" ] && [ ! -L "$ICON_DST/status" ]; then
    ln -s "../Colloid-Nord-Dark/status" "$ICON_DST/status"
  fi
  for ctx in actions apps categories devices emblems mimetypes places status; do
    if [ -e "$ICON_DST/$ctx" ]; then
      for scale in 2x 3x; do
        if [ ! -e "$ICON_DST/$ctx@$scale" ] && [ ! -L "$ICON_DST/$ctx@$scale" ]; then
          ln -s "$ctx" "$ICON_DST/$ctx@$scale"
        fi
      done
    fi
  done
  if [ -d "$ICON_BACKUP" ]; then
    mkdir -p "$ICON_BACKUP/apps/scalable" "$ICON_BACKUP/apps/22"
    [ -f "$ICON_DST/apps/scalable/file-manager.svg" ] && cp -a "$ICON_DST/apps/scalable/file-manager.svg" "$ICON_BACKUP/apps/scalable/file-manager.svg"
    [ -f "$ICON_DST/apps/22/system-file-manager.svg" ] && cp -a "$ICON_DST/apps/22/system-file-manager.svg" "$ICON_BACKUP/apps/22/system-file-manager.svg"
  fi
  set_manifest_var "INSTALLED_ICON_OVERLAY" "1"
fi

# Ghostty configuration & themes
if [ "$NO_GHOSTTY" -eq 0 ]; then
  mkdir -p "$HOME/.config/ghostty/themes"
  backup_entry ".config/ghostty/config.ghostty"
  cp -a "$DOTFILES_DIR/ghostty/config.ghostty" "$HOME/.config/ghostty/config.ghostty"
  shopt -s nullglob dotglob
  for src in "$DOTFILES_DIR/ghostty/themes/"*; do
    name="$(basename "$src")"
    backup_entry ".config/ghostty/themes/$name"
    cp -a "$src" "$HOME/.config/ghostty/themes/$name"
  done
  shopt -u nullglob dotglob
  set_manifest_var "INSTALLED_GHOSTTY" "1"
fi

# Mako notification daemon
if [ "$NO_MAKO" -eq 0 ]; then
  mkdir -p "$HOME/.config/mako"
  backup_entry ".config/mako/config"
  cp -a "$DOTFILES_DIR/mako/config" "$HOME/.config/mako/config"
  set_manifest_var "INSTALLED_MAKO" "1"
fi

# Desktop gsettings
if [ "$NO_GSETTINGS" -eq 0 ] && command -v gsettings >/dev/null 2>&1; then
  if [ "$NO_GTK" -eq 0 ]; then
    snapshot_and_set_gsetting org.gnome.desktop.interface color-scheme 'prefer-dark'
    snapshot_and_set_gsetting org.gnome.desktop.interface gtk-theme 'Colloid-Grey-Dark-Nord'
    snapshot_and_set_gsetting org.gnome.desktop.interface font-name 'Adwaita Sans 11'
    snapshot_and_set_gsetting org.gnome.desktop.interface document-font-name 'Adwaita Sans 12'
    snapshot_and_set_gsetting org.gnome.desktop.interface monospace-font-name 'Adwaita Mono 11'
    snapshot_and_set_gsetting org.gnome.desktop.interface cursor-theme 'Adwaita'
    snapshot_and_set_gsetting org.gnome.TextEditor recolor-window false
    set_manifest_var "INSTALLED_GSETTINGS" "1"
  fi

  if [ "$NO_ICONS" -eq 0 ]; then
    if [ -d "$ICON_DST" ] || [ -d "/usr/share/icons/Colloid-Nord-Yaru-Blue" ]; then
      snapshot_and_set_gsetting org.gnome.desktop.interface icon-theme 'Colloid-Nord-Yaru-Blue'
      set_manifest_var "INSTALLED_GSETTINGS" "1"
      COLLOID_SCALABLE="$ICON_DST/apps/scalable"
      BASE_BRAVE="$HOME/.local/share/icons/Colloid-Nord/apps/scalable/brave.svg"
      if [ -f "$COLLOID_SCALABLE/brave.svg" ] && [ ! -e "$COLLOID_SCALABLE/brave-origin.svg" ]; then
        ln -sf brave.svg "$COLLOID_SCALABLE/brave-origin.svg" || true
      elif [ -f "$BASE_BRAVE" ] && [ ! -e "$COLLOID_SCALABLE/brave-origin.svg" ]; then
        ln -sf "../../../Colloid-Nord/apps/scalable/brave.svg" "$COLLOID_SCALABLE/brave-origin.svg" || true
      fi
      command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$ICON_DST" >/dev/null 2>&1 || true
      command -v gtk4-update-icon-cache >/dev/null 2>&1 && gtk4-update-icon-cache -f -t "$ICON_DST" >/dev/null 2>&1 || true
    else
      echo "Note: Icon theme 'Colloid-Nord-Yaru-Blue' not found — install it into ~/.local/share/icons/ if needed."
    fi
  fi
fi

if [ "$NO_MAKO" -eq 0 ] && [ "${MANGO_SKIP_RELOAD:-0}" != "1" ] && command -v makoctl >/dev/null 2>&1 && pgrep -x mako >/dev/null 2>&1; then
  makoctl reload >/dev/null 2>&1 || true
fi

echo "Theme restoration complete:"
[ "$NO_GTK" -eq 0 ] && echo "  - GTK4/GTK3: $HOME/.config/gtk-4.0/, $HOME/.config/gtk-3.0/, $HOME/.local/share/themes/Colloid-Grey-Dark-Nord"
[ "$NO_ICONS" -eq 0 ] && echo "  - Icons:     $ICON_DST"
[ "$NO_GHOSTTY" -eq 0 ] && echo "  - Ghostty:   $HOME/.config/ghostty/"
[ "$NO_MAKO" -eq 0 ] && echo "  - Mako:      $HOME/.config/mako/config"
[ "$NO_BACKUP" -eq 0 ] && echo "  - Backup:    $BACKUP_DIR"
echo
echo "If MangoWM/mango-shell are already running, reload if needed:"
echo "  mmsg dispatch reload_config && \"\$HOME/.config/mango/scripts/mango-shell\" restart"
