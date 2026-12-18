import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

Item {
    id: page

    property var ov: ({})
    property var week: []
    property var expiring: []
    property var planList: []
    property var activity: []

    function reload() {
        ov = backend.overview()
        week = backend.weeklyCheckins()
        expiring = backend.expiringSoon(6)
        planList = backend.plans(false)
        activity = backend.recentActivity(6)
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

    component StatCard: Rectangle {
        id: card
        property string title: ""
        property string value: ""
        property string caption: ""
        property string icon: "circle"
        property color tint: theme.accent
        implicitHeight: 112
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
                Text {
                    Layout.fillWidth: true
                    text: card.title
                    color: Ui.muted()
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                Rectangle {
                    width: 28
                    height: 28
                    radius: 14
                    color: theme.alpha(card.tint, 0.16)
                    Icon {
                        anchors.centerIn: parent
                        name: card.icon
                        font.pixelSize: 12
                        color: card.tint
                    }
                }
            }
            Text {
                text: card.value
                color: theme.foreground
                font.pixelSize: 25
                font.weight: Font.DemiBold
            }
            Item { Layout.fillHeight: true }
            Text {
                Layout.fillWidth: true
                text: card.caption
                color: Ui.faint()
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 28
        spacing: 18

        // Header
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            spacing: 16
            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: qsTr("Overview")
                    color: theme.foreground
                    font.pixelSize: 25
                    font.weight: Font.DemiBold
                }
                Text {
                    text: (page.ov.today_long || "") + "  ·  " + backend.gymName
                    color: Ui.muted()
                    font.pixelSize: 13
                }
            }
            AppButton {
                icon: "credit-card"
                text: qsTr("Record payment")
                onClicked: Ui.requestNewPayment()
            }
            AppButton {
                icon: "user-plus"
                text: qsTr("New member")
                variant: "primary"
                onClicked: Ui.requestNewMember()
            }
        }

        // KPIs
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            spacing: 14
            StatCard {
                Layout.fillWidth: true
                title: qsTr("Active members")
                value: String(page.ov.active_members !== undefined ? page.ov.active_members : 0)
                caption: qsTr("%1 expiring soon  ·  %2 frozen").arg(page.ov.expiring_count || 0).arg(page.ov.frozen_count || 0)
                icon: "users"
                tint: theme.token("blue")
            }
            StatCard {
                Layout.fillWidth: true
                title: qsTr("Check-ins today")
                value: String(page.ov.checkins_today !== undefined ? page.ov.checkins_today : 0)
                caption: {
                    const d = page.ov.checkin_delta || 0
                    if (d > 0) return qsTr("+%1 vs yesterday").arg(d)
                    if (d < 0) return qsTr("%1 vs yesterday").arg(d)
                    return qsTr("Same as yesterday")
                }
                icon: "bolt"
                tint: theme.accent
            }
            StatCard {
                Layout.fillWidth: true
                title: qsTr("In the gym now")
                value: String(page.ov.in_gym !== undefined ? page.ov.in_gym : 0)
                caption: qsTr("%1 unique members today").arg(page.ov.unique_today || 0)
                icon: "person-running"
                tint: theme.token("green")
            }
            StatCard {
                Layout.fillWidth: true
                title: qsTr("Revenue this month")
                value: page.ov.revenue_month_label || backend.money(0)
                caption: {
                    if ((page.ov.revenue_last_month_cents || 0) > 0)
                        return qsTr("%1% vs last month").arg(page.ov.revenue_delta_percent || 0)
                    return qsTr("%1 payments this month").arg(page.ov.payments_month_count || 0)
                }
                icon: "wallet"
                tint: theme.token("yellow")
            }
        }

        // Body
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.maximumHeight: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 18

            ColumnLayout {
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                Layout.maximumHeight: Number.POSITIVE_INFINITY
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 18

                // Weekly check-ins chart
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 232
                    color: Ui.surface()
                    border.width: 1
                    border.color: Ui.border()
                    radius: Math.min(theme.radius, 10)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: qsTr("Check-in activity")
                                color: theme.foreground
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: qsTr("Last 7 days")
                                color: Ui.faint()
                                font.pixelSize: 12
                            }
                        }
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.maximumHeight: Number.POSITIVE_INFINITY
                            id: bars
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 12
                            Repeater {
                                model: page.week
                                delegate: Item {
                                    id: dayColumn
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    ColumnLayout {
                                        anchors.fill: parent
                                        spacing: 5
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: String(dayColumn.modelData.count)
                                            color: dayColumn.modelData.is_today ? theme.accent : Ui.muted()
                                            font.pixelSize: 11
                                            font.weight: dayColumn.modelData.is_today ? Font.DemiBold : Font.Normal
                                        }
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            Rectangle {
                                                anchors.bottom: parent.bottom
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: Math.min(38, parent.width * 0.62)
                                                height: Math.max(4, parent.height * (dayColumn.modelData.fraction || 0))
                                                radius: Math.min(theme.radius, 5)
                                                color: dayColumn.modelData.is_today ? theme.accent : theme.alpha(theme.accent, theme.light ? 0.38 : 0.34)
                                            }
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: String(dayColumn.modelData.label)
                                            color: dayColumn.modelData.is_today ? theme.foreground : Ui.muted()
                                            font.pixelSize: 12
                                            font.weight: dayColumn.modelData.is_today ? Font.DemiBold : Font.Normal
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: String(dayColumn.modelData.short_date)
                                            color: Ui.faint()
                                            font.pixelSize: 10
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Expiring soon
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: Ui.surface()
                    border.width: 1
                    border.color: Ui.border()
                    radius: Math.min(theme.radius, 10)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 8
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            spacing: 8
                            Icon { name: "clock"; font.pixelSize: 13; color: theme.token("yellow") }
                            Text {
                                text: qsTr("Expiring soon")
                                color: theme.foreground
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: page.expiring.length > 0 ? "(" + page.expiring.length + ")" : ""
                                color: Ui.faint()
                                font.pixelSize: 12
                            }
                            Item { Layout.fillWidth: true }
                            AppButton {
                                text: qsTr("View all")
                                variant: "ghost"
                                compact: true
                                onClicked: Ui.requestMemberFilter("expiring")
                            }
                        }
                        ListView {
                            id: expiringList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 2
                            model: page.expiring
                            interactive: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: AppScrollBar {}
                            delegate: Rectangle {
                                required property var modelData
                                width: expiringList.width
                                height: 54
                                radius: Math.min(theme.radius, 6)
                                color: rowHover.hovered ? theme.alpha(theme.foreground, 0.045) : "transparent"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: 10
                                    spacing: 11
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
                                            text: modelData.plan_name + "  ·  " + modelData.expires_label
                                            color: Ui.muted()
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Text {
                                        text: {
                                            const d = modelData.days_left
                                            if (d <= 0) return qsTr("Today")
                                            if (d === 1) return qsTr("Tomorrow")
                                            return qsTr("%1 days").arg(d)
                                        }
                                        color: modelData.days_left <= 2 ? theme.token("red") : theme.token("yellow")
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                    AppButton {
                                        text: qsTr("Renew")
                                        compact: true
                                        onClicked: Ui.requestRenew(modelData.id)
                                    }
                                }
                                HoverHandler { id: rowHover }
                            }
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 16
                        visible: page.expiring.length === 0
                        text: qsTr("No memberships are expiring soon.")
                        color: Ui.muted()
                        font.pixelSize: 13
                    }
                }
            }

            // Right column
            ColumnLayout {
                Layout.fillWidth: false
                Layout.maximumHeight: Number.POSITIVE_INFINITY
                Layout.preferredWidth: 350
                Layout.fillHeight: true
                spacing: 18

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 236
                    color: Ui.surface()
                    border.width: 1
                    border.color: Ui.border()
                    radius: Math.min(theme.radius, 10)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("Plan mix")
                                color: theme.foreground
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            AppButton {
                                icon: "plus"
                                compact: true
                                variant: "ghost"
                                onClicked: Ui.requestPage(3)
                            }
                        }
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 2
                            model: page.planList
                            interactive: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            delegate: RowLayout {
                                required property var modelData
                                width: ListView.view.width
                                height: 32
                                spacing: 10
                                Rectangle {
                                    width: 8
                                    height: 8
                                    radius: 4
                                    color: Ui.token(modelData.color)
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    color: theme.foreground
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: String(modelData.active_count)
                                    color: Ui.muted()
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                                Text {
                                    text: qsTr("active")
                                    color: Ui.faint()
                                    font.pixelSize: 11
                                    Layout.preferredWidth: 34
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: Ui.surface()
                    border.width: 1
                    border.color: Ui.border()
                    radius: Math.min(theme.radius, 10)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 8
                        RowLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("Recent activity")
                                color: theme.foreground
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            AppButton {
                                text: qsTr("Attendance")
                                variant: "ghost"
                                compact: true
                                onClicked: Ui.requestPage(5)
                            }
                        }
                        ListView {
                            id: activityList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 2
                            model: page.activity
                            interactive: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: AppScrollBar {}
                            delegate: Rectangle {
                                required property var modelData
                                width: activityList.width
                                height: 46
                                radius: Math.min(theme.radius, 6)
                                color: actHover.hovered ? theme.alpha(theme.foreground, 0.045) : "transparent"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 2
                                    anchors.rightMargin: 8
                                    spacing: 10
                                    Avatar { initials: modelData.initials; token: modelData.avatar; size: 30 }
                                    ColumnLayout {
                                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.member_name
                                            color: theme.foreground
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.time_in_label + "  ·  " + (modelData.date_label || "")
                                            color: Ui.faint()
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Rectangle {
                                        visible: modelData.open
                                        implicitWidth: openRow.implicitWidth + 14
                                        implicitHeight: 20
                                        radius: 10
                                        color: theme.alpha(theme.token("green"), 0.16)
                                        Row {
                                            id: openRow
                                            anchors.centerIn: parent
                                            spacing: 4
                                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 5; height: 5; radius: 3; color: theme.token("green") }
                                            Text {
                                                text: qsTr("In gym")
                                                color: theme.token("green")
                                                font.pixelSize: 11
                                                font.weight: Font.Medium
                                            }
                                        }
                                    }
                                    Icon {
                                        visible: !modelData.open
                                        name: "check"
                                        font.pixelSize: 10
                                        color: Ui.faint()
                                    }
                                }
                                HoverHandler { id: actHover }
                            }
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 10
                        visible: page.activity.length === 0
                        text: qsTr("No activity yet.")
                        color: Ui.muted()
                        font.pixelSize: 13
                    }
                }
            }
        }
    }
}
