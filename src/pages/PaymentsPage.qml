import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"
import "../dialogs"

Item {
    id: page

    property string query: ""
    property var rows: []
    property var summary: ({})
    property var months: []
    property int pendingDeleteId: 0
    property string pendingDeleteLabel: ""

    readonly property int monthCount: rows.length

    function reload() {
        rows = backend.payments(query)
        summary = backend.paymentSummary()
        months = backend.monthlyRevenue()
    }

    function openNew() {
        paymentDialog.openNew()
    }

    function openRenew(memberId) {
        paymentDialog.openRenew(memberId)
    }

    function exportCsv() {
        const path = backend.exportCsv("payments")
        if (path.startsWith("/"))
            Ui.notify(qsTr("Payments exported to %1").arg(path), false)
        else
            Ui.notify(path, true)
    }

    function compactMoney(cents) {
        if (cents >= 100000)
            return backend.currencySymbol + (cents / 100000).toFixed(1) + "k"
        return backend.currencySymbol + String(Math.round(cents / 100))
    }

    function askDelete(row) {
        pendingDeleteId = row.id
        pendingDeleteLabel = row.amount_label + "  ·  " + row.member_name
        confirmDialog.openWith(qsTr("Delete payment?"),
                               qsTr("Delete the %1 payment from %2? This removes it from revenue and cannot be undone.").arg(row.amount_label).arg(row.member_name),
                               qsTr("Delete payment"), true, "trash")
    }

    Component.onCompleted: reload()
    Connections {
        target: backend
        function onDataChanged() { page.reload() }
    }
    Connections {
        target: translator
        function onChanged() { page.reload() }
    }

    component MoneyCard: Rectangle {
        id: card
        property string title: ""
        property string value: ""
        property string caption: ""
        property string icon: "wallet"
        property color tint: theme.accent
        Layout.fillWidth: true
        implicitHeight: 102
        radius: Math.min(theme.radius, 10)
        color: Ui.surface()
        border.width: 1
        border.color: Ui.border()
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 2
            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 8
                Text { Layout.fillWidth: true; text: card.title; color: Ui.muted(); font.pixelSize: 12; elide: Text.ElideRight }
                Rectangle {
                    width: 26
                    height: 26
                    radius: 13
                    color: theme.alpha(card.tint, 0.16)
                    Icon { anchors.centerIn: parent; name: card.icon; font.pixelSize: 11; color: card.tint }
                }
            }
            Text { text: card.value; color: theme.foreground; font.pixelSize: 23; font.weight: Font.DemiBold }
            Item { Layout.fillHeight: true }
            Text { Layout.fillWidth: true; text: card.caption; color: Ui.faint(); font.pixelSize: 11; elide: Text.ElideRight }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 28
        spacing: 16

        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            spacing: 14
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: qsTr("Payments")
                    color: theme.foreground
                    font.pixelSize: 25
                    font.weight: Font.DemiBold
                }
                Text {
                    text: qsTr("%1  ·  %2 payments this month").arg(page.summary.month_name || "").arg(page.summary.month_count || 0)
                    color: Ui.muted()
                    font.pixelSize: 13
                }
            }
            AppButton {
                icon: "download"
                text: qsTr("Export CSV")
                onClicked: page.exportCsv()
            }
            AppButton {
                icon: "plus"
                text: qsTr("Record payment")
                variant: "primary"
                onClicked: page.openNew()
            }
        }

        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            spacing: 14
            MoneyCard {
                title: qsTr("This month")
                value: page.summary.month_label || backend.money(0)
                caption: qsTr("%1 payments").arg(page.summary.month_count || 0)
                icon: "wallet"
                tint: theme.token("green")
            }
            MoneyCard {
                title: qsTr("Today")
                value: page.summary.today_label || backend.money(0)
                caption: qsTr("%1 payments").arg(page.summary.today_count || 0)
                icon: "coins"
                tint: theme.token("yellow")
            }
            MoneyCard {
                title: qsTr("Last month")
                value: page.summary.last_month_label || backend.money(0)
                caption: qsTr("%1 payments").arg(page.summary.last_month_count || 0)
                icon: "clock-rotate-left"
                tint: theme.token("blue")
            }
            MoneyCard {
                title: qsTr("Average payment")
                value: page.summary.average_label || backend.money(0)
                caption: qsTr("Based on this month")
                icon: "money-bill-wave"
                tint: theme.token("magenta")
            }
        }

        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.maximumHeight: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 16

            // Payments table
            Rectangle {
                id: tablePanel
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: Ui.surface()
                border.width: 1
                border.color: Ui.border()
                radius: Math.min(theme.radius, 10)
                clip: true
                readonly property bool wide: width > 700

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 56
                        color: "transparent"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            spacing: 12
                            AppTextField {
                                Layout.preferredWidth: 290
                                placeholderText: qsTr("Search member, plan or note")
                                icon: "magnifying-glass"
                                onTextChanged: {
                                    if (page.query !== text) {
                                        page.query = text
                                        page.reload()
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: page.rows.length === 1 ? qsTr("1 payment") : qsTr("%1 payments").arg(page.rows.length)
                                color: Ui.faint()
                                font.pixelSize: 12
                            }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        color: theme.alpha(theme.foreground, 0.03)
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 10
                            spacing: 10
                            Text { Layout.preferredWidth: 96; text: qsTr("Date"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Text { Layout.fillWidth: true; text: qsTr("Member"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Text { visible: tablePanel.wide; Layout.preferredWidth: 96; text: qsTr("Plan"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Text { visible: tablePanel.wide; Layout.preferredWidth: 98; text: qsTr("Method"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Text { Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight; text: qsTr("Amount"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Item { width: 28 }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                    ListView {
                        id: paymentList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: page.rows
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: AppScrollBar {}
                        delegate: Rectangle {
                            id: payRow
                            required property var modelData
                            width: paymentList.width
                            height: 56
                            color: payHover.hovered ? theme.alpha(theme.foreground, 0.04) : "transparent"
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 12
                                spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: 96
                                    spacing: 0
                                    Text { Layout.fillWidth: true; text: payRow.modelData.date_label; color: theme.foreground; font.pixelSize: 12; elide: Text.ElideRight }
                                    Text { Layout.fillWidth: true; text: payRow.modelData.paid_on; color: Ui.faint(); font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; elide: Text.ElideRight }
                                }
                                RowLayout {
                                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                                    Layout.fillWidth: true
                                    spacing: 9
                                    Avatar { initials: payRow.modelData.initials; token: payRow.modelData.avatar; size: 30 }
                                    ColumnLayout {
                                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text { Layout.fillWidth: true; text: payRow.modelData.member_name; color: theme.foreground; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight }
                                        Text { Layout.fillWidth: true; text: payRow.modelData.member_code + (payRow.modelData.note !== "" ? "  ·  " + payRow.modelData.note : ""); color: Ui.faint(); font.pixelSize: 11; elide: Text.ElideRight }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: false
                                    visible: tablePanel.wide
                                    Layout.preferredWidth: 96
                                    spacing: 5
                                    Rectangle { width: 6; height: 6; radius: 3; color: Ui.token(payRow.modelData.plan_color || "accent") }
                                    Text {
                                        Layout.fillWidth: true
                                        text: payRow.modelData.plan_name !== "" ? payRow.modelData.plan_name : qsTr("General")
                                        color: Ui.muted()
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: false
                                    visible: tablePanel.wide
                                    Layout.preferredWidth: 98
                                    spacing: 6
                                    Icon { name: Ui.methodIcon(payRow.modelData.method); font.pixelSize: 11; color: Ui.faint() }
                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.methodLabel(payRow.modelData.method)
                                        color: Ui.muted()
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: 88
                                    spacing: 5
                                    Item { Layout.fillWidth: true }
                                    Icon {
                                        visible: payRow.modelData.applied
                                        name: "circle-check"
                                        font.pixelSize: 11
                                        color: theme.token("green")
                                    }
                                    Text {
                                        text: payRow.modelData.amount_label
                                        color: theme.foreground
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                    }
                                }
                                AppButton {
                                    icon: "trash"
                                    variant: "ghost"
                                    compact: true
                                    onClicked: page.askDelete(payRow.modelData)
                                }
                            }
                            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.alpha(theme.foreground, 0.05) }
                            HoverHandler { id: payHover }
                        }
                    }

                }
                ColumnLayout {
                    visible: page.rows.length === 0
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 20
                    width: Math.min(parent.width - 64, 320)
                    spacing: 10
                    Icon { Layout.alignment: Qt.AlignHCenter; name: "receipt"; font.pixelSize: 28; color: Ui.faint() }
                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: qsTr("No payments found"); color: theme.foreground; font.pixelSize: 16; font.weight: Font.DemiBold }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: page.query !== "" ? qsTr("Try a different search.") : qsTr("Record the first payment to see it here.")
                        color: Ui.muted()
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                    AppButton {
                        Layout.alignment: Qt.AlignHCenter
                        icon: "plus"
                        text: qsTr("Record payment")
                        variant: "primary"
                        onClicked: page.openNew()
                    }
                }
            }

            // Revenue side panel
            Rectangle {
                Layout.preferredWidth: 330
                Layout.fillHeight: true
                color: Ui.surface()
                border.width: 1
                border.color: Ui.border()
                radius: Math.min(theme.radius, 10)
                clip: true

                ScrollView {
                    id: revScroll
                    anchors.fill: parent
                    contentWidth: availableWidth
                    clip: true
                    ScrollBar.vertical: AppScrollBar {}
                    ColumnLayout {
                        width: revScroll.availableWidth
                        spacing: 12
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.topMargin: 18
                            spacing: 2
                            Text { text: qsTr("Revenue"); color: theme.foreground; font.pixelSize: 15; font.weight: Font.DemiBold }
                            Text { text: qsTr("Last 6 months"); color: Ui.faint(); font.pixelSize: 12 }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 150
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            RowLayout {
                                anchors.fill: parent
                                spacing: 10
                                Repeater {
                                    model: page.months
                                    delegate: Item {
                                        id: monthCol
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 4
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: page.compactMoney(monthCol.modelData.amount_cents || 0)
                                                color: monthCol.modelData.is_current ? theme.foreground : Ui.faint()
                                                font.pixelSize: 9
                                            }
                                            Item {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                Rectangle {
                                                    anchors.bottom: parent.bottom
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    width: Math.min(28, parent.width * 0.66)
                                                    height: Math.max(3, parent.height * (monthCol.modelData.fraction || 0))
                                                    radius: Math.min(theme.radius, 4)
                                                    color: monthCol.modelData.is_current ? theme.accent : theme.alpha(theme.accent, theme.light ? 0.35 : 0.3)
                                                }
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: monthCol.modelData.label || ""
                                                color: monthCol.modelData.is_current ? theme.foreground : Ui.muted()
                                                font.pixelSize: 10
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            spacing: 7
                            Repeater {
                                model: page.months
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.key
                                        color: modelData.is_current ? theme.foreground : Ui.muted()
                                        font.pixelSize: 12
                                        font.weight: modelData.is_current ? Font.Medium : Font.Normal
                                        font.family: "JetBrainsMono Nerd Font"
                                    }
                                    Text {
                                        text: modelData.amount_label
                                        color: modelData.is_current ? theme.foreground : Ui.muted()
                                        font.pixelSize: 12
                                        font.weight: modelData.is_current ? Font.Medium : Font.Normal
                                    }
                                }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.bottomMargin: 18
                            spacing: 9
                            Icon { Layout.alignment: Qt.AlignTop; Layout.topMargin: 1; name: "circle-info"; font.pixelSize: 12; color: Ui.faint() }
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Payments marked with a check renewed the membership. Deleting a payment only removes it from revenue.")
                                color: Ui.faint()
                                font.pixelSize: 11
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }
    }

    PaymentDialog {
        id: paymentDialog
        onSaved: page.reload()
    }

    ConfirmDialog {
        id: confirmDialog
        onConfirmed: {
            if (page.pendingDeleteId <= 0)
                return
            const r = backend.deletePayment(page.pendingDeleteId)
            if (!r.ok) {
                Ui.notify(r.error || qsTr("Could not delete the payment."), true)
            } else {
                Ui.notify(qsTr("Payment deleted."), false)
                page.pendingDeleteId = 0
                page.reload()
            }
        }
    }
}
