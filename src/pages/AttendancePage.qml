import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

Item {
    id: page

    property string fromDate: ""
    property string toDate: ""
    property string query: ""
    property string rangeKey: "7"
    property var rangeItems: []
    property var rows: []
    property var summary: ({})
    property int pendingDeleteId: 0
    property string pendingDeleteName: ""

    function pad2(n) { return n < 10 ? "0" + n : String(n) }

    function addDaysIso(iso, delta) {
        const p = iso.split("-")
        const d = new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]))
        d.setDate(d.getDate() + delta)
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
    }

    function validIso(text) {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(text))
            return false
        const p = text.split("-")
        const d = new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]))
        return d.getFullYear() === Number(p[0]) && d.getMonth() === Number(p[1]) - 1 && d.getDate() === Number(p[2])
    }

    function buildRanges() {
        rangeItems = [
            { key: "today", label: qsTr("Today") },
            { key: "7", label: qsTr("7 days") },
            { key: "30", label: qsTr("30 days") },
            { key: "all", label: qsTr("All") }
        ]
    }

    function setRange(key) {
        rangeKey = key
        const today = backend.todayIso()
        if (key === "today") {
            fromDate = today
            toDate = today
        } else if (key === "7") {
            fromDate = addDaysIso(today, -6)
            toDate = today
        } else if (key === "30") {
            fromDate = addDaysIso(today, -29)
            toDate = today
        } else {
            fromDate = ""
            toDate = ""
        }
        fromField.text = fromDate
        toField.text = toDate
        reload()
    }

    function applyDates() {
        const f = fromField.text.trim()
        const t = toField.text.trim()
        if ((f !== "" && !validIso(f)) || (t !== "" && !validIso(t))) {
            Ui.notify(qsTr("Enter dates as YYYY-MM-DD."), true)
            fromField.text = fromDate
            toField.text = toDate
            return
        }
        fromDate = f
        toDate = t
        rangeKey = "custom"
        reload()
    }

    function clearFilters() {
        searchField.clear()
        query = ""
        setRange("all")
    }

    function reload() {
        rows = backend.attendance(fromDate, toDate, query)
        summary = backend.attendanceSummary()
        buildRanges()
    }

    function askDelete(row) {
        pendingDeleteId = row.id
        pendingDeleteName = row.member_name
        confirmDialog.openWith(qsTr("Delete visit?"),
                               qsTr("Delete this visit for %1? If it used one of a limited plan's visits, the visit is added back.").arg(row.member_name),
                               qsTr("Delete visit"), true, "trash")
    }

    function exportCsv() {
        const path = backend.exportCsv("attendance")
        if (path.startsWith("/"))
            Ui.notify(qsTr("Attendance exported to %1").arg(path), false)
        else
            Ui.notify(path, true)
    }

    Component.onCompleted: {
        buildRanges()
        setRange("7")
    }
    Connections {
        target: backend
        function onDataChanged() { page.reload() }
    }
    Connections {
        target: translator
        function onChanged() { page.reload() }
    }

    component MiniStat: Rectangle {
        id: card
        property string title: ""
        property string value: ""
        property string caption: ""
        property string icon: "clock"
        property color tint: theme.accent
        Layout.fillWidth: true
        implicitHeight: 98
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
                    text: qsTr("Attendance")
                    color: theme.foreground
                    font.pixelSize: 25
                    font.weight: Font.DemiBold
                }
                Text {
                    text: qsTr("%1 check-ins today  ·  %2 in the gym now").arg(page.summary.today || 0).arg(page.summary.in_gym || 0)
                    color: Ui.muted()
                    font.pixelSize: 13
                }
            }
            AppButton {
                icon: "download"
                text: qsTr("Export CSV")
                onClicked: page.exportCsv()
            }
        }

        RowLayout {
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.fillWidth: true
            spacing: 14
            MiniStat {
                title: qsTr("Today")
                value: String(page.summary.today || 0)
                caption: qsTr("Check-ins today")
                icon: "bolt"
                tint: theme.accent
            }
            MiniStat {
                title: qsTr("Last 7 days")
                value: String(page.summary.week || 0)
                caption: qsTr("Check-ins this week")
                icon: "calendar-days"
                tint: theme.token("blue")
            }
            MiniStat {
                title: qsTr("In the gym now")
                value: String(page.summary.in_gym || 0)
                caption: qsTr("Currently checked in")
                icon: "person-running"
                tint: theme.token("green")
            }
            MiniStat {
                title: qsTr("Average visit")
                value: page.summary.avg_label || "—"
                caption: qsTr("This %1  ·  %2 completed visits").arg(page.summary.month_name || "").arg(page.summary.month || 0)
                icon: "stopwatch"
                tint: theme.token("orange")
            }
        }

        // Filters
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 62
            color: Ui.surface()
            border.width: 1
            border.color: Ui.border()
            radius: Math.min(theme.radius, 10)
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 8
                Repeater {
                    model: page.rangeItems
                    delegate: AppButton {
                        id: rangeChip
                        required property var modelData
                        text: rangeChip.modelData.label
                        variant: "chip"
                        selected: page.rangeKey === rangeChip.modelData.key
                        compact: true
                        onClicked: page.setRange(rangeChip.modelData.key)
                    }
                }
                Rectangle { width: 1; height: 22; color: Ui.border() }
                AppTextField {
                    id: fromField
                    Layout.preferredWidth: 118
                    placeholderText: qsTr("From")
                    icon: "calendar"
                    mono: true
                    maximumLength: 10
                    onEditingFinished: page.applyDates()
                    onAccepted: page.applyDates()
                }
                Text { text: qsTr("to"); color: Ui.faint(); font.pixelSize: 12 }
                AppTextField {
                    id: toField
                    Layout.preferredWidth: 118
                    placeholderText: qsTr("To")
                    icon: "calendar"
                    mono: true
                    maximumLength: 10
                    onEditingFinished: page.applyDates()
                    onAccepted: page.applyDates()
                }
                AppTextField {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.minimumWidth: 130
                    placeholderText: qsTr("Search member or code")
                    icon: "magnifying-glass"
                    onTextChanged: {
                        if (page.query !== text) {
                            page.query = text
                            page.reload()
                        }
                    }
                }
            }
        }

        // Table
        Rectangle {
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

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    color: theme.alpha(theme.foreground, 0.03)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 12
                        spacing: 10
                        Text { Layout.fillWidth: true; text: qsTr("Member"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                        Text { Layout.preferredWidth: 104; text: qsTr("Date"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                        Text { Layout.preferredWidth: 62; text: qsTr("In"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                        Text { Layout.preferredWidth: 62; text: qsTr("Out"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                        Text { Layout.preferredWidth: 84; text: qsTr("Duration"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                        Text { Layout.preferredWidth: 104; text: qsTr("Method"); color: Ui.faint(); font.pixelSize: 11; font.weight: Font.Medium }
                        Item { width: 62 }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: Ui.border() }

                ListView {
                    id: visitList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: page.rows
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: AppScrollBar {}
                    delegate: Rectangle {
                        id: visitRow
                        required property var modelData
                        width: visitList.width
                        height: 54
                        color: visitRow.modelData.open ? theme.alpha(theme.token("green"), 0.05)
                                                       : visitHover.hovered ? theme.alpha(theme.foreground, 0.04) : "transparent"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 10
                            spacing: 10
                            RowLayout {
                                Layout.maximumWidth: Number.POSITIVE_INFINITY
                                Layout.fillWidth: true
                                spacing: 9
                                Avatar { initials: visitRow.modelData.initials; token: visitRow.modelData.avatar; size: 30 }
                                ColumnLayout {
                                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        text: visitRow.modelData.member_name
                                        color: theme.foreground
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: visitRow.modelData.member_code + (visitRow.modelData.note !== "" ? "  ·  " + visitRow.modelData.note : "")
                                        color: visitRow.modelData.note !== "" ? Ui.muted() : Ui.faint()
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: false
                                Layout.preferredWidth: 104
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true
                                    text: visitRow.modelData.date_label
                                    color: theme.foreground
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: visitRow.modelData.full_date_label
                                    color: Ui.faint()
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }
                            Text {
                                Layout.preferredWidth: 62
                                text: visitRow.modelData.time_in_label
                                color: Ui.muted()
                                font.pixelSize: 12
                            }
                            Text {
                                Layout.preferredWidth: 62
                                text: visitRow.modelData.open ? "—" : visitRow.modelData.time_out_label
                                color: visitRow.modelData.open ? Ui.faint() : Ui.muted()
                                font.pixelSize: 12
                            }
                            Text {
                                Layout.preferredWidth: 84
                                text: visitRow.modelData.open ? qsTr("In the gym") : visitRow.modelData.duration_label
                                color: visitRow.modelData.open ? theme.token("green") : theme.foreground
                                font.pixelSize: 12
                                font.weight: visitRow.modelData.open ? Font.Medium : Font.Normal
                                elide: Text.ElideRight
                            }
                            RowLayout {
                                Layout.fillWidth: false
                                Layout.preferredWidth: 104
                                spacing: 6
                                Icon { name: Ui.methodIcon(visitRow.modelData.method); font.pixelSize: 11; color: Ui.faint() }
                                Text {
                                    Layout.fillWidth: true
                                    text: backend.methodLabel(visitRow.modelData.method)
                                    color: Ui.muted()
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: false
                                Layout.preferredWidth: 62
                                spacing: 0
                                Item { Layout.fillWidth: true }
                                AppButton {
                                    visible: visitRow.modelData.open
                                    icon: "arrow-right-from-bracket"
                                    variant: "ghost"
                                    compact: true
                                    onClicked: backend.checkOut(visitRow.modelData.id)
                                }
                                AppButton {
                                    icon: "trash"
                                    variant: "ghost"
                                    compact: true
                                    onClicked: page.askDelete(visitRow.modelData)
                                }
                            }
                        }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.alpha(theme.foreground, 0.05) }
                        HoverHandler { id: visitHover }
                    }
                }
            }

            // Empty state
            ColumnLayout {
                visible: page.rows.length === 0
                anchors.centerIn: parent
                width: Math.min(parent.width - 64, 320)
                spacing: 10
                Icon { Layout.alignment: Qt.AlignHCenter; name: "clock-rotate-left"; font.pixelSize: 28; color: Ui.faint() }
                Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: qsTr("No visits found"); color: theme.foreground; font.pixelSize: 16; font.weight: Font.DemiBold }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("No check-ins match these filters.")
                    color: Ui.muted()
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
                AppButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Show all visits")
                    onClicked: page.clearFilters()
                }
            }
        }
    }

    ConfirmDialog {
        id: confirmDialog
        onConfirmed: {
            if (page.pendingDeleteId <= 0)
                return
            const r = backend.deleteAttendance(page.pendingDeleteId)
            if (!r.ok) {
                Ui.notify(r.error || qsTr("Could not delete the visit."), true)
            } else {
                Ui.notify(r.refunded ? qsTr("Visit deleted — the visit was added back to the plan.") : qsTr("Visit deleted."), false)
                page.pendingDeleteId = 0
                page.reload()
            }
        }
    }
}
