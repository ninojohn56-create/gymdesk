import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

Popup {
    id: popup
    property int planId: 0
    readonly property bool editMode: planId > 0
    property string selectedColor: "accent"
    property bool currentActive: true
    property string errorText: ""
    signal saved(int planId)

    readonly property var colors: ["accent", "blue", "green", "orange", "magenta", "cyan", "yellow", "red"]

    function openNew() {
        planId = 0
        errorText = ""
        currentActive = true
        nameField.text = ""
        descriptionField.text = ""
        priceField.text = ""
        durationField.text = "30"
        visitField.text = "0"
        selectedColor = "accent"
        titleText.text = qsTr("New plan")
        open()
        nameField.takeFocus()
    }

    function openEdit(id) {
        let plan = null
        const all = backend.plans(true)
        for (let i = 0; i < all.length; ++i)
            if (all[i].id === id)
                plan = all[i]
        if (!plan) {
            Ui.notify(qsTr("That plan no longer exists."), true)
            return
        }
        planId = id
        errorText = ""
        currentActive = plan.active
        nameField.text = plan.name
        descriptionField.text = plan.description
        priceField.text = plan.plain_price
        durationField.text = String(plan.duration_days)
        visitField.text = String(plan.visit_limit)
        selectedColor = plan.color || "accent"
        titleText.text = qsTr("Edit plan")
        open()
        nameField.takeFocus()
    }

    function save() {
        errorText = ""
        const r = backend.savePlan({
            id: planId,
            name: nameField.text,
            description: descriptionField.text,
            price: priceField.text,
            duration_days: parseInt(durationField.text, 10) || 0,
            visit_limit: parseInt(visitField.text, 10) || 0,
            color: selectedColor,
            active: currentActive
        })
        if (!r.ok) {
            errorText = r.error || qsTr("Could not save the plan.")
            return
        }
        close()
        Ui.notify(editMode ? qsTr("Plan updated.") : qsTr("Plan created."), false)
        popup.saved(r.id)
    }

    width: 600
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
    onAboutToShow: Ui.beginModal()
    onClosed: Ui.endModal()

    contentItem: ColumnLayout {
        spacing: 0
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
                    text: qsTr("Price, length and visit rules for this membership.")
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

        ColumnLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.margins: 22
            Layout.topMargin: 18
            Layout.bottomMargin: 16
            spacing: 14

            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 5
                Text { text: qsTr("Plan name") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                AppTextField {
                    id: nameField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Monthly")
                    maximumLength: 60
                }
            }
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 5
                Text { text: qsTr("Description"); color: Ui.muted(); font.pixelSize: 12 }
                TextAreaField {
                    id: descriptionField
                    Layout.fillWidth: true
                    minHeight: 64
                    placeholderText: qsTr("What does this plan include?")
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
                    Text { text: qsTr("Price") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                    AppTextField {
                        id: priceField
                        Layout.fillWidth: true
                        placeholderText: qsTr("49.00")
                        icon: "wallet"
                        mono: true
                        maximumLength: 12
                    }
                }
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 5
                    Text { text: qsTr("Duration in days") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                    AppTextField {
                        id: durationField
                        Layout.fillWidth: true
                        placeholderText: "30"
                        icon: "calendar-days"
                        mono: true
                        maximumLength: 4
                        validator: IntValidator { bottom: 1; top: 3650 }
                    }
                }
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 5
                    Text { text: qsTr("Visit limit"); color: Ui.muted(); font.pixelSize: 12 }
                    AppTextField {
                        id: visitField
                        Layout.fillWidth: true
                        placeholderText: qsTr("0 = unlimited")
                        icon: "id-card"
                        mono: true
                        maximumLength: 5
                        validator: IntValidator { bottom: 0; top: 100000 }
                    }
                }
            }
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 8
                Text { text: qsTr("Accent color"); color: Ui.muted(); font.pixelSize: 12 }
                RowLayout {
                    spacing: 10
                    Repeater {
                        model: popup.colors
                        delegate: Rectangle {
                            id: swatch
                            required property string modelData
                            width: 30
                            height: 30
                            radius: 15
                            color: Ui.token(modelData)
                            border.width: popup.selectedColor === modelData ? 3 : 1
                            border.color: popup.selectedColor === modelData ? theme.foreground : theme.alpha(theme.foreground, 0.2)
                            scale: popup.selectedColor === modelData ? 1.08 : 1.0
                            Behavior on scale { NumberAnimation { duration: 90 } }
                            Icon {
                                anchors.centerIn: parent
                                visible: popup.selectedColor === swatch.modelData
                                name: "check"
                                font.pixelSize: 11
                                color: theme.onColor(swatch.modelData === "accent" ? theme.accent : Ui.token(swatch.modelData))
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: popup.selectedColor = swatch.modelData
                            }
                        }
                    }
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
            Item { Layout.fillWidth: true }
            AppButton {
                text: qsTr("Cancel")
                onClicked: popup.close()
            }
            AppButton {
                icon: "check"
                text: popup.editMode ? qsTr("Save changes") : qsTr("Create plan")
                variant: "primary"
                onClicked: popup.save()
            }
        }
    }
}
