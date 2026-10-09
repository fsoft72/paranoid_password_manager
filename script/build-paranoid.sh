#!/usr/bin/env bash
# Builds the release version of desktop-rs and installs it into bin/paranoid.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESKTOP_DIR="$ROOT_DIR/desktop-rs"
BIN_DIR="$ROOT_DIR/bin"
BIN_NAME="paranoid"

command -v cargo >/dev/null 2>&1 || { echo "error: cargo not found in PATH" >&2; exit 1; }

echo "Building $BIN_NAME (release)..."
cargo build --release --manifest-path "$DESKTOP_DIR/Cargo.toml" -p paranoid-app --bin "$BIN_NAME"

SRC="$DESKTOP_DIR/target/release/$BIN_NAME"
[ -f "$SRC" ] || { echo "error: build output not found: $SRC" >&2; exit 1; }

mkdir -p "$BIN_DIR"
install -m 755 "$SRC" "$BIN_DIR/$BIN_NAME"
echo "Installed: $BIN_DIR/$BIN_NAME"
