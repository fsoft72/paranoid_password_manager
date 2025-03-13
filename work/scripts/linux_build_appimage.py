#!/usr/bin/env python3

# This script is used to build the Paranoid Password Manager Flutter project for Linux.
# It is a simple script that runs the necessary commands to build the
# project for the Linux platform and creates an AppImage file.

import os
import subprocess
import shutil

APP_IMAGE_TOOL_PATH = os.path.expanduser("~/data/opt/appimagetool-x86_64.AppImage")
DEST_DIR = os.path.expanduser("~/Desktop")

APP_VERSION = 0  # Updated by read_config_file()

# The script must be run from the root of the project
if not os.path.exists("work/scripts"):
    print("Please run the script from the root of the project.")
    exit(1)

# Build is done in build/linux directory
if not os.path.exists("build/linux"):
    os.makedirs("build/linux")


def read_config_file():
    global APP_VERSION

    # Read the config file lib/config/version.dart
    # And get the version number from APP_VERSION = 1.2.3;

    with open("lib/config/version.dart") as f:
        lines = f.readlines()

    for line in lines:
        if "APP_VERSION" in line:
            APP_VERSION = line.split("=")[1].strip().replace(";", "").replace("'", "")
            print(f"Building version {APP_VERSION}")
            break


def build_flutter():
    # Clean flutter env
    subprocess.run(["flutter", "clean"], check=True)

    # Run the build command
    subprocess.run(["flutter", "build", "linux", "--release"], check=True)


def move_files():
    # Delete work/linux/AppImage directory if it exists
    if os.path.exists("work/linux/AppImage"):
        shutil.rmtree("work/linux/AppImage")

    # Copy the Flutter build directory to work/linux/AppImage/
    shutil.copytree("build/linux/x64/release/bundle", "work/linux/AppImage/")

    # If the final executable is called 'test', rename it to 'paranoid'
    if os.path.exists("work/linux/AppImage/test"):
        os.rename("work/linux/AppImage/test", "work/linux/AppImage/paranoid")


def create_desktop_file():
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


def _final_appname():
    return f"Paranoid-Password-Manager-{APP_VERSION}-x86_64"


def create_tar_gz():
    fname = "work/linux/" + _final_appname() + ".tar.gz"

    # Create a tar.gz file
    subprocess.run(
        [
            "tar",
            "-czf",
            fname,
            "-C",
            "work/linux/AppImage/",
            ".",
        ],
        check=True,
    )


def move_tar_gz():
    fname = _final_appname() + ".tar.gz"
    if os.path.exists(DEST_DIR + "/" + fname):
        os.remove(fname)

    # Move the tar.gz to the desktop
    shutil.move("work/linux/" + fname, DEST_DIR)
    print("Tar.gz created successfully.")


def create_appimage():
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

    fname = _final_appname() + ".AppImage"

    # Call the appimage tool
    subprocess.run(
        [
            APP_IMAGE_TOOL_PATH,
            "work/linux/AppImage/",
            "work/linux/" + fname,
        ],
        check=True,
    )


def move_appimage():
    fname = _final_appname() + ".AppImage"
    if os.path.exists(DEST_DIR + fname):
        os.remove(DEST_DIR + fname)

    # Move the AppImage to the desktop
    shutil.move("work/linux/" + fname, DEST_DIR)
    print("AppImage created successfully.")


if __name__ == "__main__":
    read_config_file()

    build_flutter()
    move_files()
    create_desktop_file()
    create_tar_gz()
    move_tar_gz()
    create_appimage()
    move_appimage()

    exit(0)
