import QtQuick
import QtQuick.Controls

// Multi-line field matching AppTextField.
Rectangle {
    id: root
    property alias text: area.text
    property string placeholderText: ""
    property int minHeight: 80
    property alias areaItem: area

    implicitHeight: minHeight
    radius: Math.min(theme.radius, 8)
    color: theme.alpha(theme.foreground, 0.045)
    border.width: 1
    border.color: area.activeFocus ? theme.accent : theme.alpha(theme.foreground, 0.14)

    Text {
        anchors.fill: area
        anchors.topMargin: 4
        visible: area.text.length === 0 && root.placeholderText !== ""
        text: root.placeholderText
        color: theme.alpha(theme.foreground, 0.36)
        font.pixelSize: 13
        wrapMode: Text.Wrap
    }

    TextArea {
        id: area
        anchors.fill: parent
        anchors.leftMargin: 7
        anchors.rightMargin: 7
        anchors.topMargin: 5
        anchors.bottomMargin: 5
        padding: 0
        wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
        color: theme.foreground
        selectionColor: theme.alpha(theme.accent, 0.38)
        selectedTextColor: theme.foreground
        font.family: Qt.application.font.family
        font.pixelSize: 13
        background: null
        selectByMouse: true
    }

    function takeFocus() { area.forceActiveFocus() }
}
