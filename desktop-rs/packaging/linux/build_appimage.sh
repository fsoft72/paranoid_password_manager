#!/usr/bin/env bash
# Builds dist/Paranoid-x86_64.AppImage (and a tar.gz) from target/release/paranoid.
# Needs `appimagetool` on PATH or APPIMAGETOOL=/path/to/appimagetool.
set -euo pipefail
cd "$(dirname "$0")/../.."
BIN=target/release/paranoid
[ -x "$BIN" ] || { echo "build first: cargo build --release -p paranoid-app" >&2; exit 1; }
VERSION=$(grep -m1 '^version' Cargo.toml | sed 's/.*"\(.*\)"/\1/')
rm -rf dist/AppDir && mkdir -p dist/AppDir/usr/bin
install -m755 "$BIN" dist/AppDir/usr/bin/paranoid
cp packaging/linux/paranoid.desktop dist/AppDir/paranoid.desktop
cp crates/paranoid-app/assets/icon-256.png dist/AppDir/paranoid.png
cat > dist/AppDir/AppRun <<'RUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/bin/paranoid" "$@"
RUN
chmod +x dist/AppDir/AppRun

tar -C dist/AppDir/usr/bin -czf "dist/paranoid-${VERSION}-linux-x86_64.tar.gz" paranoid

TOOL="${APPIMAGETOOL:-$(command -v appimagetool || true)}"
if [ -z "$TOOL" ]; then
  echo "appimagetool not found: downloading"
  curl -fsSL -o dist/appimagetool https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
  chmod +x dist/appimagetool
  TOOL=dist/appimagetool
fi
# --appimage-extract-and-run lets it work where FUSE is unavailable (CI, containers)
ARCH=x86_64 "$TOOL" --appimage-extract-and-run dist/AppDir "dist/Paranoid-${VERSION}-x86_64.AppImage"
echo "dist/ now contains:"; ls -la dist
