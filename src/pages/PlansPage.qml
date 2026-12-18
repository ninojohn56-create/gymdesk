import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"
import "../dialogs"

Item {
    id: page

    property var allPlans: []
    property var planList: []
    property bool showArchived: false
    property int activeCount: 0
    property int archivedCount: 0

    function reload() {
        allPlans = backend.plans(true)
        let active = 0, archived = 0
        const shown = []
        for (let i = 0; i < allPlans.length; ++i) {
            if (allPlans[i].active) active += 1
            else archived += 1
            if (allPlans[i].active || showArchived)
                shown.push(allPlans[i])
        }
        activeCount = active
        archivedCount = archived
        planList = shown
    }

    function daysLabel(days) {
        return days === 1 ? qsTr("1 day") : qsTr("%1 days").arg(days)
    }

    function visitsLabel(limit) {
        if (limit === 0) return qsTr("Unlimited visits")
        return limit === 1 ? qsTr("1 visit") : qsTr("%1 visits").arg(limit)
    }

    function toggleArchive(plan) {
        const archive = plan.active
        const r = backend.setPlanArchived(plan.id, archive)
        if (!r.ok) {
            Ui.notify(r.error || qsTr("Could not update the plan."), true)
            return
        }
        Ui.notify(archive ? qsTr("%1 archived.").arg(plan.name) : qsTr("%1 is active again.").arg(plan.name), false)
        reload()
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

    component PlanCard: Rectangle {
        id: card
        property var plan: ({})
        signal editRequested()
        signal archiveRequested()
        readonly property color tint: Ui.token(plan.color || "accent")
        opacity: plan.active ? 1 : 0.68
        color: Ui.surface()
        border.width: 1
        border.color: cardHover.hovered && plan.active ? theme.alpha(theme.accent, 0.4) : Ui.border()
        radius: Math.min(theme.radius, 10)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 10

            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 12
                Rectangle {
                    width: 38
                    height: 38
                    radius: Math.min(theme.radius, 9)
                    color: theme.alpha(card.tint, 0.16)
                    Icon {
                        anchors.centerIn: parent
                        name: "id-card"
                        font.pixelSize: 16
                        color: card.tint
                    }
                }
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        Layout.fillWidth: true
                        text: card.plan.name || ""
                        color: theme.foreground
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: card.plan.active ? qsTr("Active plan") : qsTr("Archived")
                        color: card.plan.active ? Ui.faint() : Ui.muted()
                        font.pixelSize: 11
                    }
                }
                Rectangle {
                    visible: !card.plan.active
                    implicitWidth: archivedText.implicitWidth + 16
                    implicitHeight: 22
                    radius: 11
                    color: theme.alpha(theme.foreground, 0.08)
                    Text {
                        id: archivedText
                        anchors.centerIn: parent
                        text: qsTr("Archived")
                        color: Ui.muted()
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                text: (card.plan.description || "").length > 0 ? card.plan.description : qsTr("No description.")
                color: (card.plan.description || "").length > 0 ? Ui.muted() : Ui.faint()
                font.pixelSize: 12
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                verticalAlignment: Text.AlignTop
            }

            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: card.plan.price_label || ""
                    color: theme.foreground
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 4
                    text: qsTr("/ %1").arg(page.daysLabel(card.plan.duration_days || 0))
                    color: Ui.muted()
                    font.pixelSize: 12
                }
                Item { Layout.fillWidth: true }
                Text {
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 4
                    text: page.visitsLabel(card.plan.visit_limit || 0)
                    color: Ui.faint()
                    font.pixelSize: 11
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: theme.alpha(theme.foreground, 0.06) }

            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 8
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 0
                    Text { text: String(card.plan.active_count || 0); color: theme.foreground; font.pixelSize: 14; font.weight: Font.Medium }
                    Text { text: qsTr("Active members"); color: Ui.faint(); font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                }
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 0
                    Text { text: String(card.plan.member_count || 0); color: theme.foreground; font.pixelSize: 14; font.weight: Font.Medium }
                    Text { text: qsTr("Total members"); color: Ui.faint(); font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                }
                ColumnLayout {
                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                    Layout.fillWidth: true
                    spacing: 0
                    Text { text: card.plan.month_revenue_label || ""; color: theme.foreground; font.pixelSize: 14; font.weight: Font.Medium }
                    Text { text: qsTr("Revenue this month"); color: Ui.faint(); font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                }
            }

            Item { Layout.fillHeight: true }

            RowLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 8
                AppButton {
                    Layout.fillWidth: true
                    icon: "pen"
                    text: qsTr("Edit plan")
                    compact: true
                    onClicked: card.editRequested()
                }
                AppButton {
                    Layout.fillWidth: true
                    icon: card.plan.active ? "ban" : "rotate-left"
                    text: card.plan.active ? qsTr("Archive") : qsTr("Unarchive")
                    compact: true
                    variant: card.plan.active ? "ghost" : "success"
                    onClicked: card.archiveRequested()
                }
            }
        }
        HoverHandler { id: cardHover }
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
                    text: qsTr("Plans")
                    color: theme.foreground
                    font.pixelSize: 25
                    font.weight: Font.DemiBold
                }
                Text {
                    text: qsTr("%1 active plans  ·  %2 archived").arg(page.activeCount).arg(page.archivedCount)
                    color: Ui.muted()
                    font.pixelSize: 13
                }
            }
            AppButton {
                icon: "eye"
                text: qsTr("Show archived")
                variant: "chip"
                selected: page.showArchived
                compact: false
                onClicked: {
                    page.showArchived = !page.showArchived
                    page.reload()
                }
            }
            AppButton {
                icon: "plus"
                text: qsTr("New plan")
                variant: "primary"
                onClicked: planDialog.openNew()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 40
            color: theme.alpha(theme.token("blue"), 0.09)
            border.width: 1
            border.color: theme.alpha(theme.token("blue"), 0.2)
            radius: Math.min(theme.radius, 8)
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 10
                Icon { name: "info"; font.pixelSize: 12; color: theme.token("blue") }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Changing a plan only affects future renewals. Existing members keep the dates they already have.")
                    color: Ui.muted()
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }

        ScrollView {
            id: scroll
            visible: page.planList.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            ScrollBar.vertical: AppScrollBar {}

            GridLayout {
                width: scroll.availableWidth
                columns: scroll.availableWidth >= 950 ? 3 : 2
                columnSpacing: 16
                rowSpacing: 16
                Repeater {
                    model: page.planList
                    delegate: PlanCard {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 282
                        plan: modelData
                        onEditRequested: planDialog.openEdit(modelData.id)
                        onArchiveRequested: page.toggleArchive(modelData)
                    }
                }
            }
        }

        ColumnLayout {
            Layout.maximumHeight: Number.POSITIVE_INFINITY
            visible: page.planList.length === 0
            Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
            Layout.fillHeight: true
            spacing: 10
            Icon { Layout.alignment: Qt.AlignHCenter; name: "id-card"; font.pixelSize: 28; color: Ui.faint() }
            Text { text: qsTr("No plans yet"); color: theme.foreground; font.pixelSize: 16; font.weight: Font.DemiBold }
            Text { text: qsTr("Create a plan to start signing up members."); color: Ui.muted(); font.pixelSize: 13 }
            AppButton {
                Layout.alignment: Qt.AlignHCenter
                icon: "plus"
                text: qsTr("New plan")
                variant: "primary"
                onClicked: planDialog.openNew()
            }
        }
    }

    PlanDialog {
        id: planDialog
        onSaved: page.reload()
    }
}
