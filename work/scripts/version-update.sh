#!/bin/bash

# version-update.sh
#
# Sets a new application version for Paranoid and propagates it to every
# file that pins the version manually. Flutter-generated files
# (ios/Flutter/Generated.xcconfig, macos/Flutter/ephemeral/*,
# linux/flutter/ephemeral/generated_config.cmake, flutter_export_environment.sh)
# are intentionally NOT touched: they are regenerated on the next build.
#
# Files updated:
#   - pubspec.yaml                       (version: X.Y.Z)
#   - lib/config/version.dart            (APP_VERSION)
#   - android/local.properties           (flutter.versionName)
#   - android/app/build.gradle           (versionCode, when --bump-code or --code N)
#
# Usage:
#   ./work/scripts/version-update.sh                        # interactive prompt
#   ./work/scripts/version-update.sh 1.9.0                  # set explicit version
#   ./work/scripts/version-update.sh 1.9.0 --bump-code      # also +1 to Android versionCode
#   ./work/scripts/version-update.sh 1.9.0 --code 60        # also pin Android versionCode
#   ./work/scripts/version-update.sh --bump-code            # keep version, bump versionCode
#
# The script does not commit. Review with `git diff` and commit yourself.

set -euo pipefail

# Must run from the project root
if [ ! -f "pubspec.yaml" ] || [ ! -d "lib" ]; then
    echo "ERROR: run this script from the project root."
    exit 1
fi

# --- Parse arguments ----------------------------------------------------------
NEW_VERSION=""
BUMP_CODE=0
EXPLICIT_CODE=""

while [ $# -gt 0 ]; do
    case "$1" in
        --bump-code)
            BUMP_CODE=1
            shift
            ;;
        --code)
            if [ -z "${2:-}" ]; then
                echo "ERROR: --code requires a numeric argument."
                exit 1
            fi
            EXPLICIT_CODE="$2"
            shift 2
            ;;
        -h|--help)
            sed -n '3,28p' "$0"
            exit 0
            ;;
        -*)
            echo "ERROR: unknown flag: $1"
            exit 1
            ;;
        *)
            if [ -n "$NEW_VERSION" ]; then
                echo "ERROR: multiple version arguments provided."
                exit 1
            fi
            NEW_VERSION="$1"
            shift
            ;;
    esac
done

if [ "$BUMP_CODE" -eq 1 ] && [ -n "$EXPLICIT_CODE" ]; then
    echo "ERROR: use --bump-code OR --code N, not both."
    exit 1
fi

if [ -n "$EXPLICIT_CODE" ] && ! [[ "$EXPLICIT_CODE" =~ ^[0-9]+$ ]]; then
    echo "ERROR: --code value must be a positive integer (got: $EXPLICIT_CODE)."
    exit 1
fi

# --- Resolve current and new version -----------------------------------------
CURRENT_VERSION=$(grep -E "^version:" pubspec.yaml | sed -E "s/^version:[[:space:]]+([0-9]+\.[0-9]+\.[0-9]+).*/\1/")
if [ -z "$CURRENT_VERSION" ]; then
    echo "ERROR: could not read current version from pubspec.yaml."
    exit 1
fi

if [ -z "$NEW_VERSION" ]; then
    read -p "New version (current: $CURRENT_VERSION): " NEW_VERSION
    NEW_VERSION=${NEW_VERSION:-$CURRENT_VERSION}
fi

# Validate semver X.Y.Z
if ! [[ "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "ERROR: version must be in the form X.Y.Z (got: $NEW_VERSION)."
    exit 1
fi

# --- Resolve Android versionCode ---------------------------------------------
CURRENT_CODE=$(grep -E "^[[:space:]]*versionCode[[:space:]]+[0-9]+" android/app/build.gradle | head -n1 | sed -E "s/.*versionCode[[:space:]]+([0-9]+).*/\1/")
if [ -z "$CURRENT_CODE" ]; then
    echo "ERROR: could not read versionCode from android/app/build.gradle."
    exit 1
fi

if [ -n "$EXPLICIT_CODE" ]; then
    NEW_CODE="$EXPLICIT_CODE"
elif [ "$BUMP_CODE" -eq 1 ]; then
    NEW_CODE=$((CURRENT_CODE + 1))
else
    NEW_CODE="$CURRENT_CODE"
fi

# --- Show plan ---------------------------------------------------------------
echo
echo "Plan:"
echo "  version       : $CURRENT_VERSION  ->  $NEW_VERSION"
if [ "$NEW_CODE" != "$CURRENT_CODE" ]; then
    echo "  versionCode   : $CURRENT_CODE  ->  $NEW_CODE"
else
    echo "  versionCode   : $CURRENT_CODE  (unchanged; use --bump-code or --code N to change)"
fi
echo

# --- Apply changes -----------------------------------------------------------
# pubspec.yaml — match "version: 1.8.0" with optional "+build" suffix
sed -i -E "s/^version:[[:space:]]+[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?[[:space:]]*$/version: $NEW_VERSION/" pubspec.yaml
echo "  updated pubspec.yaml"

# lib/config/version.dart
sed -i -E "s/^const String APP_VERSION = '[^']*';$/const String APP_VERSION = '$NEW_VERSION';/" lib/config/version.dart
echo "  updated lib/config/version.dart"

# android/local.properties
if [ -f "android/local.properties" ]; then
    if grep -qE "^flutter\.versionName=" android/local.properties; then
        sed -i -E "s/^flutter\.versionName=.*/flutter.versionName=$NEW_VERSION/" android/local.properties
    else
        echo "flutter.versionName=$NEW_VERSION" >> android/local.properties
    fi
    echo "  updated android/local.properties"
else
    echo "  skipped android/local.properties (file missing — normal on a fresh checkout)"
fi

# android/app/build.gradle (only when changed)
if [ "$NEW_CODE" != "$CURRENT_CODE" ]; then
    sed -i -E "s/(^[[:space:]]*versionCode[[:space:]]+)[0-9]+/\1$NEW_CODE/" android/app/build.gradle
    echo "  updated android/app/build.gradle"
fi

echo
echo "Done. Review with: git diff"
echo "Note: ios/macos/linux generated files refresh automatically on the next 'flutter build'."
