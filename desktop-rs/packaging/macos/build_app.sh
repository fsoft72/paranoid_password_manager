#!/usr/bin/env bash
# Builds dist/Paranoid.app and dist/Paranoid-<version>-macos.zip from target/release/paranoid.
# Set CODESIGN_IDENTITY to sign (ad-hoc "-" if unset).
set -euo pipefail
cd "$(dirname "$0")/../.."
BIN=target/release/paranoid
[ -x "$BIN" ] || { echo "build first: cargo build --release -p paranoid-app" >&2; exit 1; }
VERSION=$(grep -m1 '^version' Cargo.toml | sed 's/.*"\(.*\)"/\1/')
APP=dist/Paranoid.app
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
install -m755 "$BIN" "$APP/Contents/MacOS/paranoid"
sed "s/@VERSION@/$VERSION/g" packaging/macos/Info.plist > "$APP/Contents/Info.plist"
cp crates/paranoid-app/assets/icon.icns "$APP/Contents/Resources/icon.icns"
codesign --force --deep --sign "${CODESIGN_IDENTITY:--}" "$APP"
(cd dist && ditto -c -k --keepParent Paranoid.app "Paranoid-${VERSION}-macos.zip")
if command -v hdiutil >/dev/null; then
  hdiutil create -volname Paranoid -srcfolder "$APP" -ov -format UDZO "dist/Paranoid-${VERSION}-macos.dmg"
fi
ls -la dist
