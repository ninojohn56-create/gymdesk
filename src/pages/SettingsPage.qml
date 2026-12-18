import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"
import "../dialogs"

Item {
    id: page

    property string readerMode: "keyboard"
    property int serialBaud: 9600
    property string errorText: ""
    property int pendingResetMode: 0   // 1 = demo, 2 = fresh
    property int exportedCount: 0
    property var detectedPorts: []

    readonly property var bauds: [
        { value: 1200, label: "1200" },
        { value: 2400, label: "2400" },
        { value: 4800, label: "4800" },
        { value: 9600, label: "9600" },
        { value: 19200, label: "19200" },
        { value: 38400, label: "38400" },
        { value: 57600, label: "57600" },
        { value: 115200, label: "115200" }
    ]

    function loadValues() {
        const s = backend.settings()
        gymField.text = s.gym_name || ""
        currencyField.text = s.currency || "$"
        expiringField.text = String(s.expiring_days || 7)
        autoField.text = String(s.auto_checkout_hours || 4)
        readerMode = s.reader_mode || "keyboard"
        portField.text = s.serial_port || backend.defaultSerialPort
        serialBaud = s.serial_baud || 9600
        errorText = ""
        detectedPorts = backend.serialPorts()
    }

    function save() {
        errorText = ""
        const r = backend.saveSettings({
            gym_name: gymField.text,
            currency: currencyField.text,
            expiring_days: parseInt(expiringField.text, 10) || 0,
            auto_checkout_hours: parseInt(autoField.text, 10) || 0,
            reader_mode: readerMode,
            serial_port: portField.text,
            serial_baud: serialBaud
        })
        if (!r.ok) {
            errorText = r.error || qsTr("Could not save the settings.")
            return
        }
        Ui.notify(qsTr("Settings saved."), false)
        loadValues()
    }

    function exportKind(kind, label) {
        const path = backend.exportCsv(kind)
        if (path.startsWith("/"))
            Ui.notify(qsTr("%1 exported to %2").arg(label).arg(path), false)
        else
            Ui.notify(path, true)
    }

    function askReset(mode) {
        pendingResetMode = mode
        if (mode === 1) {
            confirmDialog.openWith(qsTr("Reset to demo data?"),
                                   qsTr("This replaces every member, plan, payment and visit with the sample gym. Anything you have entered will be lost."),
                                   qsTr("Load demo data"), true, "database")
        } else {
            confirmDialog.openWith(qsTr("Erase all data?"),
                                   qsTr("This deletes every member, payment and visit and restores the default plans and settings. This cannot be undone."),
                                   qsTr("Erase everything"), true, "trash")
        }
    }

    Component.onCompleted: loadValues()
    Connections {
        target: backend
        function onSettingsChanged() {
            if (!gymField.inputItem.activeFocus && !currencyField.inputItem.activeFocus)
                page.loadValues()
        }
    }
    Connections {
        target: translator
        function onChanged() { page.loadValues() }
    }

    component Card: Rectangle {
        id: card
        property string title: ""
        property string subtitle: ""
        property string icon: "gear"
        default property alias body: bodyColumn.data
        Layout.fillWidth: true
        implicitHeight: bodyColumn.implicitHeight + 44
        color: Ui.surface()
        border.width: 1
        border.color: Ui.border()
        radius: Math.min(theme.radius, 10)

        ColumnLayout {
            id: bodyColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 20
            spacing: 14

            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 11
                Rectangle {
                    width: 30
                    height: 30
                    radius: 8
                    color: theme.alpha(theme.accent, 0.14)
                    Icon { anchors.centerIn: parent; name: card.icon; font.pixelSize: 13; color: theme.accent }
                }
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 1
                    Text { text: card.title; color: theme.foreground; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Text {
                        Layout.fillWidth: true
                        visible: card.subtitle !== ""
                        text: card.subtitle
                        color: Ui.muted()
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    component FieldLabel: Text {
        color: Ui.muted()
        font.pixelSize: 12
    }

    ScrollView {
        id: scroll
        anchors.fill: parent
        anchors.leftMargin: 28
        anchors.topMargin: 28
        anchors.bottomMargin: 28
        anchors.rightMargin: 20
        rightPadding: 8
        clip: true
        contentWidth: availableWidth
        ScrollBar.vertical: AppScrollBar {}

        ColumnLayout {
            width: scroll.availableWidth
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
                        text: qsTr("Settings")
                        color: theme.foreground
                        font.pixelSize: 25
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: qsTr("Gym details, card reader setup and your data.")
                        color: Ui.muted()
                        font.pixelSize: 13
                    }
                }
                Text {
                    visible: page.errorText !== ""
                    text: page.errorText
                    color: theme.token("red")
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.maximumWidth: 360
                }
                AppButton {
                    icon: "check"
                    text: qsTr("Save settings")
                    variant: "primary"
                    onClicked: page.save()
                }
            }

            // Gym details
            Card {
                title: qsTr("Gym details")
                subtitle: qsTr("How the gym is named, priced and how early expiring memberships are flagged.")
                icon: "building"

                RowLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 14
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        FieldLabel { text: qsTr("Gym name") }
                        AppTextField {
                            id: gymField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Forge Fitness")
                            icon: "dumbbell"
                            maximumLength: 60
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: false
                        Layout.preferredWidth: 130
                        spacing: 5
                        FieldLabel { text: qsTr("Currency symbol") }
                        AppTextField {
                            id: currencyField
                            Layout.fillWidth: true
                            placeholderText: "$"
                            mono: true
                            maximumLength: 4
                            horizontalAlignment: TextInput.AlignHCenter
                        }
                    }
                }
                RowLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 14
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        FieldLabel { text: qsTr("Warn about expiry (days before)") }
                        AppTextField {
                            id: expiringField
                            Layout.fillWidth: true
                            placeholderText: "7"
                            icon: "clock"
                            mono: true
                            maximumLength: 2
                            validator: IntValidator { bottom: 1; top: 60 }
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        FieldLabel { text: qsTr("Auto check-out after (hours)") }
                        AppTextField {
                            id: autoField
                            Layout.fillWidth: true
                            placeholderText: "4"
                            icon: "stopwatch"
                            mono: true
                            maximumLength: 2
                            validator: IntValidator { bottom: 1; top: 24 }
                        }
                    }
                }
            }

            // Reader
            Card {
                title: qsTr("Card reader")
                subtitle: qsTr("Most USB RFID readers act like a keyboard. Plug one in and scan — no drivers needed.")
                icon: "fingerprint"

                RowLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 10
                    AppButton {
                        icon: "keyboard"
                        text: qsTr("Keyboard-wedge reader (USB)")
                        variant: "chip"
                        selected: page.readerMode === "keyboard"
                        onClicked: page.readerMode = "keyboard"
                    }
                    AppButton {
                        icon: "plug"
                        text: qsTr("Serial reader")
                        variant: "chip"
                        selected: page.readerMode === "serial"
                        onClicked: page.readerMode = "serial"
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitWidth: statusRow.implicitWidth + 22
                        implicitHeight: 30
                        radius: 15
                        color: theme.alpha(backend.readerConnected ? theme.token("green") : theme.token("red"), 0.13)
                        border.width: 1
                        border.color: theme.alpha(backend.readerConnected ? theme.token("green") : theme.token("red"), 0.3)
                        Row {
                            id: statusRow
                            anchors.centerIn: parent
                            spacing: 7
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
                            }
                        }
                    }
                    AppButton {
                        icon: "arrows-rotate"
                        text: qsTr("Reconnect")
                        compact: true
                        onClicked: backend.reconnectReader()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    visible: page.readerMode === "serial"
                    implicitHeight: serialColumn.implicitHeight + 30
                    color: Ui.surface()
                    border.width: 1
                    border.color: Ui.border()
                    radius: Math.min(theme.radius, 8)

                    ColumnLayout {
                        id: serialColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 15
                        spacing: 12
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 14
                            ColumnLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 5
                                FieldLabel { text: qsTr("Serial device") }
                                AppTextField {
                                    id: portField
                                    Layout.fillWidth: true
                                    placeholderText: backend.defaultSerialPort
                                    icon: "plug"
                                    mono: true
                                    maximumLength: 120
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: false
                                Layout.preferredWidth: 140
                                spacing: 5
                                FieldLabel { text: qsTr("Baud rate") }
                                AppComboBox {
                                    Layout.fillWidth: true
                                    options: page.bauds
                                    value: page.serialBaud
                                    onActivated: function(v) { page.serialBaud = Number(v) }
                                }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: backend.serialPortHint
                            color: Ui.faint()
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            visible: page.detectedPorts.length > 0
                            spacing: 6
                            Text {
                                text: qsTr("Detected:")
                                color: Ui.faint()
                                font.pixelSize: 11
                            }
                            Flow {
                                id: detectedFlow
                                Layout.fillWidth: true
                                Layout.preferredHeight: childrenRect.height
                                spacing: 6
                                Repeater {
                                    model: page.detectedPorts
                                    AppButton {
                                        text: modelData
                                        compact: true
                                        selected: portField.text === modelData
                                        onClicked: portField.text = modelData
                                    }
                                }
                            }
                        }
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Save settings to apply a change to the reader mode, port or baud rate.")
                                color: Ui.faint()
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                            AppButton {
                                icon: "check"
                                text: qsTr("Apply reader settings")
                                compact: true
                                onClicked: page.save()
                            }
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: page.readerMode === "keyboard"
                    text: qsTr("The reader types the card ID and presses Enter. Keep the cursor out of text fields while scanning at the front desk.")
                    color: Ui.faint()
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }
            }

            // Data & exports
            Card {
                title: qsTr("Data & exports")
                subtitle: qsTr("Everything lives in one local SQLite file. Export a CSV any time for spreadsheets or your accountant.")
                icon: "database"

                RowLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 10
                    AppButton {
                        Layout.fillWidth: true
                        icon: "file-csv"
                        text: qsTr("Members CSV")
                        onClicked: page.exportKind("members", qsTr("Members"))
                    }
                    AppButton {
                        Layout.fillWidth: true
                        icon: "file-csv"
                        text: qsTr("Payments CSV")
                        onClicked: page.exportKind("payments", qsTr("Payments"))
                    }
                    AppButton {
                        Layout.fillWidth: true
                        icon: "file-csv"
                        text: qsTr("Attendance CSV")
                        onClicked: page.exportKind("attendance", qsTr("Attendance"))
                    }
                    AppButton {
                        Layout.fillWidth: true
                        icon: "file-csv"
                        text: qsTr("Plans CSV")
                        onClicked: page.exportKind("plans", qsTr("Plans"))
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    color: theme.alpha(theme.foreground, 0.03)
                    border.width: 1
                    border.color: Ui.border()
                    radius: Math.min(theme.radius, 8)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        Icon { name: "database"; font.pixelSize: 12; color: Ui.faint() }
                        Text {
                            Layout.fillWidth: true
                            text: backend.databasePath
                            color: Ui.muted()
                            font.pixelSize: 12
                            font.family: "JetBrainsMono Nerd Font"
                            elide: Text.ElideMiddle
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: theme.alpha(theme.foreground, 0.07) }

                RowLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 14
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: qsTr("Reset data"); color: theme.foreground; font.pixelSize: 13; font.weight: Font.Medium }
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Start over with sample data for a demo, or with an empty gym and just the default plans.")
                            color: Ui.faint()
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                        }
                    }
                    AppButton {
                        icon: "database"
                        text: qsTr("Load demo data")
                        variant: "secondary"
                        onClicked: page.askReset(1)
                    }
                    AppButton {
                        icon: "trash"
                        text: qsTr("Erase all data")
                        variant: "danger"
                        onClicked: page.askReset(2)
                    }
                }
            }

            // Shortcuts
            Card {
                title: qsTr("Keyboard shortcuts")
                icon: "keyboard"
                RowLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 18
                    Repeater {
                        model: [
                            { keys: "Ctrl+1 … 7", label: qsTr("Switch page") },
                            { keys: "Ctrl+N", label: qsTr("New member") },
                            { keys: "Ctrl+F", label: qsTr("Search members") },
                            { keys: "Ctrl+P", label: qsTr("Record payment") },
                            { keys: "K", label: qsTr("Kiosk mode") },
                            { keys: "F1", label: qsTr("All shortcuts") }
                        ]
                        delegate: RowLayout {
                            required property var modelData
                            spacing: 7
                            Rectangle {
                                implicitWidth: keyText.implicitWidth + 14
                                implicitHeight: 24
                                radius: Math.min(theme.radius, 5)
                                color: Ui.surfaceStrong()
                                border.width: 1
                                border.color: Ui.border()
                                Text {
                                    id: keyText
                                    anchors.centerIn: parent
                                    text: modelData.keys
                                    color: theme.accent
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11
                                }
                            }
                            Text { text: modelData.label; color: Ui.muted(); font.pixelSize: 12 }
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 6 }
        }
    }

    ConfirmDialog {
        id: confirmDialog
        onConfirmed: {
            const mode = page.pendingResetMode === 1 ? "demo" : "fresh"
            const r = backend.resetData(mode)
            if (!r.ok) {
                Ui.notify(r.error || qsTr("Could not reset the data."), true)
                return
            }
            Ui.notify(page.pendingResetMode === 1 ? qsTr("Demo data loaded.") : qsTr("All data erased."), false)
            page.pendingResetMode = 0
            page.loadValues()
        }
    }
}
