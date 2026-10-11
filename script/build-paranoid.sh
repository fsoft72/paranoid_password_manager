#!/usr/bin/env bash
# Builds the release version of desktop-rs and installs it into bin/paranoid.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESKTOP_DIR="$ROOT_DIR/desktop-rs"
BIN_DIR="$ROOT_DIR/bin"
BIN_NAME="paranoid"

command -v cargo >/dev/null 2>&1 || { echo "error: cargo not found in PATH" >&2; exit 1; }

# Reads KEY from the project .env without sourcing it (no code execution) and
# strips optional surrounding quotes. Prints nothing if the key is missing.
_env_value() {
  local file="$ROOT_DIR/.env"
  [ -f "$file" ] || return 0
  grep -E "^$1=" "$file" | tail -n 1 | cut -d= -f2- | sed -E "s/^[\"']//; s/[\"']$//"
}

# Embed the default Google OAuth client at compile time (see session.rs).
# Variables already set in the environment win over the .env values.
export PARANOID_GOOGLE_CLIENT_ID="${PARANOID_GOOGLE_CLIENT_ID:-$(_env_value GOOGLE_CLIENT_ID)}"
export PARANOID_GOOGLE_CLIENT_SECRET="${PARANOID_GOOGLE_CLIENT_SECRET:-$(_env_value GOOGLE_CLIENT_SECRET)}"

if [ -z "$PARANOID_GOOGLE_CLIENT_ID" ] || [ -z "$PARANOID_GOOGLE_CLIENT_SECRET" ]; then
  echo "warning: Google client ID/secret not found: Drive sign-in needs a custom client in Settings" >&2
else
  echo "Embedding the Google OAuth client from the environment / .env"
fi

echo "Building $BIN_NAME (release)..."
cargo build --release --manifest-path "$DESKTOP_DIR/Cargo.toml" -p paranoid-app --bin "$BIN_NAME"

SRC="$DESKTOP_DIR/target/release/$BIN_NAME"
[ -f "$SRC" ] || { echo "error: build output not found: $SRC" >&2; exit 1; }

mkdir -p "$BIN_DIR"
install -m 755 "$SRC" "$BIN_DIR/$BIN_NAME"
echo "Installed: $BIN_DIR/$BIN_NAME"
