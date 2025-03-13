#!/usr/bin/env python3

# This script is used to build the Paranoid Password Manager Flutter project for Linux.
# It is a simple script that runs the necessary commands to build the
# project for the Linux platform and creates an AppImage file.

import os
import subprocess
import shutil

APP_IMAGE_TOOL_PATH = "/home/fabio/data/opt/appimagetool-x86_64.AppImage"

# The script must be run from the root of the project
if not os.path.exists("work/scripts/linux_build.py"):
    print("Please run the script from the root of the project.")
    exit(1)

# Build is done in build/linux directory
if not os.path.exists("build/linux"):
    os.makedirs("build/linux")

# Clean flutter env
# subprocess.run(["flutter", "clean"], check=True)

# Run the build command
# subprocess.run(["flutter", "build", "linux", "--release"], check=True)

# Delete work/linux/AppImage directory if it exists
if os.path.exists("work/linux/AppImage"):
    shutil.rmtree("work/linux/AppImage")

# Copy the Flutter build directory to work/linux/AppImage/
shutil.copytree("build/linux/x64/release/bundle", "work/linux/AppImage/")

# If the final executable is called 'test', rename it to 'paranoid'
if os.path.exists("work/linux/AppImage/test"):
    os.rename("work/linux/AppImage/test", "work/linux/AppImage/paranoid")

# Create the AppRun in work/linux/AppImage/
open("work/linux/AppImage/AppRun", "w").write(
    """#!/bin/sh
HERE=$(dirname $(readlink -f "$0"))
export LD_LIBRARY_PATH=$HERE
exec "$HERE/paranoid" "$@"
"""
)

# Make the script executable
os.chmod("work/linux/AppImage/AppRun", 0o755)

# Create the paranod.desktop file in work/linux/AppImage/
open("work/linux/AppImage/paranoid.desktop", "w").write(
    """[Desktop Entry]
Name=Paranoid Password Manager
Exec=AppRun
Icon=icon
Type=Application
Categories=Utility;
"""
)

# Copy the icon to work/linux/AppImage/
shutil.copy("work/gfx/app-icon.png", "work/linux/AppImage/icon.png")

# Call the appimage tool
subprocess.run(
    [
        APP_IMAGE_TOOL_PATH,
        "work/linux/AppImage/",
        "work/linux/Paranoid-Password-Manager-x86_64.AppImage",
    ],
    check=True,
)
