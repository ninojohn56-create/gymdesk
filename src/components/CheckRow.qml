import QtQuick

// Custom checkbox with a label, matching the rest of the controls.
Item {
    id: root
    property bool checked: true
    property string text: ""
    signal toggled(bool checked)

    implicitHeight: 24
    implicitWidth: row.implicitWidth
    opacity: enabled ? 1 : 0.5

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: 9
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            radius: Math.min(theme.radius, 5)
            color: root.checked ? theme.accent : "transparent"
            border.width: 1
            border.color: root.checked ? theme.accent : theme.alpha(theme.foreground, 0.32)
            Icon {
                anchors.centerIn: parent
                visible: root.checked
                name: "check"
                font.pixelSize: 10
                color: theme.accentForeground
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: theme.foreground
            font.pixelSize: 13
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            root.checked = !root.checked
            root.toggled(root.checked)
        }
    }
}
