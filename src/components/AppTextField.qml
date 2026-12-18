import QtQuick

// A custom drawn text field: Material's floating-label fields don't fit the
// dense admin layouts, so this keeps a placeholder, optional leading icon,
// a focus ring and a mono variant.
Rectangle {
    id: root
    property alias text: input.text
    property string placeholderText: ""
    property string icon: ""
    property bool readOnly: false
    property bool mono: false
    property int fontSize: 13
    property alias echoMode: input.echoMode
    property alias validator: input.validator
    property alias inputMethodHints: input.inputMethodHints
    property alias maximumLength: input.maximumLength
    property alias inputItem: input
    property alias horizontalAlignment: input.horizontalAlignment
    signal accepted()
    signal editingFinished()

    function takeFocus() {
        input.forceActiveFocus()
        input.selectAll()
    }
    function clear() { input.text = "" }

    implicitHeight: 38
    radius: Math.min(theme.radius, 8)
    color: theme.alpha(theme.foreground, readOnly ? 0.022 : 0.045)
    border.width: 1
    border.color: input.activeFocus ? theme.accent : theme.alpha(theme.foreground, 0.14)
    Behavior on border.color { ColorAnimation { duration: 100 } }

    Item {
        anchors.fill: parent
        anchors.leftMargin: 11
        anchors.rightMargin: 11

        Icon {
            id: ic
            visible: root.icon !== ""
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            name: root.icon
            color: input.activeFocus ? theme.accent : theme.alpha(theme.foreground, 0.45)
            font.pixelSize: 13
        }

        Text {
            anchors.left: input.left
            anchors.right: input.right
            anchors.verticalCenter: parent.verticalCenter
            visible: input.text.length === 0 && root.placeholderText !== ""
            text: root.placeholderText
            color: theme.alpha(theme.foreground, 0.36)
            font.family: root.mono ? "JetBrainsMono Nerd Font" : Qt.application.font.family
            font.pixelSize: root.fontSize
            elide: Text.ElideRight
        }

        TextInput {
            id: input
            anchors.left: ic.visible ? ic.right : parent.left
            anchors.leftMargin: ic.visible ? 8 : 0
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: root.height - 2
            verticalAlignment: TextInput.AlignVCenter
            color: root.readOnly ? theme.alpha(theme.foreground, 0.72) : theme.foreground
            selectionColor: theme.alpha(theme.accent, 0.38)
            selectedTextColor: theme.foreground
            font.family: root.mono ? "JetBrainsMono Nerd Font" : Qt.application.font.family
            font.pixelSize: root.fontSize
            readOnly: root.readOnly
            selectByMouse: true
            clip: true
            activeFocusOnPress: true
            onAccepted: root.accepted()
            onEditingFinished: root.editingFinished()
        }
    }
}
