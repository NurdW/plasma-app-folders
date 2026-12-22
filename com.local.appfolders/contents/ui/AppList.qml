// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 NurdW
//
// The list of installed applications, read from the standard .desktop folders.
// Plasma's own app models (AppsModel, RunnerModel, ProcessRunner) refuse to
// instantiate inside a third-party applet, so the file system is the source
// that actually works here.
import QtQuick
import Qt.labs.folderlistmodel

Item {
    id: appList

    visible: false
    width: 0
    height: 0

    /** [{url, file}] for every launcher found, duplicates dropped. */
    property var entries: []

    // $HOME is not exposed to QML. The applet's own url is under ~/.local when
    // installed per-user; failing that, the first path segment is the home dir.
    readonly property string homeUrl: {
        const here = Qt.resolvedUrl(".").toString();
        const marker = "/.local/";
        const cut = here.indexOf(marker);
        if (cut > 0) {
            return here.substring(0, cut);
        }
        const match = here.match(/^(file:\/\/\/[^/]+\/[^/]+)/);
        return match ? match[1] : "";
    }

    readonly property var searchFolders: {
        const folders = ["file:///usr/share/applications",
                         "file:///usr/local/share/applications",
                         "file:///var/lib/flatpak/exports/share/applications"];
        if (appList.homeUrl.length > 0) {
            folders.push(appList.homeUrl + "/.local/share/applications");
            folders.push(appList.homeUrl + "/.local/share/flatpak/exports/share/applications");
        }
        return folders;
    }

    // Instantiator, not Repeater: FolderListModel is not an Item.
    Instantiator {
        id: folderModels
        model: appList.searchFolders
        delegate: FolderListModel {
            required property var modelData
            folder: modelData
            nameFilters: ["*.desktop"]
            showDirs: false
            onCountChanged: appList.scheduleCollect()
        }
    }

    // Every folder reports separately; collect once after the last one settles.
    Timer {
        id: collectTimer
        interval: 250
        onTriggered: appList.collect()
    }

    function scheduleCollect() {
        collectTimer.restart();
    }

    function collect() {
        const seen = ({});
        const list = [];
        for (let i = 0; i < folderModels.count; ++i) {
            const model = folderModels.objectAt(i);
            if (!model) {
                continue;
            }
            for (let row = 0; row < model.count; ++row) {
                const url = model.get(row, "fileUrl");
                const file = model.get(row, "fileName");
                // KDE writes ".~lock"/".~" scratch files and menu .directory
                // entries next to real launchers; neither is an app.
                if (!url || !file || seen[url] || file.startsWith(".")
                    || file.includes(".~") || file.endsWith(".directory")) {
                    continue;
                }
                seen[url] = true;
                list.push({url: url, file: file});
            }
        }
        list.sort((a, b) => String(a.file).localeCompare(String(b.file)));
        appList.entries = list;
    }
}
