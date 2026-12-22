// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 NurdW
//
// Inline "add an app" panel. A Dialog would need a window/overlay parent that a
// panel popup does not reliably have, so the picker covers the popup instead.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.ki18n
import org.kde.plasma.components as PlasmaComponents3

Item {
    id: picker

    /** [{url, file}] from AppList, bound in by the widget; filtered by search. */
    property var entries: []
    /** Same prettifier the widget uses for rows, passed in to keep this dumb. */
    property var displayName: (url) => url
    signal appPicked(var url)
    signal closed()

    property string filter: ""

    readonly property var filtered: {
        const needle = picker.filter.trim().toLowerCase();
        if (!needle) {
            return picker.entries;
        }
        return picker.entries.filter(entry => String(entry.file).toLowerCase().includes(needle));
    }

    function openPicker() {
        picker.filter = "";
        searchField.text = "";
        searchField.forceActiveFocus();
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.smallSpacing
        anchors.rightMargin: Kirigami.Units.smallSpacing
        anchors.topMargin: Kirigami.Units.smallSpacing
        anchors.bottomMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents3.TextField {
                id: searchField
                Layout.fillWidth: true
                placeholderText: i18n("Search apps…")
                onTextChanged: picker.filter = text
                Keys.onEscapePressed: picker.closed()
            }

            PlasmaComponents3.ToolButton {
                icon.name: "dialog-cancel"
                PlasmaComponents3.ToolTip { text: i18n("Close") }
                onClicked: picker.closed()
            }
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            visible: picker.filtered.length === 0
            text: i18n("No launcher matches that search.")
            opacity: 0.7
            wrapMode: Text.WordWrap
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            visible: picker.filtered.length > 0
            model: picker.filtered

            delegate: Item {
                id: appRow
                required property var modelData
                implicitWidth: ListView.view.width
                implicitHeight: rowContent.implicitHeight + Kirigami.Units.smallSpacing

                Rectangle {
                    anchors.fill: parent
                    radius: Kirigami.Units.smallSpacing
                    color: rowMouse.containsMouse ? Kirigami.Theme.hoverColor : "transparent"
                }

                RowLayout {
                    id: rowContent
                    anchors.fill: parent
                    anchors.leftMargin: Kirigami.Units.smallSpacing
                    anchors.rightMargin: Kirigami.Units.smallSpacing
                    spacing: Kirigami.Units.smallSpacing

                    Kirigami.Icon {
                        source: appRow.modelData.file.replace(/\.desktop$/, "")
                        fallback: "application-x-executable"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    }

                    PlasmaComponents3.Label {
                        text: picker.displayName(appRow.modelData.url)
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        picker.appPicked(appRow.modelData.url);
                        picker.closed();
                    }
                }
            }
        }
    }
}
