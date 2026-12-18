import QtQuick
import QtQuick.Controls

// A quiet overlay scrollbar: 6px, transparent track, and hidden when the
// content fits. The stock Material/Basic scroll bars stay visible with their
// content item's opacity driven by a fade transition, which does not work
// when the item is replaced with an opaque handle.
ScrollBar {
    id: control
    policy: ScrollBar.AsNeeded
    padding: 0
    implicitWidth: 6
    implicitHeight: 6
    minimumSize: 0.08
    visible: policy === ScrollBar.AlwaysOn
             || (policy !== ScrollBar.AlwaysOff && (active || size < 1.0))
    background: null
    contentItem: Rectangle {
        implicitWidth: 6
        implicitHeight: 6
        radius: 3
        color: theme.alpha(theme.foreground, control.pressed ? 0.44 : control.hovered ? 0.32 : 0.22)
    }
}
