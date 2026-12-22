#!/bin/bash
set -eu
cd -- "$(dirname -- "$0")"
if ! /usr/bin/xcode-select -p >/dev/null 2>&1 || ! /usr/bin/xcrun --find clang >/dev/null 2>&1; then
    echo "FrostFramework requires Apple Command Line Tools."
    read -r -p "Open the Apple installer? [y/N] " choice
    case "$choice" in y|Y|yes|YES) /usr/bin/xcode-select --install ;; esac
    echo "After installation, run this command again."
    exit 1
fi
exec /usr/bin/python3 -I -B Tools/setup.py install
