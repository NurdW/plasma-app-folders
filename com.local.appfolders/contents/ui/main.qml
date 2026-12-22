// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 NurdW
//
/* App Folders - Android-style folders of app shortcuts on the Plasma panel,
 * plus a live list of every open window.
 *
 * Why one file holds both halves: a Plasma applet must declare its panel
 * appearance (compactRepresentation) and its popup (fullRepresentation) on the
 * same PlasmoidItem, so the folder tree lives here and both views read it.
 */
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.ki18n
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents3
import org.kde.taskmanager as TaskManager
import org.kde.iconthemes as KIconThemes

PlasmoidItem {
    id: root

    // Pseudo id for the "Open windows" button, which is not a real folder.
    readonly property string windowsId: "__windows__"
    // Mime type used only between rows of this widget, so a stray drag from
    // another app can never be mistaken for one of our own rows.
    readonly property string entryMimeType: "application/x-appfolder-entry"

    // ------------------------------------------------------------------ state
    /** Folder tree: [{id, name, icon, apps:[{url,name,icon}], sub:[folder]}] */
    property var tree: loadTree()
    /** Bumped by every mutation; bindings below read it to know they are stale. */
    property int revision: 0
    /** Which panel button owns the open popup: "", windowsId, or a folder id. */
    property string openId: ""
    /** Ids from the top-level folder down to the folder currently displayed. */
    property var openStack: []
    /** Lowercased app id / desktop basename -> true for each running window. */
    property var running: ({})
    /** Same keys -> the window title KWin reports, which beats guessing a name. */
    property var taskNames: ({})
    /** Same keys -> the icon KWin reports, which the theme is sure to have. */
    property var taskIcons: ({})
    /** Rows shown by the popup, rebuilt whenever revision/running/taskNames move. */
    property var rows: buildRows()
    /** Payload of the row currently being dragged (internal drags only). */
    property var dragPayload: null
    /** Row the right-click menu is acting on. */
    property var context: ({})
    /** Folder id whose icon the icon picker is changing. */
    property string iconTargetId: ""
    /** Launcher entry whose icon the icon picker is changing, "" for folders. */
    property string iconTargetUrl: ""
    /** Top-level folder the panel right-click menu is acting on. */
    property string chipTargetId: ""
    /** Folder id being renamed in the header, "" when not renaming. */
    property string renamingId: ""
    /** Launcher entry url being renamed, "" when not renaming. */
    property string renamingUrl: ""
    /** The inline app picker is showing instead of the folder rows. */
    property bool picking: false
    /** Bumped to (re)focus the picker. The picker lives inside the popup
     *  component, whose ids are not reachable from the widget scope. */
    property int pickerNonce: 0

    /** Rows shown by the "Open windows" list, rebuilt with the running set. */
    property var windowRows: []

    readonly property bool windowsMode: root.openId === root.windowsId

    Plasmoid.title: i18n("App Folders")
    Plasmoid.icon: "folder"

    preferredRepresentation: root.compactRepresentation
    // The popup has to know which folder was clicked, so Plasma must not toggle
    // it on its own when the panel icon is activated.
    activationTogglesExpanded: false
    hideOnWindowDeactivate: true

    // ------------------------------------------------------------- tree utils
    function loadTree() {
        const raw = plasmoid.configuration.folders;
        if (!raw) {
            return [];
        }
        try {
            const parsed = JSON.parse(raw);
            return Array.isArray(parsed) ? parsed : [];
        } catch (error) {
            // A hand-edited config must not take the panel down, but the user
            // needs to know their folders were not loaded.
            console.warn("App Folders: folder config is not readable JSON, starting empty:", error.message);
            return [];
        }
    }

    function save() {
        plasmoid.configuration.folders = JSON.stringify(root.tree);
    }

    function changed() {
        root.revision++;
        // A fresh array identity is what tells the panel strip to rebuild; the
        // tree itself is mutated in place everywhere else.
        root.tree = root.tree.slice();
        save();
    }

    function newId() {
        return "f" + Date.now().toString(36) + Math.floor(Math.random() * 46656).toString(36);
    }

    function newFolder(name) {
        return {id: newId(), name: name, icon: "folder", apps: [], sub: []};
    }

    function findFolder(id, list) {
        const scope = list ?? root.tree;
        for (let i = 0; i < scope.length; ++i) {
            if (scope[i].id === id) {
                return scope[i];
            }
            const nested = findFolder(id, scope[i].sub);
            if (nested) {
                return nested;
            }
        }
        return null;
    }

    /** The array that directly holds the folder with this id (root.tree if top level). */
    function containingList(id, list) {
        const scope = list ?? root.tree;
        for (let i = 0; i < scope.length; ++i) {
            if (scope[i].id === id) {
                return scope;
            }
            const nested = containingList(id, scope[i].sub);
            if (nested) {
                return nested;
            }
        }
        return null;
    }

    function currentFolder() {
        if (root.openStack.length === 0) {
            return null;
        }
        return findFolder(root.openStack[root.openStack.length - 1]);
    }

    // ------------------------------------------------------- desktop plumbing
    function desktopKey(url) {
        if (!url) {
            return "";
        }
        let base = String(url).split("/").pop();
        if (base.endsWith(".desktop")) {
            base = base.slice(0, -".desktop".length);
        }
        return base.toLowerCase();
    }

    function prettyName(url) {
        const key = desktopKey(url);
        if (!key) {
            return i18n("Unknown app");
        }
        // AppImage launchers are named appimagekit_<hash>-<Real Name>_desktop.
        if (key.startsWith("appimagekit_")) {
            const tail = key.slice(key.lastIndexOf("-") + 1);
            return titleCaseWords(tail.replace(/_/g, " "));
        }
        // Reverse-DNS ids carry the vendor in front: org.kde.dolphin -> Dolphin.
        const parts = key.split(".");
        const last = parts[parts.length - 1];
        return last.charAt(0).toUpperCase() + last.slice(1).replace(/_/g, " ");
    }

    function titleCaseWords(text) {
        return text.split(" ").map(word => word.length > 0 ? word.charAt(0).toUpperCase() + word.slice(1) : word)
                   .join(" ");
    }

    function appName(url, stored) {
        if (stored) {
            return stored;
        }
        // A running window tells us the real application name; otherwise guess
        // from the launcher file name.
        const live = root.taskNames[desktopKey(url)];
        if (live) {
            return live;
        }
        return prettyName(url);
    }

    /**
     * Icon for a launcher. A hand-picked icon wins, then the icon KWin reports
     * for a running window, and only then a guess from the launcher file name:
     * icon themes are free not to ship an icon named after the app id.
     */
    function appIcon(url, stored) {
        if (stored) {
            return stored;
        }
        if (!url) {
            return "application-x-executable";
        }
        const live = root.taskIcons[desktopKey(url)];
        if (live) {
            return live;
        }
        let base = String(url).split("/").pop();
        if (base.endsWith(".desktop")) {
            base = base.slice(0, -".desktop".length);
        }
        return base;
    }

    function isRunning(url) {
        return root.running[desktopKey(url)] === true;
    }

    function folderRunning(folder) {
        for (let i = 0; i < folder.apps.length; ++i) {
            if (isRunning(folder.apps[i].url)) {
                return true;
            }
        }
        for (let j = 0; j < folder.sub.length; ++j) {
            if (folderRunning(folder.sub[j])) {
                return true;
            }
        }
        return false;
    }

    function folderRunningCount(folder) {
        let count = 0;
        for (let i = 0; i < folder.apps.length; ++i) {
            if (isRunning(folder.apps[i].url)) {
                count++;
            }
        }
        for (let j = 0; j < folder.sub.length; ++j) {
            count += folderRunningCount(folder.sub[j]);
        }
        return count;
    }

    // ------------------------------------------------------------- popup rows
    function buildRows() {
        // Read for dependency tracking: these drive every rebuild.
        root.revision;
        root.running;
        root.taskNames;
        if (root.windowsMode) {
            return [];
        }
        const folder = currentFolder();
        if (!folder) {
            return [];
        }
        const out = [];
        for (let i = 0; i < folder.sub.length; ++i) {
            const sub = folder.sub[i];
            out.push({kind: "folder", id: sub.id, name: sub.name, icon: sub.icon, running: folderRunning(sub)});
        }
        for (let j = 0; j < folder.apps.length; ++j) {
            const entry = folder.apps[j];
            out.push({kind: "app", url: entry.url, name: appName(entry.url, entry.name), icon: appIcon(entry.url, entry.icon), running: isRunning(entry.url)});
        }
        return out;
    }

    // ------------------------------------------------------------- mutations
    function addUrlsToFolder(folderId, urls) {
        const folder = findFolder(folderId);
        if (!folder) {
            return 0;
        }
        let added = 0;
        for (let i = 0; i < urls.length; ++i) {
            const url = String(urls[i]);
            if (!url.endsWith(".desktop")) {
                continue;
            }
            let known = false;
            for (let j = 0; j < folder.apps.length; ++j) {
                if (folder.apps[j].url === url) {
                    known = true;
                    break;
                }
            }
            if (known) {
                continue;
            }
            folder.apps.push({url: url, name: "", icon: ""});
            added++;
        }
        if (added > 0) {
            changed();
        }
        return added;
    }

    function removeAppFrom(folder, url) {
        for (let i = 0; i < folder.apps.length; ++i) {
            if (folder.apps[i].url === url) {
                folder.apps.splice(i, 1);
                return true;
            }
        }
        return false;
    }

    function detachFolder(id) {
        const list = containingList(id);
        if (!list) {
            return null;
        }
        for (let i = 0; i < list.length; ++i) {
            if (list[i].id === id) {
                return list.splice(i, 1)[0];
            }
        }
        return null;
    }

    /** True when `maybeChildId` lives inside the subtree rooted at `folder`. */
    function containsFolder(folder, maybeChildId) {
        for (let i = 0; i < folder.sub.length; ++i) {
            if (folder.sub[i].id === maybeChildId || containsFolder(folder.sub[i], maybeChildId)) {
                return true;
            }
        }
        return false;
    }

    function addTopLevelFolder() {
        const created = newFolder(i18n("Folder"));
        root.tree.push(created);
        root.changed();
        root.openId = created.id;
        root.openStack = [created.id];
        root.renamingId = created.id;
        root.expanded = true;
    }

    /** Android-style: dropping one app on another makes a folder out of the pair. */
    function combineIntoNewFolder(parentFolder, firstUrl, secondUrl) {
        const created = newFolder(i18n("Folder"));
        removeAppFrom(parentFolder, firstUrl);
        removeAppFrom(parentFolder, secondUrl);
        created.apps.push({url: firstUrl, name: "", icon: ""});
        created.apps.push({url: secondUrl, name: "", icon: ""});
        parentFolder.sub.push(created);
        root.changed();
        // Step into the new folder so the result of the gesture is visible.
        root.openStack = root.openStack.concat([created.id]);
        root.renamingId = created.id;
    }

    function moveAppInto(url, targetFolder) {
        const source = currentFolder();
        if (!source || !targetFolder || source.id === targetFolder.id) {
            return;
        }
        if (!removeAppFrom(source, url)) {
            return;
        }
        targetFolder.apps.push({url: url, name: "", icon: ""});
        root.changed();
    }

    function nestFolder(draggedId, targetFolder) {
        if (draggedId === targetFolder.id) {
            return;
        }
        const dragged = findFolder(draggedId);
        if (!dragged || containsFolder(dragged, targetFolder.id)) {
            // Would create a cycle; refuse instead of corrupting the tree.
            return;
        }
        const detached = detachFolder(draggedId);
        if (!detached) {
            return;
        }
        targetFolder.sub.push(detached);
        root.changed();
    }

    function deleteFolder(id) {
        if (!detachFolder(id)) {
            return;
        }
        root.changed();
        if (!findFolder(id)) {
            root.openStack = [];
            root.openId = "";
            root.expanded = false;
        }
    }

    function renameFolder(id, name) {
        const folder = findFolder(id);
        if (!folder || name.length === 0) {
            return;
        }
        folder.name = name;
        root.renamingId = "";
        root.changed();
    }

    function setFolderIcon(id, icon) {
        const folder = findFolder(id);
        if (!folder || !icon) {
            return;
        }
        folder.icon = icon;
        root.changed();
    }

    /** Reorder within the folder currently open. direction: -1 up, +1 down. */
    /** Remember a hand-picked icon for one launcher entry in the open folder. */
    function setEntryIcon(url, icon) {
        const folder = currentFolder();
        if (!folder || !icon) {
            return;
        }
        for (let i = 0; i < folder.apps.length; ++i) {
            if (folder.apps[i].url === url) {
                folder.apps[i].icon = icon;
                root.changed();
                return;
            }
        }
    }

    function shiftRow(row, direction) {
        const folder = currentFolder();
        if (!folder) {
            return;
        }
        const isFolder = row.kind === "folder";
        const list = isFolder ? folder.sub : folder.apps;
        const wanted = isFolder ? row.id : row.url;
        const index = list.findIndex(entry => (isFolder ? entry.id : entry.url) === wanted);
        const target = index + direction;
        if (index < 0 || target < 0 || target >= list.length) {
            return;
        }
        const moved = list.splice(index, 1)[0];
        list.splice(target, 0, moved);
        root.changed();
    }

    /** Move an app from the open folder into one of the top-level folders. */
    function moveAppToTopLevel(url, folderId) {
        const target = findFolder(folderId);
        const source = currentFolder();
        if (!target || !source || source.id === target.id) {
            return;
        }
        if (!removeAppFrom(source, url)) {
            return;
        }
        target.apps.push({url: url, name: "", icon: ""});
        root.changed();
    }

    // ------------------------------------------------------------- drag & drop
    function handleRowDrop(target, urls) {
        const payload = root.dragPayload;
        if (root.windowsMode) {
            return;
        }
        const folder = currentFolder();
        if (!folder) {
            return;
        }
        // An app dragged in from the launcher or a file manager.
        if (!payload && urls && urls.length > 0) {
            addUrlsToFolder(folder.id, urls);
            return;
        }
        if (!payload) {
            return;
        }
        if (payload.kind === "app" && target.kind === "app") {
            if (payload.url !== target.url) {
                combineIntoNewFolder(folder, payload.url, target.url);
            }
            return;
        }
        if (payload.kind === "app" && target.kind === "folder") {
            const targetFolder = findFolder(target.id);
            if (targetFolder) {
                moveAppInto(payload.url, targetFolder);
            }
            return;
        }
        if (payload.kind === "folder" && target.kind === "folder") {
            nestFolder(payload.id, findFolder(target.id));
            return;
        }
        if (payload.kind === "folder" && target.kind === "app") {
            // Mirror Android: the pair becomes a new folder next to them.
            const dragged = findFolder(payload.id);
            const targetFolder = currentFolder();
            if (!dragged || !targetFolder || containsFolder(dragged, target.id)) {
                return;
            }
            const created = newFolder(i18n("Folder"));
            removeAppFrom(targetFolder, target.url);
            created.apps.push({url: target.url, name: "", icon: ""});
            const detached = detachFolder(payload.id);
            if (detached) {
                created.sub.push(detached);
            }
            targetFolder.sub.push(created);
            root.changed();
        }
    }

    function hasLaunchers(drop) {
        return launcherUrlsFrom(drop).length > 0;
    }

    function handleChipDrop(folderId, urls) {
        addUrlsToFolder(folderId, urls);
    }

    /**
     * Launcher urls carried by a drop.
     *
     * The DropEvent itself carries urls/text; its `mimeData` member is not
     * populated for every drop under Wayland, so the event is read first and
     * mimeData only as a fallback. Passing anything else yields no urls rather
     * than throwing, because a drop must never take the panel down.
     */
    function launcherUrlsFrom(drop) {
        if (!drop) {
            return [];
        }
        const source = drop.mimeData ?? drop;
        const urls = [];
        const seen = {};
        if (source.hasUrls) {
            for (let i = 0; i < source.urls.length; ++i) {
                const url = String(source.urls[i]);
                if (!url.endsWith(".desktop")) {
                    continue;
                }
                // One task dragged out of the taskbar can repeat its launcher
                // under several url forms (file://..., applications:...); the
                // launcher file name is what actually identifies the app.
                const key = url.split(/[/:]/).pop();
                if (seen[key]) {
                    continue;
                }
                seen[key] = true;
                urls.push(url);
            }
        }
        if (urls.length === 0 && source.hasText) {
            const words = String(source.text).split(/\s+/);
            for (let i = 0; i < words.length; ++i) {
                if (words[i].endsWith(".desktop")) {
                    urls.push(words[i]);
                }
            }
        }
        return urls;
    }

    /** Open a folder on the panel and go straight to its app picker. */
    function openFolderWithPicker(id) {
        root.openId = id;
        root.openStack = [id];
        root.renamingId = "";
        root.expanded = true;
        root.picking = true;
        root.pickerNonce++;
    }

    // ------------------------------------------------------------------ launch
    function launch(url) {
        if (!Qt.openUrlExternally(url)) {
            console.warn("App Folders: nothing could open", url);
        }
    }

    // ------------------------------------------------------------- open windows
    /**
     * The task model's request* calls take a model index, not a row number, and
     * QML refuses to convert one to the other, so the row is turned into an
     * index here and every call goes through this one place.
     */
    function taskIndex(row) {
        return tasksModel.index(row, 0);
    }

    function activateWindow(row) {
        tasksModel.requestActivate(taskIndex(row));
        root.expanded = false;
    }

    function rebuildRunning() {
        const runningMap = {};
        const nameMap = {};
        const iconMap = {};
        for (let i = 0; i < taskWatcher.count; ++i) {
            const task = taskWatcher.objectAt(i);
            if (!task) {
                continue;
            }
            const keys = [];
            if (task.appId) {
                const appId = String(task.appId).toLowerCase();
                runningMap[appId] = true;
                keys.push(appId);
            }
            const key = desktopKey(task.launcherUrl);
            if (key) {
                runningMap[key] = true;
                keys.push(key);
            }
            // KWin knows the real application name; reuse it instead of guessing.
            if (task.appName) {
                for (let k = 0; k < keys.length; ++k) {
                    nameMap[keys[k]] = task.appName;
                }
            }
            // Same for the icon: a theme is not obliged to name its icons after
            // the app id, and KWin already knows which icon the window uses.
            if (task.iconName) {
                for (let k = 0; k < keys.length; ++k) {
                    iconMap[keys[k]] = task.iconName;
                }
            }
        }
        root.running = runningMap;
        root.taskNames = nameMap;
        root.taskIcons = iconMap;

        // The window list is rebuilt as plain data rather than bound straight to
        // the task model: the row number is what the model's request* calls need,
        // and reading it back out of a delegate proved unreliable, while a plain
        // array hands it to us directly.
        const rows = [];
        for (let i = 0; i < taskWatcher.count; ++i) {
            const task = taskWatcher.objectAt(i);
            if (!task) {
                continue;
            }
            const launcher = String(task.launcherUrl ?? "");
            rows.push({
                row: i,
                title: task.appName ?? i18n("Window"),
                icon: task.iconName ? task.iconName
                                    : (launcher ? appIcon(launcher) : "application-x-executable"),
                active: task.active
            });
        }
        root.windowRows = rows;
    }

    /** Rename one launcher entry inside a folder (cosmetic override). */
    function renameEntry(url, name) {
        const folder = currentFolder();
        if (!folder) {
            return;
        }
        for (let i = 0; i < folder.apps.length; ++i) {
            if (folder.apps[i].url === url) {
                folder.apps[i].name = name;
                root.renamingUrl = "";
                root.changed();
                return;
            }
        }
    }

    function togglePopup(id) {
        if (root.openId === id && root.expanded) {
            root.expanded = false;
            return;
        }
        root.openId = id;
        root.openStack = id === root.windowsId ? [] : [id];
        root.renamingId = "";
        root.expanded = true;
    }

    function enterFolder(id) {
        root.openStack = root.openStack.concat([id]);
    }

    function leaveFolder() {
        const stack = root.openStack.slice();
        stack.pop();
        root.openStack = stack;
    }

    onExpandedChanged: {
        if (!root.expanded) {
            root.openId = "";
            root.openStack = [];
            root.renamingId = "";
            root.renamingUrl = "";
            root.dragPayload = null;
            root.picking = false;
        }
    }

    // ------------------------------------------------------------- data sources
    /** Plasma's own list of windows: gives us names, icons and activation. */
    TaskManager.TasksModel {
        id: tasksModel
        // Windows on another desktop still count as "running" for highlighting.
        filterByCurrentVirtualDesktop: false
    }

    // One QtObject per window, so the running set can be rebuilt without
    // needing the model's numeric roles.
    Instantiator {
        id: taskWatcher
        model: tasksModel
        delegate: QtObject {
            readonly property string appId: model.AppId ?? ""
            readonly property string appName: model.AppName ?? ""
            readonly property string launcherUrl: model.LauncherUrl ?? ""
            readonly property string iconName: model.IconName ?? ""
            readonly property bool active: model.IsActive ?? false
        }
        onObjectAdded: runningRefresh.restart()
        onObjectRemoved: runningRefresh.restart()
    }

    Timer {
        id: runningRefresh
        interval: 60
        onTriggered: root.rebuildRunning()
    }

    // The launcher list behind the "add an app" panel. Loaded through a Loader
    // so a missing folder never takes the widget down.
    Loader {
        id: appListLoader
        source: "AppList.qml"
        onStatusChanged: {
            if (status === Loader.Error) {
                console.warn("App Folders: could not read the launcher folders; drag apps in instead");
            }
        }
    }

    // ------------------------------------------------------------------ panel
    compactRepresentation: Item {
        id: compactRoot
        implicitWidth: chips.implicitWidth
        implicitHeight: iconSize + 2 * Kirigami.Units.smallSpacing

        // Plasma's Types::Location values for Left and Right; the enum wrapper
        // is not exported to third-party QML, so the two numbers are named here.
        readonly property bool verticalPanel: plasmoid.location === 5 || plasmoid.location === 6

        /**
         * The chips have to read as part of the taskbar, whose icons are about
         * 60% of the panel thickness. Icon themes only ship fixed sizes, so the
         * wanted size snaps to the nearest one. On the desktop (form factor
         * Planet) there is no thickness to match, so nothing depends on height
         * and the implicit size cannot feed back into itself.
         */
        readonly property int iconSize: {
            const thickness = plasmoid.formFactor === 0 ? 0
                              : (compactRoot.verticalPanel ? compactRoot.width : compactRoot.height);
            const wanted = thickness > 0 ? Math.round(thickness * 0.6)
                                         : Kirigami.Units.iconSizes.medium;
            const steps = [Kirigami.Units.iconSizes.small,
                           Kirigami.Units.iconSizes.smallMedium,
                           Kirigami.Units.iconSizes.medium,
                           Kirigami.Units.iconSizes.large];
            let best = steps[0];
            for (let i = 0; i < steps.length; ++i) {
                if (Math.abs(steps[i] - wanted) < Math.abs(best - wanted)) {
                    best = steps[i];
                }
            }
            return best;
        }

        // Declared before the chips so it sits behind them: on top it would
        // swallow the drops aimed at a folder and the chips' own right-click.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: rootMenu.popup()
        }

        Row {
            id: chips
            anchors.centerIn: parent
            spacing: 0

            // First in the strip, so it is the leftmost icon of the widget.
            Chip {
                visible: plasmoid.configuration.showWindowsButton
                iconName: "window"
                iconSize: compactRoot.iconSize
                label: i18n("Open windows")
                active: root.openId === root.windowsId
                runningCount: tasksModel.count
                onClicked: root.togglePopup(root.windowsId)
                // The widget-wide menu, since this chip belongs to no folder.
                onSecondaryClicked: rootMenu.popup()
            }

            Repeater {
                model: root.tree
                delegate: Chip {
                    required property var modelData
                    // revision is read on purpose: folder edits mutate objects in
                    // place, so nothing else would tell these bindings to re-run.
                    iconName: {
                        root.revision;
                        return modelData.icon;
                    }
                    iconSize: compactRoot.iconSize
                    label: {
                        root.revision;
                        return modelData.name;
                    }
                    active: root.openId === modelData.id
                    runningCount: {
                        root.revision;
                        return root.folderRunningCount(modelData);
                    }
                    acceptsApps: true
                    accepts: root.hasLaunchers
                    onClicked: root.togglePopup(modelData.id)
                    onSecondaryClicked: {
                        root.chipTargetId = modelData.id;
                        chipMenu.popup();
                    }
                    onAppsDropped: (drop) => root.handleChipDrop(modelData.id, root.launcherUrlsFrom(drop))
                }
            }
        }
    }

    // ------------------------------------------------------------------- popup
    fullRepresentation: Item {
        id: popupRoot
        implicitWidth: Math.min(380, Math.max(240, Kirigami.Units.gridUnit * 13))
        implicitHeight: Math.min(430, Kirigami.Units.gridUnit * 19)

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.smallSpacing
            anchors.rightMargin: Kirigami.Units.smallSpacing
            anchors.topMargin: Kirigami.Units.smallSpacing
            anchors.bottomMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                Layout.fillWidth: true
                spacing: 0

                PlasmaComponents3.ToolButton {
                    icon.name: "go-previous"
                    visible: root.openStack.length > 1
                    PlasmaComponents3.ToolTip { text: i18n("Back") }
                    onClicked: root.leaveFolder()
                }

                // Inline rename: a Dialog would need its own window management,
                // and renaming is a one-field job.
                PlasmaComponents3.TextField {
                    Layout.fillWidth: true
                    visible: root.renamingId.length > 0
                    text: root.renamingId ? (root.findFolder(root.renamingId)?.name ?? "") : ""
                    placeholderText: i18n("Folder name")
                    onAccepted: root.renameFolder(root.renamingId, text)
                    onEditingFinished: root.renameFolder(root.renamingId, text)
                    onVisibleChanged: if (visible) {
                        forceActiveFocus();
                        selectAll();
                    }
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    visible: root.renamingId.length === 0
                    text: {
                        root.revision;
                        if (root.windowsMode) {
                            return i18n("Open windows");
                        }
                        const folder = root.currentFolder();
                        return folder ? folder.name : "";
                    }
                    font.bold: true
                    elide: Text.ElideRight
                }

                PlasmaComponents3.ToolButton {
                    icon.name: "document-edit"
                    visible: !root.windowsMode && root.openStack.length > 0
                    PlasmaComponents3.ToolTip { text: i18n("Rename folder") }
                    onClicked: {
                        root.renamingId = root.openStack[root.openStack.length - 1];
                    }
                }

                PlasmaComponents3.ToolButton {
                    icon.name: "folder-open"
                    visible: !root.windowsMode && root.openStack.length > 0
                    PlasmaComponents3.ToolTip { text: i18n("Change folder icon") }
                    onClicked: {
                        root.iconTargetId = root.openStack[root.openStack.length - 1];
                        iconDialog.open();
                    }
                }

                PlasmaComponents3.ToolButton {
                    icon.name: "list-add"
                    visible: !root.windowsMode
                    PlasmaComponents3.ToolTip { text: i18n("Add apps") }
                    onClicked: {
                        root.picking = true;
                        appPickerLoader.item?.openPicker();
                    }
                }
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: root.windowsMode ? root.windowRows.length === 0 : root.rows.length === 0
                text: root.windowsMode ? i18n("No windows are open.")
                                       : i18n("Drag apps from the launcher onto this folder, or press + to add them.")
                wrapMode: Text.WordWrap
                opacity: 0.7
            }

            // Open windows: straight from KWin through Plasma's task model.
            ListView {
                id: windowsView
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.windowsMode && root.windowRows.length > 0
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.windowRows

                delegate: RowItem {
                    required property var modelData
                    label: modelData.title
                    iconName: modelData.icon
                    running: true
                    emphasized: modelData.active
                    // These rows are windows, not folder entries: dragging them
                    // would do nothing, so only clicking is offered.
                    dragEnabled: false
                    // Window rows cannot take files; leave such drops to Plasma.
                    accepts: (drop) => false
                    onActivated: {
                        root.activateWindow(modelData.row);
                    }
                    onSecondaryClicked: {
                        root.context = {kind: "window", row: modelData.row, name: modelData.title};
                        windowMenu.popup();
                    }
                }
            }

            // Folder contents.
            ListView {
                id: folderView
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.windowsMode
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.rows

                delegate: RowItem {
                    required property var modelData
                    label: modelData.name
                    iconName: modelData.icon
                    running: modelData.running
                    isFolder: modelData.kind === "folder"
                    payload: modelData
                    onActivated: {
                        if (modelData.kind === "folder") {
                            root.enterFolder(modelData.id);
                        } else {
                            root.launch(modelData.url);
                            root.expanded = false;
                        }
                    }
                    onSecondaryClicked: {
                        root.context = modelData;
                        rowMenu.popup();
                    }
                    editing: modelData.kind === "app" && root.renamingUrl === modelData.url
                    onNameCommitted: (text) => root.renameEntry(modelData.url, text)
                    onDragStarted: root.dragPayload = modelData
                    onDragFinished: root.dragPayload = null
                    accepts: root.hasLaunchers
                    onDroppedOn: (drop) => root.handleRowDrop(modelData, root.launcherUrlsFrom(drop))
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: !root.windowsMode
                spacing: 0

                PlasmaComponents3.ToolButton {
                    icon.name: "folder-new"
                    PlasmaComponents3.ToolTip { text: i18n("New folder inside") }
                    onClicked: {
                        const parent = root.currentFolder();
                        if (!parent) {
                            return;
                        }
                        const created = root.newFolder(i18n("Folder"));
                        parent.sub.push(created);
                        root.changed();
                        root.openStack = root.openStack.concat([created.id]);
                        root.renamingId = created.id;
                    }
                }

                PlasmaComponents3.ToolButton {
                    icon.name: "edit-delete"
                    PlasmaComponents3.ToolTip { text: i18n("Delete this folder") }
                    onClicked: root.deleteFolder(root.openStack[root.openStack.length - 1])
                }

                Item {
                    Layout.fillWidth: true
                }
            }
        }

        // Dropping onto the empty part of an open folder adds the apps to it.
        DropArea {
            anchors.fill: parent
            // See Chip.qml: an unmatched key filter rejects the drag outright.
            keys: []
            onDropped: (drop) => {
                if (root.windowsMode) {
                    return;
                }
                const urls = root.launcherUrlsFrom(drop);
                if (urls.length === 0) {
                    return;
                }
                const folder = root.currentFolder();
                if (folder && root.addUrlsToFolder(folder.id, urls) > 0) {
                    drop.accept();
                }
            }
        }

        // The app picker covers the popup rather than opening a window of its
        // own, because a panel popup has no reliable overlay parent.
        Loader {
            id: appPickerLoader
            anchors.fill: parent
            active: root.picking
            source: "AppPicker.qml"
            onStatusChanged: {
                if (status === Loader.Error) {
                    console.warn("App Folders: app picker unavailable; drag apps onto the panel icon instead");
                    root.picking = false;
                }
            }
            onLoaded: {
                // Row labels come from the widget's own prettifier, so the
                // picker and the folder rows never disagree about a name.
                item.displayName = root.prettyName;
                item.appPicked.connect(url => {
                    const folder = root.currentFolder();
                    if (folder) {
                        root.addUrlsToFolder(folder.id, [url]);
                    }
                });
                item.closed.connect(() => {
                    root.picking = false;
                });
                item.openPicker();
            }

            // The popup component owns this id, so the widget pokes it with a
            // counter instead of reaching into another component's scope.
            Connections {
                target: root
                enabled: root.picking
                function onPickerNonceChanged() {
                    appPickerLoader.item?.openPicker();
                }
            }
        }

        // The launcher list may still be loading when the picker first opens,
        // so its entries stay bound rather than copied once.
        Binding {
            target: appPickerLoader.item
            property: "entries"
            when: appPickerLoader.item !== null
            restoreMode: Binding.RestoreNone
            value: appListLoader.item ? appListLoader.item.entries : []
        }
    }

    // ------------------------------------------------------------------ dialogs
    KIconThemes.IconDialog {
        id: iconDialog
        onAccepted: {
            if (root.iconTargetUrl.length > 0) {
                root.setEntryIcon(root.iconTargetUrl, iconName);
                root.iconTargetUrl = "";
            } else {
                root.setFolderIcon(root.iconTargetId, iconName);
            }
        }
    }

    // -------------------------------------------------------------- context menus
    PlasmaComponents3.Menu {
        id: rootMenu
        PlasmaComponents3.MenuItem {
            text: i18n("New folder")
            onTriggered: root.addTopLevelFolder()
        }
        PlasmaComponents3.MenuItem {
            text: plasmoid.configuration.showWindowsButton ? i18n("Hide Open windows button")
                                                           : i18n("Show Open windows button")
            onTriggered: plasmoid.configuration.showWindowsButton = !plasmoid.configuration.showWindowsButton
        }
        PlasmaComponents3.MenuItem {
            text: plasmoid.configuration.highlightRunning ? i18n("Do not highlight running apps")
                                                          : i18n("Highlight running apps")
            onTriggered: plasmoid.configuration.highlightRunning = !plasmoid.configuration.highlightRunning
        }
    }

    PlasmaComponents3.Menu {
        id: chipMenu
        PlasmaComponents3.MenuItem {
            text: i18n("Open folder")
            onTriggered: root.togglePopup(root.chipTargetId)
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Add apps…")
            onTriggered: root.openFolderWithPicker(root.chipTargetId)
        }
        PlasmaComponents3.MenuItem {
            text: i18n("New folder inside")
            onTriggered: {
                const parent = root.findFolder(root.chipTargetId);
                if (!parent) {
                    return;
                }
                const created = root.newFolder(i18n("Folder"));
                parent.sub.push(created);
                root.changed();
                root.openId = parent.id;
                root.openStack = [parent.id, created.id];
                root.renamingId = created.id;
                root.expanded = true;
            }
        }
        PlasmaComponents3.MenuSeparator {}
        PlasmaComponents3.MenuItem {
            text: i18n("Rename folder")
            onTriggered: {
                root.openId = root.chipTargetId;
                root.openStack = [root.chipTargetId];
                root.renamingId = root.chipTargetId;
                root.expanded = true;
            }
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Change folder icon")
            onTriggered: {
                root.iconTargetId = root.chipTargetId;
                iconDialog.open();
            }
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Delete folder")
            onTriggered: root.deleteFolder(root.chipTargetId)
        }
    }

    PlasmaComponents3.Menu {
        id: rowMenu
        PlasmaComponents3.MenuItem {
            text: root.context.kind === "folder" ? i18n("Open folder") : i18n("Launch")
            onTriggered: {
                if (root.context.kind === "folder") {
                    root.enterFolder(root.context.id);
                } else {
                    root.launch(root.context.url);
                    root.expanded = false;
                }
            }
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Move up")
            visible: root.context.kind === "folder" || root.context.kind === "app"
            onTriggered: root.shiftRow(root.context, -1)
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Move down")
            visible: root.context.kind === "folder" || root.context.kind === "app"
            onTriggered: root.shiftRow(root.context, 1)
        }
        PlasmaComponents3.MenuSeparator {
            visible: root.context.kind === "folder"
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Rename folder")
            visible: root.context.kind === "folder"
            onTriggered: root.renamingId = root.context.id
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Change folder icon")
            visible: root.context.kind === "folder"
            onTriggered: {
                root.iconTargetId = root.context.id;
                iconDialog.open();
            }
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Delete folder")
            visible: root.context.kind === "folder"
            onTriggered: root.deleteFolder(root.context.id)
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Rename entry")
            visible: root.context.kind === "app"
            onTriggered: root.renamingUrl = root.context.url
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Change entry icon")
            visible: root.context.kind === "app"
            onTriggered: {
                // The dialog serves folders and entries; this says which.
                root.iconTargetUrl = root.context.url;
                iconDialog.open();
            }
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Remove from folder")
            visible: root.context.kind === "app"
            onTriggered: {
                const folder = root.currentFolder();
                if (folder && root.removeAppFrom(folder, root.context.url)) {
                    root.changed();
                }
            }
        }
    }

    PlasmaComponents3.Menu {
        id: windowMenu
        PlasmaComponents3.MenuItem {
            text: i18n("Switch to window")
            onTriggered: root.activateWindow(root.context.row)
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Minimize")
            onTriggered: tasksModel.requestToggleMinimized(root.taskIndex(root.context.row))
        }
        PlasmaComponents3.MenuItem {
            text: i18n("Close window")
            onTriggered: tasksModel.requestClose(root.taskIndex(root.context.row))
        }
    }
}
