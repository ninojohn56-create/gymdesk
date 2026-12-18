import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"
import "../dialogs"

Item {
    id: page

    property string query: ""
    property string activeFilter: "all"
    property var membersList: []
    property var counts: ({ all: 0, active: 0, expiring: 0, expired: 0, frozen: 0, cancelled: 0 })
    property var filterItems: []
    property int selectedId: 0
    property var detail: ({})
    property string pendingAction: ""
    property int pendingId: 0
    property string pendingName: ""

    readonly property bool hasDetail: selectedId > 0 && detail && detail.id !== undefined
    readonly property int activeTotal: (counts.active || 0) + (counts.expiring || 0)

    function buildFilters() {
        filterItems = [
            { key: "all", label: qsTr("All"), count: counts.all || 0 },
            { key: "active", label: qsTr("Active"), count: counts.active || 0 },
            { key: "expiring", label: qsTr("Expiring"), count: counts.expiring || 0 },
            { key: "expired", label: qsTr("Expired"), count: counts.expired || 0 },
            { key: "frozen", label: qsTr("Frozen"), count: counts.frozen || 0 },
            { key: "cancelled", label: qsTr("Cancelled"), count: counts.cancelled || 0 }
        ]
    }

    function reload() {
        membersList = backend.members(query, activeFilter)
        const all = backend.members("", "all")
        const c = { all: all.length, active: 0, expiring: 0, expired: 0, frozen: 0, cancelled: 0 }
        for (let i = 0; i < all.length; ++i) {
            const s = all[i].status
            if (c[s] !== undefined)
                c[s] += 1
        }
        counts = c
        buildFilters()
        if (selectedId > 0) {
            const d = backend.member(selectedId)
            if (d && d.id !== undefined)
                detail = d
            else {
                selectedId = 0
                detail = ({})
            }
        } else {
            detail = ({})
        }
    }

    function selectMember(id) {
        selectedId = id
        const d = backend.member(id)
        detail = (d && d.id !== undefined) ? d : ({})
    }

    function setFilter(key) {
        activeFilter = key
        reload()
    }

    function clearFilters() {
        searchField.clear()
        query = ""
        activeFilter = "all"
        reload()
    }

    function focusSearch() {
        searchField.takeFocus()
    }

    function openNewMember() {
        memberDialog.openNew()
    }

    function exportCsv() {
        const path = backend.exportCsv("members")
        if (path.startsWith("/"))
            Ui.notify(qsTr("Members exported to %1").arg(path), false)
        else
            Ui.notify(path, true)
    }

    function askCancel() {
        pendingAction = "cancel"
        pendingId = detail.id
        pendingName = detail.name
        confirmDialog.openWith(qsTr("Cancel membership?"),
                               qsTr("Cancel %1's membership? They will no longer be able to check in. You can reactivate it later.").arg(detail.name),
                               qsTr("Cancel membership"), true, "ban")
    }

    function askDelete() {
        pendingAction = "delete"
        pendingId = detail.id
        pendingName = detail.name
        confirmDialog.openWith(qsTr("Delete member?"),
                               qsTr("Delete %1 permanently? Their attendance history and payments are removed too. This cannot be undone.").arg(detail.name),
                               qsTr("Delete member"), true, "trash")
    }

    function askFreeze() {
        pendingAction = "freeze"
        pendingId = detail.id
        pendingName = detail.name
        confirmDialog.openWith(qsTr("Freeze membership?"),
                               qsTr("Pause %1's membership? Its expiry date moves forward by however many days it stays frozen.").arg(detail.name),
                               qsTr("Freeze membership"), false, "snowflake")
    }

    function runAction(action, id) {
        const r = backend.setMembershipStatus(id, action)
        if (!r.ok) {
            Ui.notify(r.error || qsTr("Could not update the membership."), true)
            return
        }
        if (action === "freeze") Ui.notify(qsTr("Membership frozen."), false)
        else if (action === "unfreeze") Ui.notify(qsTr("Membership unfrozen."), false)
        else if (action === "cancel") Ui.notify(qsTr("Membership cancelled."), false)
        else if (action === "reactivate") Ui.notify(qsTr("Membership reactivated."), false)
        reload()
    }

    function checkInOut() {
        if (!hasDetail) return
        if (detail.in_gym)
            backend.checkOut(detail.open_attendance_id)
        else
            backend.checkInMember(detail.id)
    }

    function expirySub(m) {
        if (m.status === "expired")
            return qsTr("Expired")
        if (m.status === "cancelled")
            return ""
        const d = m.days_left
        if (d <= 0) return qsTr("Last day")
        if (d === 1) return qsTr("1 day left")
        return qsTr("%1 days left").arg(d)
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

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 28
        spacing: 16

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
                    text: qsTr("Members")
                    color: theme.foreground
                    font.pixelSize: 25
                    font.weight: Font.DemiBold
                }
                Text {
                    text: qsTr("%1 members  ·  %2 active  ·  %3 expiring soon").arg(counts.all || 0).arg(activeTotal).arg(counts.expiring || 0)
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
                icon: "user-plus"
                text: qsTr("New member")
                variant: "primary"
                onClicked: page.openNewMember()
            }
        }

        // Toolbar
        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            spacing: 10
            AppTextField {
                id: searchField
                Layout.fillWidth: true
                Layout.preferredWidth: 310
                Layout.minimumWidth: 140
                Layout.maximumWidth: 310
                placeholderText: qsTr("Search name, code, email or card")
                icon: "magnifying-glass"
                onTextChanged: {
                    if (page.query !== text) {
                        page.query = text
                        page.reload()
                    }
                }
            }
            Repeater {
                model: page.filterItems
                delegate: AppButton {
                    id: chip
                    required property var modelData
                    text: chip.modelData.label + "  " + chip.modelData.count
                    variant: "chip"
                    selected: page.activeFilter === chip.modelData.key
                    compact: true
                    onClicked: page.setFilter(chip.modelData.key)
                }
            }
            Item { Layout.fillWidth: true }
            Text {
                text: qsTr("%1 shown").arg(page.membersList.length)
                color: Ui.faint()
                font.pixelSize: 12
            }
        }

        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.maximumHeight: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 16

            // List panel
            Rectangle {
                id: listPanel
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: Ui.surface()
                border.width: 1
                border.color: Ui.border()
                radius: Math.min(theme.radius, 10)
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    // Table head
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        color: theme.alpha(theme.foreground, 0.03)
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 14
                            spacing: 8
                            Text { Layout.fillWidth: true; text: qsTr("Member"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Text { visible: listPanel.width > 560; Layout.preferredWidth: 94; text: qsTr("Plan"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Text { Layout.preferredWidth: 110; text: qsTr("Status"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Text { Layout.preferredWidth: 108; text: qsTr("Expires"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                            Item { width: 14 }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                    ListView {
                        id: memberList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: page.membersList
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: AppScrollBar {}
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            width: memberList.width
                            height: 64
                            readonly property bool isSelected: page.selectedId === modelData.id
                            color: isSelected ? theme.alpha(theme.accent, 0.12)
                                              : rowHover.hovered ? theme.alpha(theme.foreground, 0.04) : "transparent"

                            Rectangle {
                                visible: row.isSelected
                                width: 3
                                height: parent.height
                                color: theme.accent
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 18
                                anchors.rightMargin: 12
                                spacing: 8
                                RowLayout {
                                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Avatar { initials: row.modelData.initials; token: row.modelData.avatar; size: 34 }
                                    ColumnLayout {
                                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            Layout.fillWidth: true
                                            text: row.modelData.name
                                            color: theme.foreground
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: row.modelData.code + (row.modelData.in_gym ? qsTr("  ·  In the gym") : "")
                                            color: row.modelData.in_gym ? theme.token("green") : Ui.faint()
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: false
                                    visible: listPanel.width > 560
                                    Layout.preferredWidth: 94
                                    spacing: 6
                                    Rectangle { width: 6; height: 6; radius: 3; color: Ui.token(row.modelData.plan_color) }
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.plan_name
                                        color: Ui.muted()
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }
                                Item {
                                    Layout.preferredWidth: 110
                                    Layout.preferredHeight: 28
                                    StatusPill {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        status: row.modelData.status
                                        size: 11
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: 108
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.expires_label
                                        color: theme.foreground
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: page.expirySub(row.modelData)
                                        color: row.modelData.status === "expired" ? theme.token("red")
                                             : row.modelData.days_left <= 2 && row.modelData.status !== "cancelled" ? theme.token("yellow")
                                             : Ui.faint()
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }
                                Icon { name: "chevron-right"; font.pixelSize: 10; color: row.isSelected ? theme.accent : Ui.faint() }
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: 1
                                color: theme.alpha(theme.foreground, 0.05)
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: page.selectMember(row.modelData.id)
                            }
                            HoverHandler { id: rowHover }
                        }
                    }

                }
                // Empty state
                ColumnLayout {
                    visible: page.membersList.length === 0
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 18
                    width: Math.min(parent.width - 64, 340)
                    spacing: 10
                    Icon {
                        Layout.alignment: Qt.AlignHCenter
                        name: "users"
                        font.pixelSize: 30
                        color: Ui.faint()
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("No members found")
                        color: theme.foreground
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Try a different search or filter.")
                        color: Ui.muted()
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                    AppButton {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Clear filters")
                        onClicked: page.clearFilters()
                    }
                }
            }

            // Detail panel
            Rectangle {
                Layout.preferredWidth: Math.min(360, Math.max(310, page.width * 0.37))
                Layout.fillHeight: true
                color: Ui.surface()
                border.width: 1
                border.color: Ui.border()
                radius: Math.min(theme.radius, 10)
                clip: true

                ScrollView {
                    id: detailScroll
                    visible: page.hasDetail
                    anchors.fill: parent
                    contentWidth: availableWidth
                    clip: true
                    ScrollBar.vertical: AppScrollBar {}

                    ColumnLayout {
                        width: detailScroll.availableWidth
                        spacing: 0

                        // Identity
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.topMargin: 18
                            Layout.bottomMargin: 14
                            spacing: 10
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 12
                                Avatar {
                                    initials: page.detail.initials || ""
                                    token: page.detail.avatar || "accent"
                                    size: 50
                                }
                                ColumnLayout {
                                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: page.detail.name || ""
                                        color: theme.foreground
                                        font.pixelSize: 18
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: (page.detail.code || "") + "  ·  " + qsTr("since %1").arg(page.detail.since_label || "")
                                        color: Ui.faint()
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }
                                StatusPill {
                                    status: page.detail.status || "active"
                                    size: 11
                                }
                            }
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 8
                                Rectangle { width: 7; height: 7; radius: 4; color: Ui.token(page.detail.plan_color || "accent") }
                                Text {
                                    text: page.detail.plan_name || ""
                                    color: theme.foreground
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: page.detail.expires_on ? qsTr("Until %1").arg(page.detail.expires_label || "") : ""
                                    color: Ui.muted()
                                    font.pixelSize: 12
                                }
                            }
                            // Period progress
                            ColumnLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 4
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 4
                                    radius: 2
                                    color: Ui.track()
                                    Rectangle {
                                        width: parent.width * Math.max(0, Math.min(1, page.detail.progress || 0))
                                        height: parent.height
                                        radius: 2
                                        color: Ui.statusColor(page.detail.status || "active")
                                    }
                                }
                                RowLayout {
                                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                                    Layout.fillWidth: true
                                    Text {
                                        text: page.detail.period_start_label || ""
                                        color: Ui.faint()
                                        font.pixelSize: 10
                                    }
                                    Item { Layout.fillWidth: true }
                                        Text {
                                        text: page.detail.has_expiry ? page.detail.expires_label || "" : ""
                                        color: Ui.faint()
                                        font.pixelSize: 10
                                    }
                                }
                            }
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 8
                                visible: page.detail.in_gym === true
                                Rectangle {
                                    implicitWidth: gymSince.implicitWidth + 16
                                    implicitHeight: 24
                                    radius: 12
                                    color: theme.alpha(theme.token("green"), 0.15)
                                    Text {
                                        id: gymSince
                                        anchors.centerIn: parent
                                        text: qsTr("In the gym for %1").arg(page.detail.in_gym_since_label || "")
                                        color: theme.token("green")
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                        // Quick actions
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.topMargin: 14
                            Layout.bottomMargin: 14
                            spacing: 8
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 8
                                AppButton {
                                    Layout.fillWidth: true
                                    icon: page.detail.in_gym ? "arrow-right-from-bracket" : "arrow-right-to-bracket"
                                    text: page.detail.in_gym ? qsTr("Check out") : qsTr("Check in")
                                    variant: page.detail.in_gym ? "secondary" : "primary"
                                    onClicked: page.checkInOut()
                                }
                                AppButton {
                                    Layout.fillWidth: true
                                    icon: "rotate-right"
                                    text: qsTr("Renew")
                                    onClicked: Ui.requestRenew(page.detail.id)
                                }
                            }
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 8
                                AppButton {
                                    Layout.fillWidth: true
                                    icon: "pen"
                                    text: qsTr("Edit")
                                    compact: true
                                    onClicked: memberDialog.openEdit(page.detail.id)
                                }
                                AppButton {
                                    Layout.fillWidth: true
                                    icon: page.detail.status === "frozen" ? "bolt" : "snowflake"
                                    text: page.detail.status === "frozen" ? qsTr("Unfreeze") : qsTr("Freeze")
                                    compact: true
                                    enabled: page.detail.status === "frozen" || page.detail.status === "active" || page.detail.status === "expiring"
                                    onClicked: page.detail.status === "frozen" ? page.runAction("unfreeze", page.detail.id) : page.askFreeze()
                                }
                            }
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 8
                                AppButton {
                                    Layout.fillWidth: true
                                    icon: "rotate-right"
                                    text: qsTr("Reactivate")
                                    compact: true
                                    visible: page.detail.status === "cancelled"
                                    onClicked: page.runAction("reactivate", page.detail.id)
                                }
                                AppButton {
                                    Layout.fillWidth: true
                                    icon: "ban"
                                    text: qsTr("Cancel plan")
                                    compact: true
                                    variant: "danger"
                                    visible: page.detail.status !== "cancelled"
                                    onClicked: page.askCancel()
                                }
                                AppButton {
                                    Layout.fillWidth: true
                                    icon: "trash"
                                    text: qsTr("Delete")
                                    compact: true
                                    variant: "danger"
                                    onClicked: page.askDelete()
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                        // Stats
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.topMargin: 14
                            Layout.bottomMargin: 12
                            spacing: 8
                            Repeater {
                                model: [
                                    { label: qsTr("Visits left"), key: "visits" },
                                    { label: qsTr("Visits this month"), key: "month" },
                                    { label: qsTr("Total visits"), key: "total" },
                                    { label: qsTr("Total paid"), key: "paid" },
                                    { label: qsTr("Last visit"), key: "last" }
                                ]
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text { text: modelData.label; color: Ui.muted(); font.pixelSize: 12 }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: {
                                            const d = page.detail
                                            switch (modelData.key) {
                                            case "visits": return d.unlimited ? qsTr("Unlimited") : qsTr("%1 of %2").arg(d.visits_left).arg(d.visit_limit)
                                            case "month": return String(d.visits_this_month !== undefined ? d.visits_this_month : 0)
                                            case "total": return String(d.total_visits !== undefined ? d.total_visits : 0)
                                            case "paid": return d.total_paid_label || ""
                                            case "last": return d.last_visit_label || qsTr("Never")
                                            }
                                            return ""
                                        }
                                        color: Ui.faint()
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                        Layout.maximumWidth: 210
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                        // Contact details
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.topMargin: 14
                            Layout.bottomMargin: 10
                            spacing: 8
                            Text { text: qsTr("Contact & notes"); color: theme.foreground; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Repeater {
                                model: {
                                    const d = page.detail
                                    const rows = []
                                    if (d.email) rows.push({ icon: "envelope", value: d.email })
                                    if (d.phone) rows.push({ icon: "phone", value: d.phone })
                                    if (d.address) rows.push({ icon: "location-dot", value: d.address })
                                    if (d.birth_date) rows.push({ icon: "cake-candles", value: d.birth_date })
                                    if (d.emergency_name || d.emergency_phone)
                                        rows.push({ icon: "heart-pulse", value: (d.emergency_name || "") + (d.emergency_phone ? "  ·  " + d.emergency_phone : "") })
                                    if (d.card_uid) rows.push({ icon: "id-card", value: d.card_uid, mono: true })
                                    return rows
                                }
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Icon {
                                        Layout.alignment: Qt.AlignTop
                                        Layout.topMargin: 2
                                        name: modelData.icon
                                        font.pixelSize: 11
                                        color: Ui.faint()
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.value
                                        color: Ui.muted()
                                        font.pixelSize: 12
                                        font.family: modelData.mono ? "JetBrainsMono Nerd Font" : Qt.application.font.family
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: !page.detail.email && !page.detail.phone && !page.detail.address && !page.detail.card_uid
                                text: qsTr("No contact details on file.")
                                color: Ui.faint()
                                font.pixelSize: 12
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                visible: (page.detail.notes || "").length > 0
                                implicitHeight: notesText.implicitHeight + 18
                                color: theme.alpha(theme.token("yellow"), 0.08)
                                border.width: 1
                                border.color: theme.alpha(theme.token("yellow"), 0.2)
                                radius: Math.min(theme.radius, 8)
                                Text {
                                    id: notesText
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 9
                                    text: page.detail.notes || ""
                                    color: theme.foreground
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                        // Recent visits
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.topMargin: 14
                            Layout.bottomMargin: 8
                            spacing: 6
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                Text { text: qsTr("Recent visits"); color: theme.foreground; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: qsTr("View all")
                                    color: theme.accent
                                    font.pixelSize: 11
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Ui.requestPage(5) }
                                }
                            }
                            Repeater {
                                model: page.detail.recent_visits || []
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text { text: modelData.date_label; color: Ui.muted(); font.pixelSize: 12; Layout.fillWidth: true; elide: Text.ElideRight }
                                    Text {
                                        text: modelData.open ? qsTr("In the gym") : (modelData.time_in_label + " – " + modelData.time_out_label)
                                        color: modelData.open ? theme.token("green") : Ui.faint()
                                        font.pixelSize: 11
                                    }
                                    Text {
                                        text: modelData.open ? "" : modelData.duration_label
                                        color: Ui.faint()
                                        font.pixelSize: 11
                                        Layout.preferredWidth: 58
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }
                            }
                            Text {
                                visible: (page.detail.recent_visits || []).length === 0
                                text: qsTr("No visits yet.")
                                color: Ui.faint()
                                font.pixelSize: 12
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                        // Recent payments
                        ColumnLayout {
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 18
                            Layout.topMargin: 14
                            Layout.bottomMargin: 20
                            spacing: 6
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                Text { text: qsTr("Recent payments"); color: theme.foreground; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: qsTr("View all")
                                    color: theme.accent
                                    font.pixelSize: 11
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Ui.requestPage(4) }
                                }
                            }
                            Repeater {
                                model: page.detail.recent_payments || []
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    ColumnLayout {
                                        Layout.maximumWidth: Number.POSITIVE_INFINITY
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text { text: modelData.plan_name !== "" ? modelData.plan_name : (modelData.note !== "" ? modelData.note : qsTr("Payment")); color: Ui.muted(); font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                                        Text { text: modelData.date_label; color: Ui.faint(); font.pixelSize: 11 }
                                    }
                                    Text {
                                        text: modelData.amount_label
                                        color: theme.foreground
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                }
                            }
                            Text {
                                visible: (page.detail.recent_payments || []).length === 0
                                text: qsTr("No payments yet.")
                                color: Ui.faint()
                                font.pixelSize: 12
                            }
                        }
                    }
                }

                // Empty detail state
                ColumnLayout {
                    visible: !page.hasDetail
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 64, 280)
                    spacing: 10
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 56
                        height: 56
                        radius: 28
                        color: theme.alpha(theme.accent, 0.12)
                        Icon {
                            anchors.centerIn: parent
                            name: "user"
                            font.pixelSize: 22
                            color: theme.accent
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("No member selected")
                        color: theme.foreground
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Choose a member from the list to see their membership, visits and payments.")
                        color: Ui.muted()
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    MemberDialog {
        id: memberDialog
        onSaved: function(id) {
            page.selectedId = id
            page.reload()
            page.selectMember(id)
        }
    }

    ConfirmDialog {
        id: confirmDialog
        onConfirmed: {
            if (page.pendingAction === "cancel") {
                page.runAction("cancel", page.pendingId)
            } else if (page.pendingAction === "freeze") {
                page.runAction("freeze", page.pendingId)
            } else if (page.pendingAction === "delete") {
                const r = backend.deleteMember(page.pendingId)
                if (!r.ok) {
                    Ui.notify(r.error || qsTr("Could not delete the member."), true)
                    return
                }
                if (page.selectedId === page.pendingId) {
                    page.selectedId = 0
                    page.detail = ({})
                }
                Ui.notify(qsTr("%1 deleted.").arg(page.pendingName), false)
                page.reload()
            }
            page.pendingAction = ""
        }
    }
}
