#!/usr/bin/env bash
# Builds dist/paranoid_<version>_amd64.deb from target/release/paranoid.
# Needs `dpkg-deb` (preinstalled on Debian/Ubuntu and on GitHub ubuntu runners).
set -euo pipefail
cd "$(dirname "$0")/../.."
BIN=target/release/paranoid
[ -x "$BIN" ] || { echo "build first: cargo build --release -p paranoid-app" >&2; exit 1; }
command -v dpkg-deb >/dev/null || { echo "dpkg-deb not found: install dpkg" >&2; exit 1; }
VERSION=$(grep -m1 '^version' Cargo.toml | sed 's/.*"\(.*\)"/\1/')
ARCH=amd64
ROOT=dist/deb-root
rm -rf "$ROOT" && mkdir -p "$ROOT/DEBIAN" "$ROOT/usr/bin" "$ROOT/usr/share/applications" \
  "$ROOT/usr/share/icons/hicolor/256x256/apps" "$ROOT/usr/share/icons/hicolor/512x512/apps"

install -m755 "$BIN" "$ROOT/usr/bin/paranoid"
install -m644 packaging/linux/paranoid.desktop "$ROOT/usr/share/applications/paranoid.desktop"
install -m644 crates/paranoid-app/assets/icon-256.png "$ROOT/usr/share/icons/hicolor/256x256/apps/paranoid.png"
install -m644 crates/paranoid-app/assets/icon-512.png "$ROOT/usr/share/icons/hicolor/512x512/apps/paranoid.png"

INSTALLED_SIZE=$(du -sk "$ROOT/usr" | cut -f1)
# libGL / libxkbcommon / wayland / X11 libs are dlopen()ed at runtime by winit + glow,
# so they do not show up in ldd: declare them explicitly.
cat > "$ROOT/DEBIAN/control" <<CTRL
Package: paranoid-password-manager
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE}
Depends: libc6, libgcc-s1, libgl1, libxkbcommon0
Recommends: libegl1, libwayland-client0, libwayland-egl1, libxkbcommon-x11-0, libxcursor1, libxi6, libxrandr2, xdg-desktop-portal
Maintainer: Fabio Rotondo <fsoft72@users.noreply.github.com>
Homepage: https://github.com/fsoft72/paranoid_password_manager
Description: Paranoid Password Manager (desktop)
 Offline-first password manager with AES-256-GCM encrypted vaults
 and optional Google Drive sync.
CTRL

# Directories must be 0755 regardless of the caller's umask
find "$ROOT" -type d -exec chmod 755 {} +
mkdir -p dist
dpkg-deb --root-owner-group --build "$ROOT" "dist/paranoid_${VERSION}_${ARCH}.deb"
rm -rf "$ROOT"
echo "dist/ now contains:"; ls -la dist
