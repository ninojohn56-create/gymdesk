import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

Popup {
    id: popup
    width: 520
    modal: true
    focus: true
    padding: 0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    anchors.centerIn: Overlay.overlay
    Overlay.modal: Rectangle { color: theme.alpha("#000000", theme.light ? 0.35 : 0.62) }
    background: Rectangle {
        color: theme.mix(theme.background, theme.foreground, 0.07)
        border.width: 1
        border.color: theme.alpha(theme.foreground, 0.16)
        radius: theme.radius
    }
    onAboutToShow: Ui.beginModal()
    onClosed: Ui.endModal()

    readonly property var shortcuts: [
        { keys: "Ctrl+1 … Ctrl+7", action: qsTr("Go to Overview, Check-in, Members, Plans, Payments, Attendance or Settings") },
        { keys: "Ctrl+N", action: qsTr("Add a new member") },
        { keys: "Ctrl+F", action: qsTr("Search members") },
        { keys: "Ctrl+P", action: qsTr("Record a payment") },
        { keys: "K", action: qsTr("Toggle kiosk mode on Check-in") },
        { keys: "F1", action: qsTr("Show or hide this shortcut list") },
        { keys: "Esc", action: qsTr("Close a dialog, menu or kiosk mode") },
        { keys: "Ctrl+Q", action: qsTr("Quit GymDesk") }
    ]

    contentItem: ColumnLayout {
        spacing: 0
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 22
            Layout.bottomMargin: 12
            spacing: 12
            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 18
                color: theme.alpha(theme.accent, 0.16)
                Icon {
                    anchors.centerIn: parent
                    name: "bolt"
                    font.pixelSize: 15
                    color: theme.accent
                }
            }
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: qsTr("Keyboard shortcuts")
                    color: theme.foreground
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                }
                Text {
                    text: qsTr("Everything is a keystroke away.")
                    color: Ui.muted()
                    font.pixelSize: 12
                }
            }
            AppButton {
                variant: "ghost"
                icon: "xmark"
                compact: true
                onClicked: popup.close()
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }
        ColumnLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 22
            Layout.topMargin: 16
            Layout.bottomMargin: 20
            spacing: 10
            Repeater {
                model: popup.shortcuts
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 16
                    Rectangle {
                        Layout.preferredWidth: 156
                        Layout.preferredHeight: 28
                        color: Ui.surfaceStrong()
                        border.width: 1
                        border.color: Ui.border()
                        radius: Math.min(theme.radius, 6)
                        Text {
                            anchors.centerIn: parent
                            text: modelData.keys
                            color: theme.accent
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            font.family: "JetBrainsMono Nerd Font"
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: modelData.action
                        color: theme.foreground
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
