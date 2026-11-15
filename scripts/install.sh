#!/usr/bin/env bash
# Builds the release version of Paranoid and installs it on the system:
# binary, application icons and a .desktop launcher.
#
# Usage:
#   scripts/install.sh            user install into ~/.local (no root needed)
#   scripts/install.sh --system   system-wide install into /usr/local (uses sudo)
#   scripts/install.sh --uninstall [--system]
#   PREFIX=/opt/paranoid scripts/install.sh   custom prefix
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASSETS_DIR="$ROOT_DIR/desktop-rs/crates/paranoid-app/assets"
APP_NAME="Paranoid Password Manager"
BIN_NAME="paranoid"

SYSTEM=0
UNINSTALL=0
for arg in "$@"; do
  case "$arg" in
    --system) SYSTEM=1 ;;
    --uninstall) UNINSTALL=1 ;;
    -h|--help) sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option: $arg" >&2; exit 1 ;;
  esac
done

if [ "$SYSTEM" -eq 1 ]; then
  PREFIX="${PREFIX:-/usr/local}"
else
  PREFIX="${PREFIX:-$HOME/.local}"
fi

BIN_DIR="$PREFIX/bin"
APPS_DIR="$PREFIX/share/applications"
ICON_ROOT="$PREFIX/share/icons/hicolor"
ICON_SIZES=(256 512)

# Runs a command, through sudo when the target is not writable by the current user.
_run() {
  if [ "$SYSTEM" -eq 1 ] && [ "$(id -u)" -ne 0 ]; then
    sudo "$@"
  else
    "$@"
  fi
}

# Refreshes desktop and icon caches when the tools are available.
_refresh_caches() {
  if command -v update-desktop-database >/dev/null 2>&1; then
    _run update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    _run gtk-update-icon-cache -q -t -f "$ICON_ROOT" >/dev/null 2>&1 || true
  fi
}

if [ "$UNINSTALL" -eq 1 ]; then
  _run rm -f "$BIN_DIR/$BIN_NAME" "$APPS_DIR/$BIN_NAME.desktop"
  for size in "${ICON_SIZES[@]}"; do
    _run rm -f "$ICON_ROOT/${size}x${size}/apps/$BIN_NAME.png"
  done
  _refresh_caches
  echo "Uninstalled $APP_NAME from $PREFIX"
  exit 0
fi

for size in "${ICON_SIZES[@]}"; do
  [ -f "$ASSETS_DIR/icon-$size.png" ] || { echo "error: missing icon: $ASSETS_DIR/icon-$size.png" >&2; exit 1; }
done

# 0. Report existing installs (the target is overwritten; other copies are only reported).
if [ -f "$BIN_DIR/$BIN_NAME" ]; then
  echo "Found existing install: $BIN_DIR/$BIN_NAME ($(date -r "$BIN_DIR/$BIN_NAME" '+%Y-%m-%d %H:%M')), it will be replaced"
fi
for other in "$HOME/.local/bin/$BIN_NAME" /usr/local/bin/$BIN_NAME /usr/bin/$BIN_NAME; do
  [ "$other" != "$BIN_DIR/$BIN_NAME" ] && [ -f "$other" ] && echo "note: another copy exists at $other (not touched)" >&2
done

# 1. Release build (embeds the Google OAuth client from .env, see build-paranoid.sh).
"$ROOT_DIR/scripts/build-paranoid.sh"
SRC="$ROOT_DIR/bin/$BIN_NAME"
[ -f "$SRC" ] || { echo "error: build output not found: $SRC" >&2; exit 1; }

# 2. Desktop entry (generated in a temp dir, Exec uses the absolute install path).
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
cat > "$TMP_DIR/$BIN_NAME.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Version=1.0
Name=$APP_NAME
GenericName=Password Manager
Comment=The final password manager you'll ever need
Exec=$BIN_DIR/$BIN_NAME
Icon=$BIN_NAME
Categories=Utility;Security;
Keywords=password;vault;security;2fa;totp;
Terminal=false
StartupWMClass=$BIN_NAME
DESKTOP

# 3. Install binary, icons, launcher.
_run install -d "$BIN_DIR" "$APPS_DIR"
_run install -m 755 "$SRC" "$BIN_DIR/$BIN_NAME"
for size in "${ICON_SIZES[@]}"; do
  _run install -d "$ICON_ROOT/${size}x${size}/apps"
  _run install -m 644 "$ASSETS_DIR/icon-$size.png" "$ICON_ROOT/${size}x${size}/apps/$BIN_NAME.png"
done
_run install -m 644 "$TMP_DIR/$BIN_NAME.desktop" "$APPS_DIR/$BIN_NAME.desktop"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$APPS_DIR/$BIN_NAME.desktop" || echo "warning: desktop file validation reported issues" >&2
fi
_refresh_caches

echo "Installed $APP_NAME into $PREFIX"
echo "  binary:   $BIN_DIR/$BIN_NAME"
echo "  launcher: $APPS_DIR/$BIN_NAME.desktop"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "note: $BIN_DIR is not in PATH" >&2 ;;
esac
