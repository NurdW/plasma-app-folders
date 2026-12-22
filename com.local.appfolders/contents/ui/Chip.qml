// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 NurdW
//
// One panel button: a folder icon, a badge for running apps inside it, and a
// drop target so apps can be dragged in from the launcher or a file manager.
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.ki18n
import org.kde.plasma.components as PlasmaComponents3

Item {
    id: chip

    property string iconName: "folder"
    property string label: ""
    property bool active: false
    property int runningCount: 0
    property bool acceptsApps: false
    /** Set by the widget: decides whether a drag carries launchers. */
    property var accepts: (drop) => false
    /** Set by the widget so the chips match the neighbouring taskbar icons. */
    property int iconSize: Kirigami.Units.iconSizes.medium
    signal clicked()
    signal secondaryClicked()
    /** The drop event, unfiltered: the widget decides what counts. */
    signal appsDropped(var drop)

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    PlasmaComponents3.ToolButton {
        id: button
        anchors.centerIn: parent
        flat: true
        checkable: true
        checked: chip.active
        icon.name: chip.iconName
        icon.width: chip.iconSize
        icon.height: chip.iconSize
        onClicked: chip.clicked()
        onPressAndHold: chip.secondaryClicked()

        PlasmaComponents3.ToolTip {
            text: chip.runningCount > 0
                  //%1 is the folder name, %2 how many apps in it are running
                  ? i18nc("%1: folder name, %2: running app count", "%1 - %2 running").arg(chip.label).arg(chip.runningCount)
                  : chip.label
        }
    }

    // Running marker: a dot rather than a number, because the panel is tiny.
    Rectangle {
        visible: chip.runningCount > 0
        anchors.right: button.right
        anchors.bottom: button.bottom
        anchors.rightMargin: Kirigami.Units.smallSpacing
        anchors.bottomMargin: Kirigami.Units.smallSpacing
        width: Math.round(Kirigami.Units.smallSpacing * 1.5)
        height: width
        radius: width / 2
        color: Kirigami.Theme.highlightColor
        border.width: 1
        border.color: Kirigami.Theme.backgroundColor
    }

    // The button does not expose the right button, so the menu needs a target
    // of its own; declared after it so it is the one that sees the click, and
    // left clicks still fall through to the button underneath.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: chip.secondaryClicked()
    }

    DropArea {
        // No key filter: Plasma's launcher, Dolphin and the app grid do not all
        // advertise the same mime types, and an unmatched key silently refuses
        // the whole drag. Filtering happens on the payload instead.
        anchors.fill: parent
        enabled: chip.acceptsApps
        keys: []

        onDropped: (drop) => {
            // Declining keeps the drop alive for Plasma itself, which pins
            // launchers to the taskbar.
            if (!chip.accepts(drop)) {
                return;
            }
            drop.accept();
            chip.appsDropped(drop);
        }

        // Feedback while a drag hovers, since the button itself cannot show it.
        Rectangle {
            anchors.fill: parent
            visible: parent.containsDrag
            radius: Kirigami.Units.smallSpacing
            color: Kirigami.Theme.highlightColor
            opacity: 0.35
        }
    }
}
