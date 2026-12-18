import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

Item {
    id: page

    property var result: ({})
    property bool hasResult: false
    property var inGymList: []
    property var ov: ({})
    property var samples: []

    readonly property bool denied: hasResult && result.action === "denied"
    readonly property string action: result.action || ""
    readonly property bool okResult: hasResult && result.ok === true
    readonly property var member: result.member && result.member.id !== undefined ? result.member : null
    readonly property color resultTint: {
        if (!hasResult) return theme.accent
        if (denied) return theme.token("red")
        if (action === "checked_out") return theme.token("blue")
        return theme.token("green")
    }
    readonly property string resultIcon: {
        if (denied) return "circle-xmark"
        if (action === "checked_out") return "arrow-right-from-bracket"
        return "arrow-right-to-bracket"
    }
    readonly property string resultTitle: {
        if (!hasResult) return ""
        if (action === "checked_in") return qsTr("Checked in")
        if (action === "checked_out") return qsTr("Checked out")
        switch (result.reason) {
        case "unknown": return qsTr("Card not recognized")
        case "expired": return qsTr("Membership expired")
        case "frozen": return qsTr("Membership frozen")
        case "cancelled": return qsTr("Membership cancelled")
        case "no_visits": return qsTr("No visits left")
        default: return qsTr("Something went wrong")
        }
    }
    readonly property string resultDetail: {
        if (!hasResult) return ""
        if (action === "checked_in")
            return qsTr("Checked in at %1").arg(result.time_label || "")
        if (action === "checked_out")
            return qsTr("Checked out at %1  ·  stayed %2").arg(result.time_label || "").arg(result.duration_label || "")
        if (!member) {
            if (result.reason === "unknown")
                return result.uid ? qsTr("This card (%1) is not assigned to any member.").arg(result.uid) : qsTr("This card is not assigned to any member.")
            return qsTr("Access could not be granted.")
        }
        switch (result.reason) {
        case "expired": return qsTr("Expired on %1.").arg(member.expires_label || "")
        case "frozen": return qsTr("This membership is paused. Unfreeze it before the next visit.")
        case "cancelled": return qsTr("This membership was cancelled. Renew it to welcome them back.")
        case "no_visits": return qsTr("No visits remain on this plan.")
        default: return qsTr("Access could not be granted.")
        }
    }
    readonly property string memberDetail: {
        if (!member || denied) return ""
        const parts = [member.plan_name || ""]
        if (member.expires_on) parts.push(qsTr("Valid until %1").arg(member.expires_label || member.expires_on))
        if (member.unlimited) parts.push(qsTr("Unlimited visits"))
        else parts.push(qsTr("%1 visits left").arg(member.visits_left))
        return parts.join("  ·  ")
    }

    function reload() {
        inGymList = backend.inGym()
        ov = backend.overview()
    }

    function submitManual() {
        const t = manualField.text.trim()
        if (t.length === 0)
            return
        manualField.clear()
        backend.scanCard(t, "manual")
    }

    function clearResult() {
        hasResult = false
        result = ({})
    }

    Component.onCompleted: { reload(); samples = backend.sampleCards() }
    Connections {
        target: backend
        function onDataChanged() { page.reload() }
        function onScanResult(r) {
            page.result = r
            page.hasResult = true
            resultTimer.restart()
            page.reload()
        }
    }
    Connections {
        target: translator
        function onChanged() { page.reload() }
    }

    Timer {
        id: resultTimer
        interval: 6500
        onTriggered: page.clearResult()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 28
        spacing: 16

        // Header
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            spacing: 14
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: qsTr("Check-in")
                    color: theme.foreground
                    font.pixelSize: 25
                    font.weight: Font.DemiBold
                }
                Text {
                    text: Ui.kiosk ? qsTr("Kiosk mode  ·  Press Esc to exit") : qsTr("Scan a card to check a member in or out.")
                    color: Ui.muted()
                    font.pixelSize: 13
                }
            }
            // Reader status
            Rectangle {
                implicitWidth: readerRow.implicitWidth + 24
                implicitHeight: 32
                radius: 16
                color: theme.alpha(backend.readerConnected ? theme.token("green") : theme.token("red"), 0.13)
                border.width: 1
                border.color: theme.alpha(backend.readerConnected ? theme.token("green") : theme.token("red"), 0.3)
                Row {
                    id: readerRow
                    anchors.centerIn: parent
                    spacing: 8
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7
                        height: 7
                        radius: 4
                        color: backend.readerConnected ? theme.token("green") : theme.token("red")
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: backend.readerStatus
                        color: theme.foreground
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
            }
            AppButton {
                icon: Ui.kiosk ? "compress" : "expand"
                text: Ui.kiosk ? qsTr("Exit kiosk") : qsTr("Kiosk mode")
                variant: Ui.kiosk ? "primary" : "secondary"
                onClicked: Ui.kiosk = !Ui.kiosk
            }
        }

        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.maximumHeight: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 18

            // Scan stage
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Math.min(theme.radius, 12)
                color: Ui.surface()
                border.width: 1
                border.color: page.hasResult ? theme.alpha(page.resultTint, 0.5) : Ui.border()
                Behavior on border.color { ColorAnimation { duration: 140 } }

                // Idle state
                ColumnLayout {
                    visible: !page.hasResult
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 64, 560)
                    spacing: 18

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 112
                        height: 112
                        radius: 56
                        color: theme.alpha(theme.accent, 0.12)
                        border.width: 1
                        border.color: theme.alpha(theme.accent, 0.35)
                        Icon {
                            anchors.centerIn: parent
                            name: "fingerprint"
                            font.pixelSize: 42
                            color: theme.accent
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Scan a membership card")
                        color: theme.foreground
                        font.pixelSize: Ui.kiosk ? 32 : 27
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Hold the card near the reader to check in. Scan again to check out.")
                        color: Ui.muted()
                        font.pixelSize: 14
                        wrapMode: Text.Wrap
                    }
                    Item { Layout.preferredHeight: 4 }
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 10
                        AppTextField {
                            id: manualField
                            Layout.preferredWidth: 320
                            placeholderText: qsTr("Or type a card ID and press Enter")
                            icon: "id-card"
                            mono: true
                            maximumLength: 32
                            onAccepted: page.submitManual()
                        }
                        AppButton {
                            icon: "arrow-right-to-bracket"
                            text: qsTr("Check in")
                            onClicked: page.submitManual()
                        }
                    }
                    AppButton {
                        Layout.alignment: Qt.AlignHCenter
                        icon: "play"
                        text: qsTr("Try a demo scan")
                        variant: "ghost"
                        compact: true
                        onClicked: demoPopup.open()
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Works with USB keyboard-wedge readers and serial readers.")
                        color: Ui.faint()
                        font.pixelSize: 12
                    }
                }

                // Result state
                ColumnLayout {
                    visible: page.hasResult
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 64, 600)
                    spacing: 14

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 104
                        height: 104
                        radius: 52
                        color: theme.alpha(page.resultTint, 0.16)
                        border.width: 2
                        border.color: theme.alpha(page.resultTint, 0.45)
                        Icon {
                            anchors.centerIn: parent
                            name: page.resultIcon
                            font.pixelSize: 40
                            color: page.resultTint
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: page.resultTitle
                        color: page.resultTint
                        font.pixelSize: Ui.kiosk ? 34 : 28
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        visible: page.member !== null
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 12
                        Avatar {
                            initials: page.member ? page.member.initials : ""
                            token: page.member ? page.member.avatar : "accent"
                            size: 46
                        }
                        ColumnLayout {
                            spacing: 1
                            Text {
                                text: page.member ? page.member.name : ""
                                color: theme.foreground
                                font.pixelSize: 20
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: page.member ? page.member.plan_name : ""
                                color: Ui.muted()
                                font.pixelSize: 13
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: page.resultDetail
                        color: page.member && !page.denied ? Ui.muted() : theme.foreground
                        font.pixelSize: 14
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        visible: page.memberDetail !== ""
                        text: page.memberDetail
                        color: Ui.muted()
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 4
                        spacing: 10
                        visible: page.denied && page.member !== null
                        AppButton {
                            icon: "rotate-right"
                            text: qsTr("Renew membership")
                            variant: "primary"
                            onClicked: Ui.requestRenew(page.member.id)
                        }
                        AppButton {
                            icon: "user"
                            text: qsTr("Open profile")
                            onClicked: Ui.requestOpenMember(page.member.id)
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        visible: page.okResult && page.action === "checked_in"
                        text: qsTr("Scan again when leaving to check out.")
                        color: Ui.faint()
                        font.pixelSize: 12
                    }
                    AppButton {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 2
                        icon: "rotate-left"
                        text: qsTr("Next member")
                        variant: "ghost"
                        compact: true
                        onClicked: {
                            resultTimer.stop()
                            page.clearResult()
                        }
                    }
                }
            }

            // In the gym now
            Rectangle {
                visible: !Ui.kiosk
                Layout.preferredWidth: 350
                Layout.fillHeight: true
                color: Ui.surface()
                border.width: 1
                border.color: Ui.border()
                radius: Math.min(theme.radius, 12)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 10

                    RowLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 8
                        Icon { name: "person-running"; font.pixelSize: 14; color: theme.token("green") }
                        Text {
                            text: qsTr("In the gym now")
                            color: theme.foreground
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: Math.max(24, countText.implicitWidth + 14)
                            implicitHeight: 22
                            radius: 11
                            color: theme.alpha(theme.token("green"), 0.16)
                            Text {
                                id: countText
                                anchors.centerIn: parent
                                text: String(page.inGymList.length)
                                color: theme.token("green")
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                    ListView {
                        id: gymList
                        anchors.fill: parent
                        clip: true
                        spacing: 2
                        model: page.inGymList
                        interactive: contentHeight > height
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: AppScrollBar {}
                        delegate: Rectangle {
                            required property var modelData
                            width: gymList.width
                            height: 58
                            radius: Math.min(theme.radius, 8)
                            color: gymHover.hovered ? theme.alpha(theme.foreground, 0.045) : "transparent"
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 10
                                spacing: 10
                                Avatar { initials: modelData.initials; token: modelData.avatar; size: 34 }
                                ColumnLayout {
                                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.name
                                        color: theme.foreground
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.plan_name + "  ·  " + modelData.time_in_label + "  ·  " + modelData.since_label
                                        color: Ui.muted()
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }
                                AppButton {
                                    icon: "arrow-right-from-bracket"
                                    variant: "ghost"
                                    compact: true
                                    onClicked: backend.checkOut(modelData.attendance_id)
                                }
                            }
                            HoverHandler { id: gymHover }
                        }
                    }
                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - 32
                            spacing: 8
                            visible: page.inGymList.length === 0
                            Icon {
                                Layout.alignment: Qt.AlignHCenter
                                name: "dumbbell"
                                font.pixelSize: 26
                                color: Ui.faint()
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: qsTr("The gym is quiet right now.")
                                color: Ui.muted()
                                font.pixelSize: 13
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: qsTr("Members checking in appear here.")
                                color: Ui.faint()
                                font.pixelSize: 12
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }
                    RowLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 0
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 1
                            Text { text: qsTr("Today"); color: Ui.faint(); font.pixelSize: 11 }
                            Text {
                                text: String(page.ov.checkins_today || 0) + qsTr(" check-ins")
                                color: theme.foreground
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }
                        }
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 1
                            Text { text: qsTr("Unique members"); color: Ui.faint(); font.pixelSize: 11 }
                            Text {
                                text: String(page.ov.unique_today || 0)
                                color: theme.foreground
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }
                        }
                    }
                }
            }
        }
    }

    // Demo scan picker
    Popup {
        id: demoPopup
        width: 420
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
        onAboutToShow: {
            Ui.beginModal()
            page.samples = backend.sampleCards()
        }
        onClosed: Ui.endModal()

        contentItem: ColumnLayout {
            spacing: 0
            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                Layout.margins: 20
                Layout.bottomMargin: 12
                spacing: 12
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: qsTr("Try a demo scan")
                        color: theme.foreground
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: qsTr("Simulates holding a card to the reader.")
                        color: Ui.muted()
                        font.pixelSize: 12
                    }
                }
                AppButton { variant: "ghost"; icon: "xmark"; compact: true; onClicked: demoPopup.close() }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                Layout.margins: 14
                Layout.topMargin: 10
                Layout.bottomMargin: 12
                spacing: 4
                Repeater {
                    model: page.samples
                    delegate: Rectangle {
                        id: sampleRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 48
                        radius: Math.min(theme.radius, 8)
                        color: sampleMouse.containsMouse ? theme.alpha(theme.foreground, 0.07) : "transparent"
                        readonly property string kindLabel: {
                            switch (modelData.kind) {
                            case "active": return qsTr("Active member")
                            case "expired": return qsTr("Expired membership")
                            case "frozen": return qsTr("Frozen membership")
                            case "no_visits": return qsTr("No visits left")
                            case "unknown": return qsTr("Unknown card")
                            default: return modelData.kind
                            }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10
                            Rectangle {
                                width: 28
                                height: 28
                                radius: 14
                                color: theme.alpha(modelData.kind === "active" ? theme.token("green") : modelData.kind === "unknown" ? theme.token("red") : theme.token("yellow"), 0.16)
                                Icon {
                                    anchors.centerIn: parent
                                    name: "id-card"
                                    font.pixelSize: 12
                                    color: modelData.kind === "active" ? theme.token("green") : modelData.kind === "unknown" ? theme.token("red") : theme.token("yellow")
                                }
                            }
                            ColumnLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true
                                    text: sampleRow.modelData.name !== "" ? sampleRow.modelData.name : qsTr("Unassigned card")
                                    color: theme.foreground
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: sampleRow.kindLabel + "  ·  " + sampleRow.modelData.uid
                                    color: Ui.muted()
                                    font.pixelSize: 11
                                    font.family: "JetBrainsMono Nerd Font"
                                    elide: Text.ElideRight
                                }
                            }
                            Icon { name: "chevron-right"; font.pixelSize: 10; color: Ui.faint() }
                        }
                        MouseArea {
                            id: sampleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                demoPopup.close()
                                backend.scanCard(sampleRow.modelData.uid, "manual")
                            }
                        }
                    }
                }
            }
        }
    }
}
