import QtQuick

// Small status badge: a dot and the localized status name.
Rectangle {
    id: root
    property string status: "active"
    property string label: ""
    property int size: 12
    readonly property color tint: Ui.statusColor(status)
    implicitWidth: row.implicitWidth + 18
    implicitHeight: Math.max(22, size + 11)
    radius: height / 2
    color: theme.alpha(tint, theme.light ? 0.13 : 0.16)
    border.width: 1
    border.color: theme.alpha(tint, 0.26)

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 6
            height: 6
            radius: 3
            color: root.tint
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.label !== "" ? root.label : backend.statusLabel(root.status)
            color: theme.light ? theme.mix(root.tint, theme.foreground, 0.3) : root.tint
            font.pixelSize: root.size
            font.weight: Font.Medium
        }
    }
}
