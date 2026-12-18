import QtQuick

// Initials in a softly tinted circle. The color comes from a palette token so
// it follows the Omarchy theme.
Rectangle {
    id: root
    property string initials: ""
    property string token: "accent"
    property int size: 36
    readonly property color tint: Ui.token(token)
    width: size
    height: size
    radius: size / 2
    color: theme.alpha(tint, theme.light ? 0.18 : 0.20)
    border.width: theme.light ? 0 : 1
    border.color: theme.alpha(tint, 0.35)

    Text {
        anchors.centerIn: parent
        text: root.initials
        color: theme.light ? theme.mix(root.tint, theme.foreground, 0.35) : theme.mix(root.tint, theme.foreground, 0.18)
        font.pixelSize: Math.max(10, Math.round(root.size * 0.36))
        font.weight: Font.DemiBold
        font.letterSpacing: 0.4
    }
}
