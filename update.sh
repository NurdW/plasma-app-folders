#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 NurdW
# Update the widget's files in place.
#
# Deliberately NOT `kpackagetool6 --upgrade`: re-registering the package makes
# plasmashell drop the running instance, which removes the widget from the panel
# and loses its position. Copying files keeps the panel entry (and the stored
# folders) intact; the new code is picked up when plasmashell restarts.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/com.local.appfolders"
DEST="$HOME/.local/share/plasma/plasmoids/com.local.appfolders"

if [[ ! -d "$DEST" ]]; then
    echo "Not installed yet - run ./install.sh first."
    exit 1
fi

cp -a "$SRC/." "$DEST/"
echo "Files updated in place."
echo "Plasma only reads QML when the widget starts, so restart the shell to see"
echo "the changes (this closes and reopens the desktop, nothing is lost):"
echo
echo "    systemctl --user restart plasmashell"
