#!/bin/bash

# This script is called to create a new release of the macOS project.
#
# It changes versions in the project files, creates a new commit
# and then switches to the 'publish' branch and merges the new

# if the flag '--new' is provided, it will create a new release
# otherwise, it will just compile the macOS app

# Usage:
# ./do_macos.sh --new

if [ ! -e "lib" ]
then
    echo "You must run this script from the root of the project."
    exit 1
fi

# Check that the flag '--new' is provided
newFlag=$1
if [ "$newFlag" != "" ]; then
    if [ "$newFlag" != "--new" ]; then
        echo "Usage: ./do_macos.sh --new"
        exit 1
    fi
fi

# This script only works if we are on the 'master' branch
branch=$(git rev-parse --abbrev-ref HEAD)
if [ "$branch" != "master" ]; then
    echo "You must be on the 'master' branch to publish a new release."
    exit 1
fi

# Running the check script from the root of the project (skipping Android and iOS)
python3 ./work/scripts/flutter_check.py ./work/data/project.json --skip-android --skip-ios

if [ $? -ne 0 ]
then
    echo "Flutter check failed"
    exit 1
fi

# read the "package" value from work/data/project.json
PACKAGE=$(grep '"package"' work/data/project.json | sed -E "s/.*\"package\": \"([^\"]+)\".*/\1/")

# the last part of the package is the app name
APP_NAME=$(echo $PACKAGE | sed -E "s/.*\.([a-z0-9_]+)$/\1/")

echo "Package: $PACKAGE - $APP_NAME"

echo "Switching to prod environment"
cd lib/config
rm env.dart
ln -s env.dart.prod env.dart
cd -

# Clean build directory with proper permissions
if [ -d "build" ]; then
    echo "Cleaning build directory..."
    rm -Rf build 2>/dev/null || sudo rm -Rf build
fi

# Disable macOS sandbox for the build (workaround)
export DISABLE_FLUTTER_BUILD_CACHE=1

# We create a new VERSION only if the flag '--new' is provided
if [ "x$newFlag" == "x--new" ]; then
    # Get the current version from pubspec.yaml
    VERSION=$(grep "version:" pubspec.yaml | sed -E "s/.*version: ([0-9.]+).*/\1/")

    # Ask for the app version (default to the current version)
    read -p "App version ($VERSION): " NEW_VERSION
    NEW_VERSION=${NEW_VERSION:-$VERSION}

    # if NEW_VERSION == VERSION, we increment the latest number
    # so 1.0.0 becomes 1.0.1
    if [ "$NEW_VERSION" == "$VERSION" ]; then
        # Get the last number
        LAST_NUMBER=$(echo $VERSION | sed -E "s/.*\.([0-9]+)$/\1/")
        # Increment the last number
        NEW_LAST_NUMBER=$(($LAST_NUMBER + 1))
        # Replace the last number with the new one
        NEW_VERSION=$(echo $VERSION | sed -E "s/(.*\.[0-9]+)\.[0-9]+$/\1.$NEW_LAST_NUMBER/")
    fi

    echo "Creating new macOS release $NEW_VERSION..."

    # Update the version in pubspec.yaml
    sed -i -E "s/^version: [0-9.]+/version: $NEW_VERSION/" pubspec.yaml
else
    VERSION=$(grep "version:" pubspec.yaml | sed -E "s/.*version: ([0-9.]+).*/\1/")
    NEW_VERSION=$VERSION
fi

# Update the version in lib/config/version.dart
sed -i -E "s/const String APP_VERSION =.*/const String APP_VERSION = '$NEW_VERSION';/" lib/config/version.dart

# Run flutter clean to avoid cached issues
echo "Running flutter clean..."
flutter clean

# Compile the macOS app
echo "Starting macOS build..."
flutter build macos --release --verbose

# Check if build was successful
if [ $? -ne 0 ]; then
    echo "Build failed! Trying alternative approach..."
    
    # Try building without cache and with different flags
    echo "Retrying with clean build..."
    flutter clean
    flutter pub get
    flutter build macos --release
    
    if [ $? -ne 0 ]; then
        echo "Build failed again. Please check the error messages above."
        
        # Clean up and switch back to dev environment
        echo "Switching to dev environment"
        cd lib/config
        rm -f env.dart
        ln -s env.dart.dev env.dart
        cd -
        
        exit 1
    fi
fi

# Get date in this format 20230323-1200
DATE=$(date +%Y%m%d-%H%M)

echo "macOS build completed for version $NEW_VERSION"
echo "Build date: $DATE"

# Optional: Create a DMG or copy the app bundle
# The built app will be in build/macos/Build/Products/Release/

# Clean build directory with proper permissions
if [ -d "build" ]; then
    echo "Cleaning build directory..."
    rm -Rf build 2>/dev/null || sudo rm -Rf build
fi

echo "Switching to dev environment"
cd lib/config
rm -f env.dart
ln -s env.dart.dev env.dart
cd -