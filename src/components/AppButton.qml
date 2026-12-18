import QtQuick

// Flat, theme-aware button. Variants: primary, secondary, ghost, danger,
// chip (toggle style; set selected), success (subtle green).
Rectangle {
    id: root
    property string text: ""
    property string icon: ""
    property string variant: "secondary"
    property bool compact: false
    property bool selected: false
    property bool busy: false
    signal clicked()

    readonly property bool hovered: mouse.containsMouse && enabled
    readonly property color fgColor: {
        if (variant === "primary")
            return theme.accentForeground
        if (variant === "danger")
            return theme.token("red")
        if (variant === "success")
            return theme.token("green")
        if (variant === "chip" && selected)
            return theme.accentForeground
        return theme.foreground
    }
    readonly property color bgColor: {
        if (variant === "primary")
            return hovered ? theme.mix(theme.accent, theme.foreground, 0.14) : theme.accent
        if (variant === "danger")
            return theme.alpha(theme.token("red"), hovered ? 0.26 : 0.14)
        if (variant === "success")
            return theme.alpha(theme.token("green"), hovered ? 0.26 : 0.14)
        if (variant === "chip")
            return selected ? theme.accent : hovered ? theme.alpha(theme.foreground, 0.11) : theme.alpha(theme.foreground, 0.055)
        if (variant === "ghost")
            return hovered ? theme.alpha(theme.foreground, 0.09) : "transparent"
        return hovered ? theme.alpha(theme.foreground, 0.14) : theme.alpha(theme.foreground, 0.07)
    }
    readonly property color borderCol: {
        if (variant === "primary")
            return "transparent"
        if (variant === "danger")
            return theme.alpha(theme.token("red"), 0.32)
        if (variant === "success")
            return theme.alpha(theme.token("green"), 0.32)
        if (variant === "chip")
            return selected ? theme.accent : theme.alpha(theme.foreground, 0.12)
        if (variant === "ghost")
            return "transparent"
        return theme.alpha(theme.foreground, 0.13)
    }

    implicitHeight: compact ? 30 : 36
    implicitWidth: Math.max(compact ? 30 : 36, row.implicitWidth + (compact ? 20 : 30))
    height: implicitHeight
    width: implicitWidth
    opacity: enabled ? 1 : 0.42
    radius: Math.min(theme.radius, 8)
    color: bgColor
    border.width: variant === "primary" || variant === "ghost" ? 0 : 1
    border.color: borderCol
    Behavior on color { ColorAnimation { duration: 90 } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: root.text !== "" && root.icon !== "" ? 8 : 0
        Icon {
            visible: root.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.busy ? "arrows-rotate" : root.icon
            color: root.fgColor
            font.pixelSize: root.compact ? 11 : 13
        }
        Text {
            visible: root.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.fgColor
            font.pixelSize: root.compact ? 12 : 13
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
