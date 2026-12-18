import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A small modal asking before a destructive action. Call openWith(...) and
// listen to confirmed().
Popup {
    id: popup
    property string title: ""
    property string message: ""
    property string confirmLabel: qsTr("Confirm")
    property string cancelLabel: qsTr("Cancel")
    property bool danger: true
    property string icon: danger ? "triangle-exclamation" : "circle-info"
    signal confirmed()

    function openWith(t, m, label, isDanger, iconName) {
        title = t
        message = m
        confirmLabel = label || qsTr("Confirm")
        danger = isDanger === true
        icon = iconName || (danger ? "triangle-exclamation" : "circle-info")
        open()
    }

    width: 440
    modal: true
    focus: true
    padding: 0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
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

    contentItem: ColumnLayout {
        spacing: 0
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 22
            Layout.bottomMargin: 10
            spacing: 14
            Rectangle {
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40
                Layout.alignment: Qt.AlignTop
                radius: 20
                color: theme.alpha(popup.danger ? theme.token("red") : theme.accent, 0.15)
                Icon {
                    anchors.centerIn: parent
                    name: popup.icon
                    font.pixelSize: 17
                    color: popup.danger ? theme.token("red") : theme.accent
                }
            }
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    text: popup.title
                    color: theme.foreground
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    text: popup.message
                    color: Ui.muted()
                    font.pixelSize: 13
                    lineHeight: 1.25
                    wrapMode: Text.Wrap
                }
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 16
            Layout.topMargin: 14
            spacing: 10
            Item { Layout.fillWidth: true }
            AppButton {
                text: popup.cancelLabel
                onClicked: popup.close()
            }
            AppButton {
                text: popup.confirmLabel
                variant: popup.danger ? "danger" : "primary"
                onClicked: {
                    popup.close()
                    popup.confirmed()
                }
            }
        }
    }
}
