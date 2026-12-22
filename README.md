# App Folders — taskbar folders for KDE Plasma 6

A Plasma widget (a "plasmoid": a folder with a `metadata.json` manifest and QML
files, the language Plasma's desktop is written in) that puts Android-style
folders on your panel, plus one button that lists every window you have open.

Nothing here touches your existing panel setup: you add the widget yourself,
and one command takes it away again.

**Requirements:** KDE Plasma 6 (developed and tested on 6.7.5, Fedora 44, Wayland)
and `kpackagetool6`, which ships with Plasma.

## Install / remove

```sh
./install.sh        # first time only: installs as com.local.appfolders
./update.sh         # after changing the QML: copies files in place
./uninstall.sh      # removes it again
```

Use `update.sh`, not `kpackagetool6 --upgrade`, once the widget is on your panel:
re-registering the package makes plasmashell drop the running widget, so it
disappears from the panel (your folders survive, the icon does not). After
`update.sh`, restart the shell to load the new code:
`systemctl --user restart plasmashell`.

Then, in Plasma:

1. **Right-click the panel → Enter Edit Mode** (the panel gets a settings bar).
2. Click **Add Widgets…**, search **App Folders**, and drag the entry — don't
   single-click it, that drops it at the end of the panel.
3. While dragging over the panel, Plasma shows a **thin blue line** where the
   widget will land. Drop it just after your pinned apps (right of the taskbar
   icons) so it reads as part of the taskbar.
4. **Close the edit bar** (or press Enter) to lock the layout again.

To move it later: enter edit mode again and drag the widget itself. To remove
it: edit mode → click the widget → Remove, or drag it off the panel.

Reinstalling the package (`./install.sh` again) can drop the widget from the
panel — the folder contents survive, you just add the widget back.

## How to use it

| You want to | Do this |
|---|---|
| Open a folder | Click its icon on the panel |
| See every open window in one place | Click the **Open windows** icon (the first one), then click a row to jump to that window |
| Put an app in a folder | Drag it from the application launcher and drop it **onto the folder's icon on the panel** (the icon tints while you hover it) |
| Add apps without dragging | **Right-click the folder's icon on the panel → Add apps…**, search, click an app. Or open the folder and press **+** |
| New folder | Right-click the widget on the panel → **New folder** (or, inside a folder, the new-folder button) |
| Rename / re-icon / delete one folder | Right-click that folder's icon on the panel |
| Turn two apps into a folder | Open the folder, drag one app's row onto the other's — a folder appears and you land inside it, ready to name it |
| Put a folder inside a folder | Drag the folder's row onto another folder's row |
| Reorder | Right-click a row → Move up / Move down |
| Rename / re-icon / delete a folder | Pencil and folder buttons in the popup header, or right-click the row |
| Rename how an app is displayed | Right-click the row → Rename entry |
| Give an app the right icon | Right-click the row → **Change entry icon** (some icon themes do not name their icons after the app) |
| Remove an app from a folder | Right-click the row → Remove from folder (the app itself is untouched) |
| Hide the Open windows button | Right-click the widget on the panel |

Running apps get a coloured bar and bold text inside folders, and their folder
icon gets a dot on the panel.

## Names and icons

Plasma's private app models refuse to run inside a third-party widget, so the
widget reads launchers from disk and resolves names and icons itself:

* **Icons** are picked in this order: the icon you chose with **Change entry
  icon**, then the icon KWin reports for the running window, then a guess from
  the launcher file name (`org.kde.dolphin.desktop` → the `org.kde.dolphin`
  icon). The guess is what fails on themes that do not name icons after the app
  id — that is what the manual override is for.
* **Names** are the live window title when the app is running, otherwise a
  cleaned-up launcher name (`org.kde.dolphin` → Dolphin,
  `appimagekit_<hash>-Jellium_Desktop` → Jellium Desktop). Right-click →
  Rename entry overrides it permanently.
* The **+** picker lists every launcher found in
  `/usr/share/applications`, `/usr/local/share/applications`,
  `~/.local/share/applications` and the Flatpak export folders.

## Where your folders are stored

In Plasma's own applet settings, as one JSON value:

```sh
grep -n 'folders=' ~/.config/plasma-org.kde.plasma.desktop-appletsrc
```

## Known limits (deliberate, so you are not surprised)

* Plasma closes a popup as soon as another window takes focus, so dragging an
  app **into an already-open popup** can cancel itself mid-drag. Dropping onto
  the folder's **panel icon** always works, and so does **Add apps…**.
* If a drop onto the panel icon does nothing, the drag was not carrying a
  `.desktop` launcher — the widget ignores anything else on purpose, so Plasma
  can still handle those drops (pinning, folders, file manager moves).
* Moving an app between two *different* panel folders is a right-click job, not
  a drag: the popups are separate windows and Plasma does not let a drag cross
  between them.
* The Open windows list relies on Plasma's task model, which reports nothing
  outside a real panel — so it is verified on the panel, not in the test window.

## Troubleshooting

* **Nothing changed after an update?** Plasma reads a widget's QML once, when the
  widget is created. Restart the shell: `systemctl --user restart plasmashell`.
* **Add the widget once, not twice.** Each copy on the panel keeps its own
  separate set of folders, and identical copies are easy to mix up. Check with:
  `grep -c 'plugin=com.local.appfolders' ~/.config/plasma-org.kde.plasma.desktop-appletsrc`
* **Where did my folders go?** They live in Plasma's own applet settings, one
  JSON value per widget instance:
  `grep -n 'folders=' ~/.config/plasma-org.kde.plasma.desktop-appletsrc`
* **QML errors do not appear in a terminal.** Plasma sends them to the journal:
  `journalctl --user --since '-2 minutes' | grep -i appfolder`

## Files

```
com.local.appfolders/metadata.json      what Plasma calls the widget
com.local.appfolders/contents/config/   where the folder tree is stored
com.local.appfolders/contents/ui/
  main.qml      folder tree, panel strip, popup, menus, open-window list
  Chip.qml      one panel icon (drop target + running dot)
  RowItem.qml   one popup row (drag source + drop target + rename field)
  AppList.qml   every installed launcher, read from disk
  AppPicker.qml the searchable "add an app" panel
```

## Testing

`plasmoidviewer -a com.local.appfolders` (from `plasma-sdk`) runs the widget in
a window. Plasma's QML errors do not appear on the terminal — read them with:

```sh
journalctl --user --since '-1 minute' | grep -i appfolder
```

## License

GPL-3.0-or-later. See [LICENSE](LICENSE) for the full text; every source file
carries an SPDX identifier. You are free to use, study, change and share this
under those terms.
