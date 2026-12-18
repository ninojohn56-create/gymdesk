import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

Popup {
    id: popup
    property int memberId: 0
    readonly property bool editMode: memberId > 0
    property bool awaitingCard: false
    property string errorText: ""
    property string planSummary: ""
    property var planOptions: []
    property var _membersCache: []
    signal saved(int memberId)

    function fieldLabel(text) { return text }

    function loadPlans() {
        const list = backend.plans(false)
        const opts = []
        for (let i = 0; i < list.length; ++i)
            opts.push({ value: list[i].id, label: list[i].name + " · " + list[i].price_label })
        planOptions = opts
    }

    function openNew() {
        memberId = 0
        errorText = ""
        firstField.text = ""
        lastField.text = ""
        emailField.text = ""
        phoneField.text = ""
        cardField.text = ""
        addressField.text = ""
        birthField.text = ""
        emergencyNameField.text = ""
        emergencyPhoneField.text = ""
        notesField.text = ""
        joinedField.text = backend.todayIso()
        loadPlans()
        planCombo.value = planOptions.length > 0 ? planOptions[0].value : ""
        titleText.text = qsTr("New member")
        subtitleText.text = qsTr("A membership number is assigned automatically.")
        open()
    }

    function openEdit(id) {
        const m = backend.member(id)
        if (!m || m.id === undefined) {
            Ui.notify(qsTr("That member no longer exists."), true)
            return
        }
        memberId = id
        errorText = ""
        firstField.text = m.first_name || ""
        lastField.text = m.last_name || ""
        emailField.text = m.email || ""
        phoneField.text = m.phone || ""
        cardField.text = m.card_uid || ""
        addressField.text = m.address || ""
        birthField.text = m.birth_date || ""
        emergencyNameField.text = m.emergency_name || ""
        emergencyPhoneField.text = m.emergency_phone || ""
        notesField.text = m.notes || ""
        joinedField.text = m.joined_on || ""
        loadPlans()
        planCombo.value = m.plan_id
        planSummary = [m.code, m.plan_name, backend.statusLabel(m.status),
                       m.expires_on ? qsTr("expires %1").arg(m.expires_label) : ""].filter(function(x) { return !!x }).join("  ·  ")
        titleText.text = qsTr("Edit member")
        subtitleText.text = (m.first_name || "") + " " + (m.last_name || "") + "  ·  " + m.code
        open()
    }

    function save() {
        errorText = ""
        const data = {
            id: memberId,
            first_name: firstField.text,
            last_name: lastField.text,
            email: emailField.text,
            phone: phoneField.text,
            card_uid: cardField.text,
            address: addressField.text,
            birth_date: birthField.text,
            emergency_name: emergencyNameField.text,
            emergency_phone: emergencyPhoneField.text,
            notes: notesField.text
        }
        if (!editMode) {
            data.plan_id = Number(planCombo.value)
            data.joined_on = joinedField.text
        }
        const r = backend.saveMember(data)
        if (!r.ok) {
            errorText = r.error || qsTr("Could not save the member.")
            return
        }
        const savedId = r.id
        close()
        Ui.notify(editMode ? qsTr("Member updated.") : qsTr("Member added."), false)
        popup.saved(savedId)
    }

    width: 760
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
        firstField.takeFocus()
    }
    onClosed: {
        awaitingCard = false
        Ui.endModal()
    }

    Connections {
        target: backend
        function onCardRead(uid) {
            if (popup.opened) {
                cardField.text = uid
                popup.awaitingCard = false
            }
        }
    }

    contentItem: ColumnLayout {
        spacing: 0

        // Header
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 22
            Layout.bottomMargin: 14
            spacing: 12
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 2
                Text {
                    id: titleText
                    color: theme.foreground
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                }
                Text {
                    id: subtitleText
                    color: Ui.muted()
                    font.pixelSize: 12
                }
            }
            AppButton {
                variant: "ghost"
                icon: "xmark"
                compact: true
                onClicked: popup.close()
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

        // Body
        ColumnLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 22
            Layout.topMargin: 18
            Layout.bottomMargin: 16
            spacing: 14

            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 18

                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 12

                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("First name") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                        AppTextField {
                            id: firstField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Maya")
                            maximumLength: 60
                            onAccepted: lastField.takeFocus()
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Last name") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                        AppTextField {
                            id: lastField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Patel")
                            maximumLength: 60
                            onAccepted: emailField.takeFocus()
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Email"); color: Ui.muted(); font.pixelSize: 12 }
                        AppTextField {
                            id: emailField
                            Layout.fillWidth: true
                            placeholderText: "name@example.com"
                            icon: "envelope"
                            maximumLength: 120
                            inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Phone"); color: Ui.muted(); font.pixelSize: 12 }
                        AppTextField {
                            id: phoneField
                            Layout.fillWidth: true
                            placeholderText: qsTr("(555) 010-0000")
                            icon: "phone"
                            maximumLength: 40
                            inputMethodHints: Qt.ImhDialableCharactersOnly
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Card ID"); color: Ui.muted(); font.pixelSize: 12 }
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 8
                            AppTextField {
                                id: cardField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Scan or type a card ID")
                                icon: "id-card"
                                mono: true
                                maximumLength: 32
                                onTextChanged: if (text.length > 0) popup.awaitingCard = false
                            }
                            AppButton {
                                text: popup.awaitingCard ? qsTr("Listening…") : qsTr("Scan")
                                icon: "fingerprint"
                                variant: popup.awaitingCard ? "primary" : "secondary"
                                onClicked: {
                                    cardField.takeFocus()
                                    popup.awaitingCard = true
                                }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: popup.awaitingCard ? qsTr("Scan the card now, or type the ID above.") : qsTr("Optional. Leave empty to check in from the front desk.")
                            color: popup.awaitingCard ? theme.accent : Ui.faint()
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                        }
                    }
                }

                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 12

                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        visible: !popup.editMode
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Membership plan") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                        AppComboBox {
                            id: planCombo
                            Layout.fillWidth: true
                            options: popup.planOptions
                            placeholderText: qsTr("Choose a plan")
                        }
                    }
                    Rectangle {
                        visible: popup.editMode
                        Layout.fillWidth: true
                        implicitHeight: planSummaryRow.implicitHeight + 24
                        color: Ui.surface()
                        border.width: 1
                        border.color: Ui.border()
                        radius: Math.min(theme.radius, 8)
                        RowLayout {
                            id: planSummaryRow
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            Icon { name: "id-card"; color: theme.accent; font.pixelSize: 14 }
                            Text {
                                Layout.fillWidth: true
                                text: popup.planSummary
                                color: theme.foreground
                                font.pixelSize: 12
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        visible: !popup.editMode
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Joined on"); color: Ui.muted(); font.pixelSize: 12 }
                        AppTextField {
                            id: joinedField
                            Layout.fillWidth: true
                            placeholderText: "YYYY-MM-DD"
                            mono: true
                            maximumLength: 10
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Address"); color: Ui.muted(); font.pixelSize: 12 }
                        AppTextField {
                            id: addressField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Street, city")
                            icon: "location-dot"
                            maximumLength: 160
                        }
                    }
                    ColumnLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 5
                        Text { text: qsTr("Birth date"); color: Ui.muted(); font.pixelSize: 12 }
                        AppTextField {
                            id: birthField
                            Layout.fillWidth: true
                            placeholderText: "YYYY-MM-DD"
                            icon: "cake-candles"
                            mono: true
                            maximumLength: 10
                        }
                    }
                    RowLayout {
                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                        Layout.fillWidth: true
                        spacing: 10
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 5
                            Text { text: qsTr("Emergency contact"); color: Ui.muted(); font.pixelSize: 12 }
                            AppTextField {
                                id: emergencyNameField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Full name")
                                maximumLength: 60
                            }
                        }
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 5
                            Text { text: qsTr("Their phone"); color: Ui.muted(); font.pixelSize: 12 }
                            AppTextField {
                                id: emergencyPhoneField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Phone")
                                maximumLength: 40
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 5
                Text { text: qsTr("Notes"); color: Ui.muted(); font.pixelSize: 12 }
                TextAreaField {
                    id: notesField
                    Layout.fillWidth: true
                    minHeight: 66
                    placeholderText: qsTr("Goals, medical notes, anything the front desk should know.")
                }
            }

            Text {
                Layout.fillWidth: true
                visible: popup.errorText !== ""
                text: popup.errorText
                color: theme.token("red")
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 18
            Layout.topMargin: 14
            Layout.bottomMargin: 16
            spacing: 10
            Text {
                Layout.fillWidth: true
                text: popup.editMode ? qsTr("Membership dates change through renewals.") : qsTr("Plan dates start from the join date.")
                color: Ui.faint()
                font.pixelSize: 11
                elide: Text.ElideRight
            }
            AppButton {
                text: qsTr("Cancel")
                onClicked: popup.close()
            }
            AppButton {
                icon: "check"
                text: popup.editMode ? qsTr("Save changes") : qsTr("Add member")
                variant: "primary"
                onClicked: popup.save()
            }
        }
    }
}
