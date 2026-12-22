#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 NurdW
# Install the App Folders widget for the current user only (no root needed).
# Undo with ./uninstall.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
package="$here/com.local.appfolders"
dest_root="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids"
dest="$dest_root/com.local.appfolders"

if [ ! -f "$package/metadata.json" ]; then
    echo "Could not find $package/metadata.json - run this script from the project folder." >&2
    exit 1
fi

if command -v kpackagetool6 >/dev/null 2>&1; then
    # kpackagetool6 copies the widget into place and registers it with KDE's
    # service list, which is what makes it show up in "Add Widgets".
    if kpackagetool6 --type Plasma/Applet --upgrade "$package" 2>/dev/null \
       || kpackagetool6 --type Plasma/Applet --install "$package" 2>/dev/null; then
        echo "Installed as com.local.appfolders"
        echo "Add it: right-click the panel -> Add Widgets... -> search 'App Folders'."
        exit 0
    fi
fi

# Fallback: place the files where Plasma looks for widgets. It may need a
# plasmashell restart (or a logout/login) before the widget appears in the list.
mkdir -p "$dest_root"
rm -rf "$dest"
cp -r "$package" "$dest"
echo "Copied to $dest"
echo "If 'App Folders' is not in Add Widgets yet, log out and back in."
