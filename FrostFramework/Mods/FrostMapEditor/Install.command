#!/bin/bash
set -eu

here=$(cd "$(dirname "$0")" && pwd)
installer="$here/install.py"
if [ ! -f "$installer" ]; then
    installer="$here/FrostFramework/Mods/FrostMapEditor/install.py"
fi
if command -v python3.12 >/dev/null 2>&1; then
    python=$(command -v python3.12)
elif [ -x /opt/homebrew/bin/python3.12 ]; then
    python=/opt/homebrew/bin/python3.12
elif [ -x /usr/local/bin/python3.12 ]; then
    python=/usr/local/bin/python3.12
else
    python=python3
fi

if [ "$#" -gt 0 ]; then
    exec "$python" -B "$installer" "$@"
fi

printf '%s\n' 'Close Frostpunk and FrostShell first.'
printf '%s' 'Paste the full path to the Steam Frostpunk.app, or press Return for the default Steam library: '
IFS= read -r game
game=${game:-"$HOME/Library/Application Support/Steam/steamapps/common/Frostpunk"}
printf '%s' 'If FrostMapEditor is already installed, back it up and replace it? [y/N] '
IFS= read -r replace
args=(--game "$game")
case "$replace" in
    y|Y|yes|YES) args+=(--replace) ;;
esac
"$python" -B "$installer" "${args[@]}"
