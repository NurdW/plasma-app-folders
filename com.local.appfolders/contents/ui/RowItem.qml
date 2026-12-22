// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 NurdW
//
// One row in the folder popup: icon + name, a running marker, a drag source and
// a drop target. Dropping one row onto another is what builds folders.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3

Item {
    id: row

    property string label: ""
    property string iconName: "application-x-executable"
    property bool running: false
    property bool emphasized: false
    property bool isFolder: false
    property bool dragEnabled: true
    /** Shows a text field in place of the label so the row can be renamed. */
    property bool editing: false
    signal nameCommitted(var text)
    /** What a drag of this row represents; the widget reads it while dropping. */
    property var payload: null
    signal activated()
    signal secondaryClicked()
    /** Set by the widget: decides whether a file drag is usable here. */
    property var accepts: (drop) => true
    signal droppedOn(var drop)
    signal dragStarted()
    signal dragFinished()

    implicitHeight: Math.max(Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2, content.implicitHeight)
    implicitWidth: ListView.view ? ListView.view.width : 0

    readonly property bool highlightRunning: plasmoid.configuration.highlightRunning

    Rectangle {
        anchors.fill: parent
        radius: Kirigami.Units.smallSpacing
        color: dragMouse.containsMouse ? Kirigami.Theme.hoverColor : "transparent"
    }

    // Left bar: this app has a window open right now.
    Rectangle {
        visible: row.running && row.highlightRunning
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round(Kirigami.Units.smallSpacing * 0.75)
        height: parent.height - Kirigami.Units.smallSpacing
        radius: width / 2
        color: Kirigami.Theme.highlightColor
    }

    RowLayout {
        id: content
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.smallSpacing
        anchors.rightMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            source: row.iconName
            // Icon themes name app icons after the app id; when they do not, a
            // generic launcher icon beats an empty gap.
            fallback: "application-x-executable"
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
        }

        PlasmaComponents3.Label {
            text: row.label
            visible: !row.editing
            Layout.fillWidth: true
            elide: Text.ElideRight
            font.bold: row.running && row.highlightRunning
            opacity: row.emphasized ? 1.0 : 0.9
        }

        PlasmaComponents3.TextField {
            id: nameEditor
            visible: row.editing
            text: row.label
            Layout.fillWidth: true
            onEditingFinished: row.nameCommitted(text)
            Keys.onEscapePressed: row.nameCommitted(row.label)
        }

        Kirigami.Icon {
            source: "arrow-right"
            visible: row.isFolder
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            opacity: 0.6
        }
    }

    // Qt Quick only runs a drag for an item it is allowed to move, so an
    // invisible proxy takes the hit and the visible row stays in place.
    Item {
        id: dragProxy
        width: row.width
        height: row.height
        visible: false
        Drag.active: dragMouse.drag.active
        Drag.keys: ["application/x-appfolder-entry"]
        Drag.dragType: Drag.Internal
        Drag.hotSpot: Qt.point(width / 2, height / 2)
    }

    MouseArea {
        id: dragMouse
        anchors.fill: parent
        // While renaming, the text field needs the mouse.
        enabled: !row.editing
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        drag.target: row.dragEnabled ? dragProxy : null
        drag.axis: Drag.XAndYAxis
        // Below this much movement a press is still meant to be a click.
        drag.threshold: Math.round(Kirigami.Units.smallSpacing * 1.5)
        onPressed: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                row.secondaryClicked();
            }
        }
        onClicked: (mouse) => {
            if (mouse.button === Qt.LeftButton) {
                row.activated();
            }
        }
    }

    onDragEnabledChanged: {
        if (!dragEnabled) {
            dragMouse.drag.target = null;
        }
    }

    onEditingChanged: {
        if (editing) {
            nameEditor.forceActiveFocus();
            nameEditor.selectAll();
        }
    }

    Connections {
        target: dragMouse.drag
        function onActiveChanged() {
            if (dragMouse.drag.active) {
                row.dragStarted();
            } else {
                row.dragFinished();
            }
        }
    }

    DropArea {
        anchors.fill: parent
        // No key filter: see Chip.qml for why an unmatched key is worse than
        // filtering the payload ourselves.
        keys: []
        onEntered: dropHighlight.active = true
        onExited: dropHighlight.active = false
        onPositionChanged: dropHighlight.active = containsDrag
        onDropped: (drop) => {
            dropHighlight.active = false;
            // Decline only a file drag we cannot use, so Plasma can still take
            // it elsewhere on the panel; our own row drags carry no urls.
            if (drop.hasUrls && !row.accepts(drop)) {
                return;
            }
            drop.accept();
            row.droppedOn(drop);
        }

        Rectangle {
            id: dropHighlight
            property bool active: false
            anchors.fill: parent
            visible: active
            radius: Kirigami.Units.smallSpacing
            color: Kirigami.Theme.highlightColor
            opacity: 0.3
        }
    }
}
