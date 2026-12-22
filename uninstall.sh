#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 NurdW
# Remove the App Folders widget. Your folder layout stays in Plasma's panel
# config file; it is harmless, and removing the widget also removes the icon.
set -euo pipefail

if command -v kpackagetool6 >/dev/null 2>&1; then
    kpackagetool6 --type Plasma/Applet --remove com.local.appfolders \
        && echo "Removed via kpackagetool6" \
        || echo "kpackagetool6 had nothing to remove, trying the files..."
fi

dest="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/com.local.appfolders"
if [ -d "$dest" ]; then
    rm -rf "$dest"
    echo "Deleted $dest"
else
    echo "Nothing left at $dest"
fi

echo "Done. If the widget is still on your panel, right-click it -> Remove."
