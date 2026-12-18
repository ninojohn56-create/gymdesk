import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "components"
import "pages"
import "dialogs"

ApplicationWindow {
    id: win
    width: 1440
    height: 900
    minimumWidth: 1120
    minimumHeight: 720
    visible: true
    title: backend.gymName !== "" ? backend.gymName + " · GymDesk" : "GymDesk"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    property int page: 0
    property string toastText: ""
    property bool toastError: false
    property bool toastShown: false
    property int inGymCount: 0

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    // True while a text field has the focus, so plain-letter shortcuts (K)
    // don't steal keystrokes from typing.
    readonly property bool typing: {
        const f = win.activeFocusItem
        return f !== null && f !== undefined && f.cursorPosition !== undefined
    }

    readonly property var navItems: [
        { icon: "gauge", label: qsTr("Overview") },
        { icon: "bolt", label: qsTr("Check-in") },
        { icon: "users", label: qsTr("Members") },
        { icon: "id-card", label: qsTr("Plans") },
        { icon: "credit-card", label: qsTr("Payments") },
        { icon: "clock-rotate-left", label: qsTr("Attendance") },
        { icon: "gear", label: qsTr("Settings") }
    ]

    function goTo(index) {
        if (index < 0 || index > 6)
            return
        if (index !== 1)
            Ui.kiosk = false
        page = index
    }

    function refreshCounts() {
        inGymCount = backend.inGym().length
    }

    function showToast(text, error) {
        toastText = text
        toastError = error === true
        toastShown = true
        toastTimer.restart()
    }

    Component.onCompleted: {
        if (typeof initialPage !== "undefined" && initialPage >= 0 && initialPage <= 6)
            page = initialPage
        backend.scanEnabled = Qt.binding(function() { return Ui.modalCount === 0 })
        refreshCounts()
    }

    onClosing: function(close) {
        Ui.kiosk = false
    }

    Connections {
        target: Ui
        function onToast(text, error) { win.showToast(text, error) }
        function onRequestPage(index) { win.goTo(index) }
        function onRequestNewMember() {
            win.goTo(2)
            membersPage.openNewMember()
        }
        function onRequestNewPayment() {
            paymentsPage.openNew()
        }
        function onRequestRenew(memberId) {
            paymentsPage.openRenew(memberId)
        }
        function onRequestMemberFilter(key) {
            win.goTo(2)
            membersPage.setFilter(key)
        }
        function onRequestOpenMember(memberId) {
            win.goTo(2)
            membersPage.selectMember(memberId)
            membersPage.reload()
        }
    }

    Connections {
        target: backend
        function onDataChanged() { win.refreshCounts() }
        function onScanResult(result) {
            // Scanning a card always brings up the Check-in result, unless a
            // dialog is open (for example assigning a card to a member).
            if (Ui.modalCount === 0 && win.page !== 1)
                win.goTo(1)
        }
    }

    Timer {
        id: toastTimer
        interval: 3400
        onTriggered: win.toastShown = false
    }

    // Keeps "in the gym now", auto check-out and expiry boundaries fresh
    // without polling the database. Paused while the window is in the background.
    Timer {
        interval: 30000
        repeat: true
        running: win.active
        onTriggered: backend.tick()
    }

    Shortcut { sequence: "F1"; onActivated: helpDialog.opened ? helpDialog.close() : helpDialog.open() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+W"; onActivated: win.close() }
    Shortcut { sequence: "Ctrl+1"; onActivated: win.goTo(0) }
    Shortcut { sequence: "Ctrl+2"; onActivated: win.goTo(1) }
    Shortcut { sequence: "Ctrl+3"; onActivated: win.goTo(2) }
    Shortcut { sequence: "Ctrl+4"; onActivated: win.goTo(3) }
    Shortcut { sequence: "Ctrl+5"; onActivated: win.goTo(4) }
    Shortcut { sequence: "Ctrl+6"; onActivated: win.goTo(5) }
    Shortcut { sequence: "Ctrl+7"; onActivated: win.goTo(6) }
    Shortcut {
        sequence: "Ctrl+N"
        enabled: Ui.modalCount === 0
        onActivated: { win.goTo(2); membersPage.openNewMember() }
    }
    Shortcut {
        sequence: "Ctrl+F"
        enabled: Ui.modalCount === 0
        onActivated: { win.goTo(2); membersPage.focusSearch() }
    }
    Shortcut {
        sequence: "Ctrl+P"
        enabled: Ui.modalCount === 0
        onActivated: paymentsPage.openNew()
    }
    Shortcut {
        sequence: "K"
        enabled: win.page === 1 && !win.typing && Ui.modalCount === 0
        onActivated: Ui.kiosk = !Ui.kiosk
    }
    Shortcut {
        sequence: "Escape"
        enabled: Ui.kiosk && Ui.modalCount === 0
        onActivated: Ui.kiosk = false
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        Rectangle {
            id: sidebar
            visible: !Ui.kiosk
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: visible ? 232 : 0
            color: theme.mix(theme.background, theme.foreground, 0.04)
            border.width: 0

            // Right divider
            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: Ui.border()
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Brand
                RowLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 16
                    Layout.topMargin: 22
                    Layout.bottomMargin: 8
                    spacing: 11
                    Rectangle {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        radius: Math.min(theme.radius, 10) + 2
                        color: theme.accent
                        Icon {
                            anchors.centerIn: parent
                            name: "dumbbell"
                            font.pixelSize: 17
                            color: theme.accentForeground
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: backend.gymName || "GymDesk"
                            color: theme.foreground
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            text: "GymDesk"
                            color: Ui.faint()
                            font.pixelSize: 11
                            font.letterSpacing: 0.3
                        }
                    }
                }

                Text {
                    Layout.leftMargin: 23
                    Layout.topMargin: 20
                    Layout.bottomMargin: 8
                    text: qsTr("Workspace")
                    color: Ui.faint()
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.3
                    font.capitalization: Font.AllUppercase
                }

                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 3

                    Repeater {
                        model: win.navItems
                        delegate: Rectangle {
                            id: navRow
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: Math.min(theme.radius, 8)
                            readonly property bool current: win.page === index
                            color: current ? theme.alpha(theme.accent, 0.15)
                                           : navMouse.containsMouse ? theme.alpha(theme.foreground, 0.065) : "transparent"
                            Behavior on color { ColorAnimation { duration: 90 } }

                            Rectangle {
                                visible: navRow.current
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: 18
                                radius: 2
                                color: theme.accent
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                spacing: 12
                                Icon {
                                    name: navRow.modelData.icon
                                    font.pixelSize: 14
                                    color: navRow.current ? theme.accent : Ui.muted()
                                    Layout.preferredWidth: 18
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: navRow.modelData.label
                                    color: navRow.current ? theme.foreground : Ui.muted()
                                    font.pixelSize: 13
                                    font.weight: navRow.current ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    visible: navRow.index === 1
                                    implicitWidth: Math.max(22, gymBadge.implicitWidth + 12)
                                    implicitHeight: 20
                                    radius: 10
                                    color: navRow.current ? theme.alpha(theme.accent, 0.24) : theme.alpha(theme.foreground, 0.08)
                                    Text {
                                        id: gymBadge
                                        anchors.centerIn: parent
                                        text: String(win.inGymCount)
                                        color: navRow.current ? theme.accent : Ui.muted()
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.goTo(navRow.index)
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // Reader status card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 10
                    implicitHeight: readerCol.implicitHeight + 24
                    radius: Math.min(theme.radius, 9)
                    color: Ui.surface()
                    border.width: 1
                    border.color: Ui.border()

                    ColumnLayout {
                        id: readerCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 6
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                width: 8
                                height: 8
                                radius: 4
                                color: backend.readerConnected ? theme.token("green") : theme.token("red")
                            }
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Card reader")
                                color: theme.foreground
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Text {
                                text: backend.readerConnected ? qsTr("Ready") : qsTr("Off")
                                color: backend.readerConnected ? theme.token("green") : theme.token("red")
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: backend.readerStatus
                            color: Ui.faint()
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                        }
                    }
                }

                // Help
                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 16
                    implicitHeight: 36
                    radius: Math.min(theme.radius, 8)
                    color: helpMouse.containsMouse ? theme.alpha(theme.foreground, 0.07) : "transparent"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10
                        Icon { name: "circle-info"; font.pixelSize: 13; color: Ui.muted() }
                        Text { Layout.fillWidth: true; text: qsTr("Help & shortcuts"); color: Ui.muted(); font.pixelSize: 12 }
                        Text {
                            text: "F1"
                            color: Ui.faint()
                            font.pixelSize: 10
                            font.family: "JetBrainsMono Nerd Font"
                        }
                    }
                    MouseArea {
                        id: helpMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: helpDialog.open()
                    }
                }
            }
        }

        // Pages
        StackLayout {
            anchors.left: sidebar.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            currentIndex: win.page

            OverviewPage { id: overviewPage }
            CheckinPage { id: checkinPage }
            MembersPage { id: membersPage }
            PlansPage { id: plansPage }
            PaymentsPage { id: paymentsPage }
            AttendancePage { id: attendancePage }
            SettingsPage { id: settingsPage }
        }

        // Toast
        Rectangle {
            id: toast
            z: 200
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: win.toastShown ? 26 : 10
            width: Math.min(parent.width - 80, toastRow.implicitWidth + 36)
            height: 44
            radius: Math.min(theme.radius, 10)
            color: theme.mix(theme.background, theme.foreground, 0.14)
            border.width: 1
            border.color: win.toastError ? theme.alpha(theme.token("red"), 0.5) : theme.alpha(theme.foreground, 0.18)
            opacity: win.toastShown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            Behavior on anchors.bottomMargin { NumberAnimation { duration: 160 } }

            RowLayout {
                id: toastRow
                anchors.centerIn: parent
                spacing: 9
                Icon {
                    name: win.toastError ? "circle-xmark" : "circle-check"
                    font.pixelSize: 14
                    color: win.toastError ? theme.token("red") : theme.token("green")
                }
                Text {
                    Layout.maximumWidth: 620
                    text: win.toastText
                    color: theme.foreground
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideMiddle
                }
            }
        }
    }

    HelpDialog { id: helpDialog }
}
