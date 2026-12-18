import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

Popup {
    id: popup
    property int lockedMemberId: 0
    readonly property bool renewMode: lockedMemberId > 0
    readonly property int selectedMemberId: renewMode ? lockedMemberId : Number(memberCombo.value || 0)
    property bool amountEdited: false
    property bool applyPlan: true
    property string errorText: ""
    property string memberSummary: ""
    property var memberOptions: []
    property var planOptions: []
    property var plansCache: []
    property var preview: ({})
    property bool _loading: false
    signal saved(var result)

    readonly property var methods: [
        { value: "card", label: qsTr("Card") },
        { value: "cash", label: qsTr("Cash") },
        { value: "bank_transfer", label: qsTr("Bank transfer") },
        { value: "other", label: qsTr("Other") }
    ]

    function refreshCaches() {
        const pl = backend.plans(false)
        plansCache = pl
        const po = []
        for (let i = 0; i < pl.length; ++i)
            po.push({ value: pl[i].id, label: pl[i].name + " · " + pl[i].price_label + qsTr(" / %1 days").arg(pl[i].duration_days) })
        planOptions = po
        const ms = backend.members("", "all")
        const mo = []
        for (let i = 0; i < ms.length; ++i)
            mo.push({ value: ms[i].id, label: ms[i].name + " · " + ms[i].code })
        memberOptions = mo
    }

    function planFor(id) {
        for (let i = 0; i < plansCache.length; ++i)
            if (plansCache[i].id === Number(id))
                return plansCache[i]
        return null
    }

    function fillAmountFromPlan() {
        const p = planFor(planCombo.value)
        if (p && !amountEdited)
            amountField.text = p.plain_price
    }

    function updatePreview() {
        if (applyPlan && selectedMemberId > 0 && Number(planCombo.value) > 0)
            preview = backend.previewRenewal(selectedMemberId, Number(planCombo.value))
        else
            preview = {}
    }

    function resetCommon() {
        errorText = ""
        amountEdited = false
        applyPlan = true
        paidField.text = backend.todayIso()
        methodCombo.value = "card"
        noteField.text = ""
        refreshCaches()
        methodCombo.value = "card"
    }

    function openNew() {
        lockedMemberId = 0
        resetCommon()
        memberCombo.value = ""
        planCombo.value = planOptions.length > 0 ? planOptions[0].value : ""
        amountField.text = ""
        amountEdited = false
        fillAmountFromPlan()
        titleText.text = qsTr("Record payment")
        subtitleText.text = qsTr("Take a payment and, if you like, apply a plan to the membership.")
        open()
    }

    function openRenew(memberId, planIdHint) {
        const m = backend.member(memberId)
        if (!m || m.id === undefined) {
            Ui.notify(qsTr("That member no longer exists."), true)
            return
        }
        lockedMemberId = memberId
        resetCommon()
        memberSummary = m.name + "  ·  " + m.code + "  ·  " + backend.statusLabel(m.status)
        let pid = planIdHint && Number(planIdHint) > 0 ? Number(planIdHint) : m.plan_id
        if (!planFor(pid) && planOptions.length > 0)
            pid = planOptions[0].value
        planCombo.value = pid
        amountField.text = ""
        amountEdited = false
        fillAmountFromPlan()
        noteField.text = qsTr("Membership renewal")
        titleText.text = qsTr("Renew membership")
        subtitleText.text = qsTr("Extends from today or from the current expiry, whichever is later.")
        open()
    }

    function save() {
        errorText = ""
        const data = {
            member_id: selectedMemberId,
            plan_id: Number(planCombo.value || 0),
            amount: amountField.text,
            method: methodCombo.value,
            paid_on: paidField.text,
            note: noteField.text,
            apply_plan: applyPlan
        }
        const r = backend.recordPayment(data)
        if (!r.ok) {
            errorText = r.error || qsTr("Could not save the payment.")
            return
        }
        close()
        Ui.notify(r.applied ? qsTr("Payment recorded — membership renewed.") : qsTr("Payment recorded."), false)
        popup.saved(r)
    }

    width: 580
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
                    id: subtitleText
                    Layout.fillWidth: true
                    color: Ui.muted()
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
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
                Text { text: qsTr("Member") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                AppComboBox {
                    visible: !popup.renewMode
                    id: memberCombo
                    Layout.fillWidth: true
                    options: popup.memberOptions
                    placeholderText: qsTr("Choose a member")
                    onActivated: { popup.updatePreview() }
                }
                Rectangle {
                    visible: popup.renewMode
                    Layout.fillWidth: true
                    implicitHeight: 38
                    color: Ui.surface()
                    border.width: 1
                    border.color: Ui.border()
                    radius: Math.min(theme.radius, 8)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        Icon { name: "user"; font.pixelSize: 13; color: theme.accent }
                        Text {
                            Layout.fillWidth: true
                            text: popup.memberSummary
                            color: theme.foreground
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 5
                Text { text: qsTr("Plan"); color: Ui.muted(); font.pixelSize: 12 }
                AppComboBox {
                    id: planCombo
                    Layout.fillWidth: true
                    options: popup.planOptions
                    placeholderText: qsTr("No plan — payment only")
                    onActivated: {
                        if (!popup.amountEdited) {
                            const p = popup.planFor(value)
                            if (p)
                                amountField.text = p.plain_price
                        }
                        popup.updatePreview()
                    }
                }
            }

            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 14
                ColumnLayout {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 132
                    spacing: 5
                    Text { text: qsTr("Amount") + " *"; color: Ui.muted(); font.pixelSize: 12 }
                    AppTextField {
                        id: amountField
                        Layout.fillWidth: true
                        placeholderText: qsTr("49.00")
                        icon: "wallet"
                        mono: true
                        maximumLength: 14
                        onTextChanged: if (!popup._loading && amountField.inputItem.activeFocus) popup.amountEdited = true
                    }
                }
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 5
                    Text { text: qsTr("Method"); color: Ui.muted(); font.pixelSize: 12 }
                    AppComboBox {
                        id: methodCombo
                        Layout.fillWidth: true
                        options: popup.methods
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 154
                    spacing: 5
                    Text { text: qsTr("Paid on"); color: Ui.muted(); font.pixelSize: 12 }
                    AppTextField {
                        id: paidField
                        Layout.fillWidth: true
                        placeholderText: "YYYY-MM-DD"
                        icon: "calendar"
                        mono: true
                        maximumLength: 10
                    }
                }
            }

            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 5
                Text { text: qsTr("Note"); color: Ui.muted(); font.pixelSize: 12 }
                AppTextField {
                    id: noteField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Optional note for the receipt")
                    maximumLength: 300
                }
            }

            Rectangle {
                Layout.fillWidth: true
                color: Ui.surface()
                border.width: 1
                border.color: Ui.border()
                radius: Math.min(theme.radius, 8)
                implicitHeight: applyCol.implicitHeight + 24
                ColumnLayout {
                    id: applyCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8
                    CheckRow {
                        id: applyRow
                        checked: popup.applyPlan
                        text: qsTr("Apply this plan and update the membership dates")
                        onToggled: function(checked) {
                            popup.applyPlan = checked
                            popup.updatePreview()
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: popup.applyPlan
                        text: {
                            if (popup.selectedMemberId <= 0 || Number(planCombo.value) <= 0)
                                return qsTr("Pick a member and a plan to preview the new expiry date.")
                            if (popup.preview && popup.preview.ok)
                                return qsTr("Renews from %1 — new expiry %2 (visits reset).").arg(popup.preview.base_label).arg(popup.preview.full_expires_label)
                            return ""
                        }
                        color: popup.preview && popup.preview.ok ? theme.token("green") : Ui.faint()
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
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
                text: popup.renewMode ? qsTr("Record and renew") : qsTr("Record payment")
                variant: "primary"
                onClicked: popup.save()
            }
        }
    }
}
