import QtQuick
import QtQuick.Controls

// Dropdown with a themed popup list. Model entries are objects {value,label}.
Rectangle {
    id: root
    property var options: []
    property var value: ""
    property string placeholderText: ""
    property string icon: ""
    signal activated(var selectedValue)

    readonly property var currentOption: {
        for (let i = 0; i < options.length; ++i) {
            if (String(options[i].value) === String(value))
                return options[i]
        }
        return null
    }
    readonly property string currentLabel: currentOption ? String(currentOption.label)
                                                         : (placeholderText !== "" ? placeholderText : "")

    implicitHeight: 38
    implicitWidth: 180
    opacity: enabled ? 1 : 0.55
    radius: Math.min(theme.radius, 8)
    color: theme.alpha(theme.foreground, 0.045)
    border.width: 1
    border.color: popup.opened ? theme.accent : theme.alpha(theme.foreground, 0.14)

    Icon {
        id: leading
        visible: root.icon !== ""
        anchors.left: parent.left
        anchors.leftMargin: 11
        anchors.verticalCenter: parent.verticalCenter
        name: root.icon
        font.pixelSize: 13
        color: theme.alpha(theme.foreground, 0.45)
    }

    Text {
        anchors.left: leading.visible ? leading.right : parent.left
        anchors.leftMargin: leading.visible ? 8 : 12
        anchors.right: arrow.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: root.currentLabel
        color: root.currentOption ? theme.foreground : theme.alpha(theme.foreground, 0.36)
        font.pixelSize: 13
        elide: Text.ElideRight
    }

    Icon {
        id: arrow
        anchors.right: parent.right
        anchors.rightMargin: 11
        anchors.verticalCenter: parent.verticalCenter
        name: popup.opened ? "chevron-down" : "chevron-down"
        rotation: popup.opened ? 180 : 0
        font.pixelSize: 10
        color: theme.alpha(theme.foreground, 0.55)
        Behavior on rotation { NumberAnimation { duration: 120 } }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: popup.opened ? popup.close() : popup.open()
    }

    Popup {
        id: popup
        x: 0
        y: root.height + 4
        width: root.width
        padding: 4
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            color: theme.mix(theme.background, theme.foreground, 0.09)
            border.width: 1
            border.color: theme.alpha(theme.foreground, 0.16)
            radius: Math.min(theme.radius, 8)
        }
        contentItem: ListView {
            id: list
            implicitWidth: root.width - 8
            implicitHeight: Math.min(contentHeight, 260)
            clip: true
            model: root.options
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > 260
            ScrollBar.vertical: AppScrollBar {}
            delegate: Rectangle {
                id: optionRow
                required property var modelData
                required property int index
                width: ListView.view.width
                height: 34
                radius: Math.min(theme.radius, 6)
                readonly property bool isCurrent: String(modelData.value) === String(root.value)
                color: optionMouse.containsMouse || isCurrent ? theme.alpha(theme.foreground, 0.09) : "transparent"
                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: Text.AlignVCenter
                    text: String(optionRow.modelData.label)
                    color: optionRow.isCurrent ? theme.accent : theme.foreground
                    font.pixelSize: 13
                    font.weight: optionRow.isCurrent ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: optionMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.value = optionRow.modelData.value
                        root.activated(optionRow.modelData.value)
                        popup.close()
                    }
                }
            }
        }
    }
}
