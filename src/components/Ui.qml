pragma Singleton
import QtQuick

// Small shared hub for things that many pages need: toast messages, modal
// tracking (which switches off the keyboard-wedge capture), navigation
// requests and the common color tokens derived from the desktop theme.
QtObject {
    property int modalCount: 0
    property bool kiosk: false

    signal toast(string text, bool error)
    signal requestPage(int index)
    signal requestRenew(int memberId)
    signal requestNewMember()
    signal requestNewPayment()
    signal requestMemberFilter(string filter)
    signal requestOpenMember(int memberId)

    function beginModal() { modalCount += 1 }
    function endModal() { modalCount = Math.max(0, modalCount - 1) }
    function notify(text, error) { toast(text, error === true) }

    function surface() { return theme.alpha(theme.foreground, 0.045) }
    function surfaceStrong() { return theme.alpha(theme.foreground, 0.08) }
    function border() { return theme.alpha(theme.foreground, 0.10) }
    function muted() { return theme.alpha(theme.foreground, 0.62) }
    function faint() { return theme.alpha(theme.foreground, 0.40) }
    function track() { return theme.alpha(theme.foreground, 0.10) }

    function token(name) {
        if (name === "accent")
            return theme.accent
        if (name === "muted")
            return theme.token("muted")
        const c = theme.token(name)
        return c ? c : theme.accent
    }

    function statusColor(status) {
        if (status === "active")
            return theme.token("green")
        if (status === "expiring")
            return theme.token("yellow")
        if (status === "expired")
            return theme.token("red")
        if (status === "frozen")
            return theme.token("blue")
        if (status === "cancelled")
            return theme.token("muted")
        return theme.foreground
    }

    function methodIcon(method) {
        if (method === "cash")
            return "coins"
        if (method === "card")
            return "credit-card"
        if (method === "bank_transfer")
            return "building"
        if (method === "rfid")
            return "id-card"
        if (method === "manual")
            return "user"
        return "receipt"
    }
}
