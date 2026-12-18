#include "backend.h"
#include "backend_util.h"
#include "serialreader.h"

#include <QCoreApplication>
#include <QDate>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QLocale>
#include <QSaveFile>
#include <QSerialPortInfo>
#include <QStandardPaths>
#include <QSqlError>
#include <QSqlQuery>
#include <QTextStream>
#include <QTime>

#include <algorithm>
#include <cmath>

using namespace gymutil;

Backend::Backend(const QString &databasePath, QObject *parent, Clock clock)
    : QObject(parent), m_clock(std::move(clock)) {
    if (!m_clock)
        m_clock = [] { return QDateTime::currentDateTime(); };
    m_wedgeClock.start();

    if (databasePath.isEmpty()) {
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        QDir().mkpath(dir);
        m_dbPath = dir + QStringLiteral("/gymdesk.sqlite");
    } else {
        m_dbPath = databasePath;
        if (m_dbPath != QStringLiteral(":memory:"))
            QDir().mkpath(QFileInfo(m_dbPath).absolutePath());
    }
    m_connectionName = QStringLiteral("gymdesk_%1").arg(reinterpret_cast<quintptr>(this), 0, 16);

    const bool opened = openDatabase();
    m_settings = defaultSettings();
    if (opened) {
        createSchema();
        // Check before writing defaults: a fresh database has no settings yet.
        if (isFreshDatabase())
            seedDemo();
        seedDefaults();
        loadSettings();
    }

    m_serial = new SerialRfidReader(this);
    connect(m_serial, &SerialRfidReader::cardRead, this, [this](const QString &uid) {
        emit cardRead(uid);
        if (m_scanEnabled)
            scanCard(uid, QStringLiteral("rfid"));
    });
    connect(m_serial, &SerialRfidReader::statusChanged, this, &Backend::refreshReaderStatus);
    loadReader();
    closeStaleSessions();
    m_lastTickDate = today();

    if (qApp)
        qApp->installEventFilter(this);
}

Backend::~Backend() {
    if (qApp)
        qApp->removeEventFilter(this);
    closeDatabase();
}

bool Backend::openDatabase() {
    m_db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), m_connectionName);
    m_db.setDatabaseName(m_dbPath);
    if (!m_db.open()) {
        qWarning("GymDesk: cannot open database %s: %s", qPrintable(m_dbPath), qPrintable(m_db.lastError().text()));
        return false;
    }
    exec(QStringLiteral("PRAGMA foreign_keys = ON"));
    exec(QStringLiteral("PRAGMA busy_timeout = 3000"));
    if (m_dbPath != QStringLiteral(":memory:"))
        exec(QStringLiteral("PRAGMA journal_mode = WAL"));
    return true;
}

void Backend::closeDatabase() {
    if (m_db.isOpen())
        m_db.close();
    m_db = QSqlDatabase();
    if (!m_connectionName.isEmpty())
        QSqlDatabase::removeDatabase(m_connectionName);
    m_connectionName.clear();
}

bool Backend::exec(const QString &sql) {
    QSqlQuery q(m_db);
    if (q.exec(sql))
        return true;
    qWarning("GymDesk: SQL failed: %s — %s", qPrintable(sql), qPrintable(q.lastError().text()));
    return false;
}

void Backend::createSchema() {
    exec(QStringLiteral("CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)"));
    exec(QStringLiteral("CREATE TABLE IF NOT EXISTS plans ("
                        "id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', "
                        "price_cents INTEGER NOT NULL DEFAULT 0, duration_days INTEGER NOT NULL DEFAULT 30, "
                        "visit_limit INTEGER NOT NULL DEFAULT 0, color TEXT NOT NULL DEFAULT 'accent', "
                        "active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)"));
    exec(QStringLiteral("CREATE TABLE IF NOT EXISTS members ("
                        "id INTEGER PRIMARY KEY AUTOINCREMENT, member_code TEXT NOT NULL UNIQUE, "
                        "first_name TEXT NOT NULL, last_name TEXT NOT NULL, email TEXT NOT NULL DEFAULT '', "
                        "phone TEXT NOT NULL DEFAULT '', address TEXT NOT NULL DEFAULT '', birth_date TEXT NOT NULL DEFAULT '', "
                        "emergency_name TEXT NOT NULL DEFAULT '', emergency_phone TEXT NOT NULL DEFAULT '', "
                        "notes TEXT NOT NULL DEFAULT '', plan_id INTEGER REFERENCES plans(id) ON DELETE SET NULL, "
                        "status TEXT NOT NULL DEFAULT 'active', joined_on TEXT NOT NULL, period_start TEXT, "
                        "expires_on TEXT, frozen_on TEXT, visits_left INTEGER, card_uid TEXT UNIQUE, "
                        "created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"));
    exec(QStringLiteral("CREATE TABLE IF NOT EXISTS attendance ("
                        "id INTEGER PRIMARY KEY AUTOINCREMENT, member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE, "
                        "check_in_at TEXT NOT NULL, check_out_at TEXT, method TEXT NOT NULL DEFAULT 'rfid', "
                        "note TEXT NOT NULL DEFAULT '')"));
    exec(QStringLiteral("CREATE INDEX IF NOT EXISTS idx_attendance_member ON attendance(member_id)"));
    exec(QStringLiteral("CREATE INDEX IF NOT EXISTS idx_attendance_in ON attendance(check_in_at)"));
    exec(QStringLiteral("CREATE TABLE IF NOT EXISTS payments ("
                        "id INTEGER PRIMARY KEY AUTOINCREMENT, member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE, "
                        "plan_id INTEGER REFERENCES plans(id) ON DELETE SET NULL, amount_cents INTEGER NOT NULL, "
                        "method TEXT NOT NULL DEFAULT 'card', paid_on TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', "
                        "applied INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)"));
    exec(QStringLiteral("CREATE INDEX IF NOT EXISTS idx_payments_member ON payments(member_id)"));
    exec(QStringLiteral("CREATE INDEX IF NOT EXISTS idx_payments_date ON payments(paid_on)"));
}

void Backend::seedDefaults() {
    for (auto it = defaultSettings().constBegin(); it != defaultSettings().constEnd(); ++it) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("INSERT OR IGNORE INTO settings(key, value) VALUES(?, ?)"));
        q.addBindValue(it.key());
        q.addBindValue(it.value());
        q.exec();
    }
}

void Backend::loadSettings() {
    m_settings = defaultSettings();
    if (!m_db.isOpen())
        return;
    QSqlQuery q(m_db);
    if (!q.exec(QStringLiteral("SELECT key, value FROM settings")))
        return;
    while (q.next())
        m_settings.insert(q.value(0).toString(), q.value(1).toString());
}

void Backend::writeSetting(const QString &key, const QString &value) {
    m_settings.insert(key, value);
    if (!m_db.isOpen())
        return;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)"));
    q.addBindValue(key);
    q.addBindValue(value);
    q.exec();
}

bool Backend::isFreshDatabase() {
    if (!m_db.isOpen())
        return false;
    const QStringList tables{QStringLiteral("plans"), QStringLiteral("members"), QStringLiteral("settings")};
    for (const QString &table : tables) {
        QSqlQuery q(m_db);
        if (q.exec(QStringLiteral("SELECT COUNT(*) FROM %1").arg(table)) && q.next() && q.value(0).toInt() > 0)
            return false;
    }
    return true;
}

QDateTime Backend::now() const {
    return m_clock();
}

QDate Backend::todayDate() const {
    return m_clock().date();
}

QString Backend::today() const {
    return m_clock().date().toString(Qt::ISODate);
}

QDateTime Backend::parseDateTime(const QString &text) const {
    return gymutil::parseDateTime(text);
}

int Backend::autoCheckoutHours() const {
    return qBound(1, m_settings.value("auto_checkout_hours", "4").toInt(), 24);
}

int Backend::expiringDays() const {
    return qBound(1, m_settings.value("expiring_days", "7").toInt(), 60);
}

QString Backend::effectiveStatus(const MemberRow &m) const {
    if (m.dbStatus != QStringLiteral("active"))
        return m.dbStatus;
    if (m.expiresOn.isEmpty())
        return QStringLiteral("active");
    const QDate expiry = QDate::fromString(m.expiresOn, Qt::ISODate);
    if (!expiry.isValid())
        return QStringLiteral("active");
    const int left = todayDate().daysTo(expiry);
    if (left < 0)
        return QStringLiteral("expired");
    if (left <= expiringDays())
        return QStringLiteral("expiring");
    return QStringLiteral("active");
}

int Backend::daysLeft(const MemberRow &m) const {
    if (m.expiresOn.isEmpty())
        return 0;
    const QDate expiry = QDate::fromString(m.expiresOn, Qt::ISODate);
    return expiry.isValid() ? todayDate().daysTo(expiry) : 0;
}

QString Backend::avatarToken(int id) const {
    const QStringList &tokens = avatarTokens();
    return tokens.at(qAbs(id) % tokens.size());
}

QString Backend::initialsFor(const QString &first, const QString &last) const {
    QString out;
    const QString f = first.trimmed();
    const QString l = last.trimmed();
    if (!f.isEmpty())
        out.append(f.at(0).toUpper());
    if (!l.isEmpty())
        out.append(l.at(0).toUpper());
    return out.isEmpty() ? QStringLiteral("?") : out;
}

QString Backend::nextMemberCode() const {
    int highest = 0;
    QSqlQuery q(m_db);
    if (q.exec(QStringLiteral("SELECT member_code FROM members"))) {
        while (q.next()) {
            const QString code = q.value(0).toString();
            const int dash = code.lastIndexOf('-');
            bool ok = false;
            const int number = code.mid(dash + 1).toInt(&ok);
            if (ok)
                highest = std::max(highest, number);
        }
    }
    return QStringLiteral("GD-%1").arg(highest + 1, 4, 10, QLatin1Char('0'));
}

// ---------------------------------------------------------------------------
// Formatting helpers

QString Backend::money(int cents) const {
    const QString symbol = m_settings.value("currency", "$");
    const bool negative = cents < 0;
    const QString amount = QLocale().toString(qAbs(cents) / 100.0, 'f', 2);
    return symbol + (negative ? QStringLiteral("-") : QString()) + amount;
}

QString Backend::plainMoney(int cents) const {
    return QString::number(qAbs(cents) / 100.0, 'f', 2);
}

QString Backend::formatDuration(int minutes) const {
    if (minutes < 1)
        return tr("Under 1 min");
    if (minutes < 60)
        return tr("%1 min").arg(minutes);
    const int hours = minutes / 60;
    const int rest = minutes % 60;
    if (rest == 0)
        return tr("%1h").arg(hours);
    return tr("%1h %2m").arg(hours).arg(rest);
}

QString Backend::statusLabel(const QString &status) const {
    if (status == QStringLiteral("active"))
        return tr("Active");
    if (status == QStringLiteral("expiring"))
        return tr("Expiring soon");
    if (status == QStringLiteral("expired"))
        return tr("Expired");
    if (status == QStringLiteral("frozen"))
        return tr("Frozen");
    if (status == QStringLiteral("cancelled"))
        return tr("Cancelled");
    return status;
}

QString Backend::methodLabel(const QString &method) const {
    if (method == QStringLiteral("cash"))
        return tr("Cash");
    if (method == QStringLiteral("card"))
        return tr("Card");
    if (method == QStringLiteral("bank_transfer"))
        return tr("Bank transfer");
    if (method == QStringLiteral("rfid"))
        return tr("RFID card");
    if (method == QStringLiteral("manual"))
        return tr("Front desk");
    if (method == QStringLiteral("other"))
        return tr("Other");
    return method;
}

QString Backend::dateLabel(const QString &isoDate) const {
    const QDate date = QDate::fromString(isoDate, Qt::ISODate);
    if (!date.isValid())
        return isoDate;
    const QDate todayDate = this->todayDate();
    if (date == todayDate)
        return tr("Today");
    if (date == todayDate.addDays(-1))
        return tr("Yesterday");
    if (date == todayDate.addDays(1))
        return tr("Tomorrow");
    const QString pattern = date.year() == todayDate.year() ? QStringLiteral("MMM d") : QStringLiteral("MMM d, yyyy");
    return QLocale().toString(date, pattern);
}

// ---------------------------------------------------------------------------
// RFID reader and keyboard-wedge capture

QString Backend::readerMode() const {
    return m_settings.value("reader_mode", "keyboard");
}

QString Backend::defaultSerialPort() const {
    return SerialRfidReader::defaultPort();
}

QString Backend::serialPortHint() const {
#if defined(Q_OS_WIN)
    return tr("On Windows the device is usually COM3 or COM4 — check Ports (COM & LPT) in Device Manager.");
#elif defined(Q_OS_MACOS)
    return tr("On macOS pick the port under /dev/cu.usbserial or /dev/cu.usbmodem.");
#else
    return tr("On Linux the device is usually /dev/ttyUSB0 or /dev/ttyACM0, and your user needs to be in the dialout group.");
#endif
}

QStringList Backend::serialPorts() const {
    QStringList ports;
    for (const QSerialPortInfo &info : QSerialPortInfo::availablePorts()) {
        const QString port = info.systemLocation().isEmpty() ? info.portName() : info.systemLocation();
#if defined(Q_OS_LINUX)
        // Linux lists dozens of legacy 8250 ports (/dev/ttyS*); no USB reader
        // is ever plugged into one of those.
        if (port.startsWith(QStringLiteral("/dev/ttyS")))
            continue;
#endif
        if (!port.isEmpty() && !ports.contains(port))
            ports << port;
    }
    ports.sort(Qt::CaseInsensitive);
    return ports;
}

void Backend::setReaderStatus(const QString &status, bool connected) {
    if (status == m_readerStatus && connected == m_readerConnected)
        return;
    m_readerStatus = status;
    m_readerConnected = connected;
    emit readerStatusChanged();
}

void Backend::refreshReaderStatus() {
    if (!m_serial)
        return;
    if (readerMode() == QStringLiteral("serial")) {
        if (m_serial->isOpen())
            setReaderStatus(tr("Serial reader connected — %1").arg(m_serial->port()), true);
        else if (m_serial->error().isEmpty())
            setReaderStatus(tr("Serial reader not connected"), false);
        else
            setReaderStatus(tr("Serial reader unavailable — %1").arg(m_serial->error()), false);
    } else {
        setReaderStatus(tr("Keyboard wedge ready"), true);
    }
}

void Backend::loadReader() {
    if (!m_serial)
        return;
    if (readerMode() == QStringLiteral("serial")) {
        m_serial->open(m_settings.value("serial_port"), m_settings.value("serial_baud", "9600").toInt());
    } else {
        m_serial->close();
    }
    refreshReaderStatus();
}

void Backend::reconnectReader() {
    loadReader();
}

void Backend::setScanEnabled(bool enabled) {
    if (m_scanEnabled == enabled)
        return;
    m_scanEnabled = enabled;
    m_wedge.clear();
    emit scanEnabledChanged();
}

// On a desktop page with no text field focused, a USB keyboard-wedge RFID
// reader looks like someone typing the card ID very fast and pressing Enter.
// Only a fast burst of hex digits (or separators) ending in Enter is treated
// as a scan, so ordinary shortcuts and typing are left alone.
bool Backend::eventFilter(QObject *watched, QEvent *event) {
    if (event->type() != QEvent::KeyPress || !m_scanEnabled)
        return QObject::eventFilter(watched, event);
    auto *key = static_cast<QKeyEvent *>(event);
    if (key->isAutoRepeat())
        return QObject::eventFilter(watched, event);

    const Qt::KeyboardModifiers mods = key->modifiers() & ~(Qt::ShiftModifier | Qt::KeypadModifier);
    if (mods != Qt::NoModifier) {
        m_wedge.clear();
        return QObject::eventFilter(watched, event);
    }

    QObject *focus = QGuiApplication::focusObject();
    if (focus && (focus->inherits("QQuickTextInput") || focus->inherits("QQuickTextField")
                  || focus->inherits("QQuickTextEdit") || focus->inherits("QQuickTextArea"))) {
        m_wedge.clear();
        return QObject::eventFilter(watched, event);
    }

    const int k = key->key();
    const qint64 elapsed = m_wedgeClock.elapsed();
    if (k == Qt::Key_Return || k == Qt::Key_Enter) {
        if (m_wedge.size() >= 4 && (m_wedgeLast - m_wedgeStart) <= 900) {
            const QString uid = SerialRfidReader::normalizeUid(QString::fromLatin1(m_wedge));
            m_wedge.clear();
            if (uid.size() >= 4) {
                scanCard(uid, QStringLiteral("rfid"));
                return true;
            }
        } else {
            m_wedge.clear();
        }
        return QObject::eventFilter(watched, event);
    }

    const QString text = key->text();
    static const QString allowed = QStringLiteral("0123456789abcdefABCDEF:-");
    if (text.size() == 1 && allowed.contains(text.at(0))) {
        if (m_wedge.isEmpty() || elapsed - m_wedgeLast > 70) {
            m_wedge.clear();
            m_wedgeStart = elapsed;
        }
        if (m_wedge.size() < 32)
            m_wedge.append(text.at(0).toLatin1());
        m_wedgeLast = elapsed;
        return QObject::eventFilter(watched, event);
    }
    if (k != Qt::Key_Shift && k != Qt::Key_Alt && k != Qt::Key_Control && k != Qt::Key_Meta)
        m_wedge.clear();
    return QObject::eventFilter(watched, event);
}

// ---------------------------------------------------------------------------
// Overview

QVariantMap Backend::overview() {
    closeStaleSessions();
    QVariantList all = memberRows({}, QStringLiteral("all"));
    int active = 0, expiring = 0, expired = 0, frozen = 0, cancelled = 0, newThisMonth = 0;
    const QDate todayDate = this->todayDate();
    for (const QVariant &v : all) {
        const QVariantMap m = v.toMap();
        const QString status = m.value("status").toString();
        if (status == QStringLiteral("active"))
            ++active;
        else if (status == QStringLiteral("expiring"))
            ++expiring;
        else if (status == QStringLiteral("expired"))
            ++expired;
        else if (status == QStringLiteral("frozen"))
            ++frozen;
        else if (status == QStringLiteral("cancelled"))
            ++cancelled;
        const QDate joined = QDate::fromString(m.value("joined_on").toString(), Qt::ISODate);
        if (joined.isValid() && joined.year() == todayDate.year() && joined.month() == todayDate.month())
            ++newThisMonth;
    }

    const QString todayStr = today();
    const QString yesterdayStr = todayDate.addDays(-1).toString(Qt::ISODate);
    auto countVisits = [this](const QString &day) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COUNT(*), COUNT(DISTINCT member_id) FROM attendance WHERE substr(check_in_at, 1, 10) = ?"));
        q.addBindValue(day);
        if (q.exec() && q.next())
            return q.value(0).toInt();
        return 0;
    };
    int todayCheckins = 0, uniqueToday = 0, yesterdayCheckins = 0;
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COUNT(*), COUNT(DISTINCT member_id) FROM attendance WHERE substr(check_in_at, 1, 10) = ?"));
        q.addBindValue(todayStr);
        if (q.exec() && q.next()) {
            todayCheckins = q.value(0).toInt();
            uniqueToday = q.value(1).toInt();
        }
    }
    yesterdayCheckins = countVisits(yesterdayStr);

    int inGym = 0;
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COUNT(*) FROM attendance WHERE check_out_at IS NULL"));
        if (q.exec() && q.next())
            inGym = q.value(0).toInt();
    }

    const QDate monthStart(todayDate.year(), todayDate.month(), 1);
    const QDate monthEnd = monthStart.addMonths(1).addDays(-1);
    const QDate lastMonthStart = monthStart.addMonths(-1);
    const QDate lastMonthEnd = monthStart.addDays(-1);
    auto revenue = [this](const QDate &from, const QDate &to, int *count) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COALESCE(SUM(amount_cents), 0), COUNT(*) FROM payments WHERE paid_on >= ? AND paid_on <= ?"));
        q.addBindValue(from.toString(Qt::ISODate));
        q.addBindValue(to.toString(Qt::ISODate));
        if (q.exec() && q.next()) {
            if (count)
                *count = q.value(1).toInt();
            return q.value(0).toInt();
        }
        return 0;
    };
    int monthPayments = 0;
    const int monthRevenue = revenue(monthStart, monthEnd, &monthPayments);
    const int lastMonthRevenue = revenue(lastMonthStart, lastMonthEnd, nullptr);
    double revenueDelta = 0.0;
    if (lastMonthRevenue > 0)
        revenueDelta = (monthRevenue - lastMonthRevenue) * 100.0 / lastMonthRevenue;

    QVariantMap out;
    out["members_total"] = all.size();
    out["active_members"] = active + expiring;
    out["active_steady"] = active;
    out["expiring_count"] = expiring;
    out["expired_count"] = expired;
    out["frozen_count"] = frozen;
    out["cancelled_count"] = cancelled;
    out["new_this_month"] = newThisMonth;
    out["checkins_today"] = todayCheckins;
    out["unique_today"] = uniqueToday;
    out["checkins_yesterday"] = yesterdayCheckins;
    out["checkin_delta"] = todayCheckins - yesterdayCheckins;
    out["in_gym"] = inGym;
    out["revenue_month_cents"] = monthRevenue;
    out["revenue_month_label"] = money(monthRevenue);
    out["revenue_last_month_cents"] = lastMonthRevenue;
    out["revenue_last_month_label"] = money(lastMonthRevenue);
    out["revenue_delta_percent"] = std::round(revenueDelta * 10.0) / 10.0;
    out["payments_month_count"] = monthPayments;
    out["today_long"] = QLocale().toString(todayDate, QStringLiteral("dddd, MMMM d"));
    return out;
}

QVariantList Backend::weeklyCheckins() {
    QVariantList out;
    const QDate todayDate = this->todayDate();
    int highest = 0;
    QList<int> counts;
    for (int i = 6; i >= 0; --i) {
        const QDate date = todayDate.addDays(-i);
        int count = 0;
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COUNT(*) FROM attendance WHERE substr(check_in_at, 1, 10) = ?"));
        q.addBindValue(date.toString(Qt::ISODate));
        if (q.exec() && q.next())
            count = q.value(0).toInt();
        counts.append(count);
        highest = std::max(highest, count);
    }
    for (int i = 0; i < counts.size(); ++i) {
        const QDate date = todayDate.addDays(-(6 - i));
        QVariantMap day;
        day["date"] = date.toString(Qt::ISODate);
        day["label"] = QLocale().dayName(date.dayOfWeek(), QLocale::ShortFormat);
        day["short_date"] = QLocale().toString(date, QStringLiteral("MMM d"));
        day["count"] = counts.at(i);
        day["is_today"] = (i == counts.size() - 1);
        day["fraction"] = highest > 0 ? double(counts.at(i)) / highest : 0.0;
        out.append(day);
    }
    return out;
}

QVariantList Backend::recentActivity(int limit) {
    QVariantList out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT a.id, a.member_id, m.first_name, m.last_name, m.member_code, p.name, p.color, "
        "a.check_in_at, a.check_out_at, a.method, a.note "
        "FROM attendance a JOIN members m ON m.id = a.member_id LEFT JOIN plans p ON p.id = m.plan_id "
        "ORDER BY a.check_in_at DESC, a.id DESC LIMIT ?"));
    q.addBindValue(qBound(1, limit, 100));
    if (!q.exec())
        return out;
    const QDate todayDate = this->todayDate();
    while (q.next()) {
        const int memberId = q.value(1).toInt();
        const QDateTime in = parseDateTime(q.value(7).toString());
        const QDateTime outTime = parseDateTime(q.value(8).toString());
        const bool open = !outTime.isValid();
        QVariantMap row;
        row["id"] = q.value(0).toInt();
        row["member_id"] = memberId;
        row["member_name"] = (q.value(2).toString() + QStringLiteral(" ") + q.value(3).toString()).trimmed();
        row["initials"] = initialsFor(q.value(2).toString(), q.value(3).toString());
        row["avatar"] = avatarToken(memberId);
        row["member_code"] = q.value(4).toString();
        row["plan_name"] = q.value(5).toString();
        row["plan_color"] = q.value(6).toString();
        row["check_in_at"] = q.value(7).toString();
        row["date_label"] = dateLabel(in.date().toString(Qt::ISODate));
        row["time_in_label"] = QLocale().toString(in.time(), QLocale::ShortFormat);
        row["open"] = open;
        row["duration_minutes"] = open ? 0 : qMax(0, int(in.secsTo(outTime) / 60));
        row["duration_label"] = open ? tr("In the gym") : formatDuration(qMax(0, int(in.secsTo(outTime) / 60)));
        row["is_today"] = (in.date() == todayDate);
        out.append(row);
    }
    return out;
}

QVariantList Backend::expiringSoon(int limit) {
    QVariantList out;
    QVariantList all = memberRows({}, QStringLiteral("expiring"));
    // memberRows already sorts expiring members by expiry date.
    for (const QVariant &v : all) {
        if (out.size() >= qBound(1, limit, 50))
            break;
        out.append(v);
    }
    return out;
}

// ---------------------------------------------------------------------------
// Settings, reset, export, ticks

QVariantMap Backend::settings() {
    QVariantMap out;
    out["gym_name"] = m_settings.value("gym_name");
    out["currency"] = m_settings.value("currency");
    out["auto_checkout_hours"] = autoCheckoutHours();
    out["expiring_days"] = expiringDays();
    out["reader_mode"] = readerMode();
    out["serial_port"] = m_settings.value("serial_port");
    out["serial_baud"] = m_settings.value("serial_baud", "9600").toInt();
    out["reader_status"] = m_readerStatus;
    out["reader_connected"] = m_readerConnected;
    out["database_path"] = m_dbPath;
    return out;
}

QVariantMap Backend::saveSettings(const QVariantMap &data) {
    const QString gymName = data.value("gym_name").toString().trimmed();
    const QString currency = data.value("currency").toString().trimmed();
    const QString mode = data.value("reader_mode", QStringLiteral("keyboard")).toString();
    const QString port = data.value("serial_port", SerialRfidReader::defaultPort()).toString().trimmed();
    const int hours = data.value("auto_checkout_hours", 4).toInt();
    const int days = data.value("expiring_days", 7).toInt();
    const int baud = data.value("serial_baud", 9600).toInt();

    if (gymName.isEmpty() || gymName.size() > 60)
        return {{"ok", false}, {"error", tr("Enter a gym name of up to 60 characters.")}};
    if (currency.isEmpty() || currency.size() > 4)
        return {{"ok", false}, {"error", tr("Enter a currency symbol of up to 4 characters.")}};
    if (hours < 1 || hours > 24)
        return {{"ok", false}, {"error", tr("Auto check-out must be between 1 and 24 hours.")}};
    if (days < 1 || days > 60)
        return {{"ok", false}, {"error", tr("The expiry warning must be between 1 and 60 days.")}};
    if (mode != QStringLiteral("keyboard") && mode != QStringLiteral("serial"))
        return {{"ok", false}, {"error", tr("Choose a supported reader mode.")}};
    if (mode == QStringLiteral("serial") && port.isEmpty())
        return {{"ok", false}, {"error", tr("Enter the serial device path.")}};
    static const QList<int> bauds{1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200};
    if (!bauds.contains(baud))
        return {{"ok", false}, {"error", tr("Choose a supported baud rate.")}};

    const QString oldMode = readerMode();
    const QString oldPort = m_settings.value("serial_port");
    const int oldBaud = m_settings.value("serial_baud", "9600").toInt();

    writeSetting("gym_name", gymName);
    writeSetting("currency", currency);
    writeSetting("auto_checkout_hours", QString::number(hours));
    writeSetting("expiring_days", QString::number(days));
    writeSetting("reader_mode", mode);
    writeSetting("serial_port", port);
    writeSetting("serial_baud", QString::number(baud));

    emit settingsChanged();
    emit dataChanged();
    if (oldMode != mode || oldPort != port || oldBaud != baud)
        loadReader();
    return {{"ok", true}};
}

QVariantMap Backend::resetData(const QString &mode) {
    if (mode != QStringLiteral("demo") && mode != QStringLiteral("fresh"))
        return {{"ok", false}, {"error", tr("Unknown reset mode.")}};
    if (!m_db.isOpen())
        return {{"ok", false}, {"error", tr("The database is not available.")}};
    if (!m_db.transaction())
        return {{"ok", false}, {"error", tr("Could not start the reset.")}};
    bool ok = true;
    for (const QString &table : {QStringLiteral("attendance"), QStringLiteral("payments"), QStringLiteral("members"),
                                 QStringLiteral("plans"), QStringLiteral("settings")})
        ok = ok && exec(QStringLiteral("DELETE FROM %1").arg(table));
    // AUTOINCREMENT counters restart, so a reset demo gets the same IDs again.
    QSqlQuery seq(m_db);
    seq.exec(QStringLiteral("DELETE FROM sqlite_sequence"));
    if (!ok || !m_db.commit()) {
        m_db.rollback();
        return {{"ok", false}, {"error", tr("Could not reset the data.")}};
    }
    m_settings = defaultSettings();
    seedDefaults();
    if (mode == QStringLiteral("demo"))
        seedDemo();
    else
        seedPlans();
    loadSettings();
    closeStaleSessions();
    m_lastTickDate = today();
    emit settingsChanged();
    loadReader();
    emit dataChanged();
    return {{"ok", true}};
}

QString Backend::exportCsv(const QString &kind) {
    QStringList lines;
    if (kind == QStringLiteral("members")) {
        lines << QStringLiteral("Member ID,First name,Last name,Email,Phone,Plan,Status,Joined,Period start,Expires,Card UID,Visits left,Total visits,Total paid");
        for (const QVariant &v : memberRows({}, QStringLiteral("all"))) {
            const QVariantMap m = v.toMap();
            lines << QStringList{csvField(m["code"].toString()), csvField(m["first_name"].toString()),
                                 csvField(m["last_name"].toString()), csvField(m["email"].toString()),
                                 csvField(m["phone"].toString()), csvField(m["plan_name"].toString()),
                                 m["status"].toString(), m["joined_on"].toString(), m["period_start"].toString(),
                                 m["expires_on"].toString(), csvField(m["card_uid"].toString()),
                                 m["unlimited"].toBool() ? QStringLiteral("Unlimited") : QString::number(m["visits_left"].toInt()),
                                 QString::number(m["total_visits"].toInt()), plainMoney(m["total_paid_cents"].toInt())}
                         .join(',');
        }
    } else if (kind == QStringLiteral("payments")) {
        lines << QStringLiteral("Date,Member,Member ID,Plan,Amount,Currency,Method,Applied,Note");
        const QString currency = m_settings.value("currency");
        for (const QVariant &v : payments({})) {
            const QVariantMap p = v.toMap();
            lines << QStringList{p["paid_on"].toString(), csvField(p["member_name"].toString()), p["member_code"].toString(),
                                 csvField(p["plan_name"].toString()), plainMoney(p["amount_cents"].toInt()), csvField(currency),
                                 p["method"].toString(), p["applied"].toBool() ? QStringLiteral("yes") : QStringLiteral("no"),
                                 csvField(p["note"].toString())}
                         .join(',');
        }
    } else if (kind == QStringLiteral("attendance")) {
        lines << QStringLiteral("Date,Check-in,Check-out,Duration (min),Member,Member ID,Method,Note");
        for (const QVariant &v : attendance({}, {}, {})) {
            const QVariantMap a = v.toMap();
            const QDateTime in = parseDateTime(a["check_in_at"].toString());
            const QDateTime outTime = parseDateTime(a["check_out_at"].toString());
            lines << QStringList{a["check_in_date"].toString(), in.time().toString(QStringLiteral("HH:mm")),
                                 outTime.isValid() ? outTime.time().toString(QStringLiteral("HH:mm")) : QString(),
                                 a["open"].toBool() ? QString() : QString::number(a["duration_minutes"].toInt()),
                                 csvField(a["member_name"].toString()), a["member_code"].toString(), a["method"].toString(),
                                 csvField(a["note"].toString())}
                         .join(',');
        }
    } else if (kind == QStringLiteral("plans")) {
        lines << QStringLiteral("Plan,Price,Duration (days),Visit limit,Active members,Total members,Monthly revenue,Archived");
        for (const QVariant &v : plans(true)) {
            const QVariantMap p = v.toMap();
            lines << QStringList{csvField(p["name"].toString()), plainMoney(p["price_cents"].toInt()),
                                 QString::number(p["duration_days"].toInt()),
                                 p["visit_limit"].toInt() == 0 ? QStringLiteral("Unlimited") : QString::number(p["visit_limit"].toInt()),
                                 QString::number(p["active_count"].toInt()), QString::number(p["member_count"].toInt()),
                                 plainMoney(p["month_revenue_cents"].toInt()), p["active"].toBool() ? QStringLiteral("no") : QStringLiteral("yes")}
                         .join(',');
        }
    } else {
        return tr("Unknown export type.");
    }

    QStandardPaths::StandardLocation location = QStandardPaths::DownloadLocation;
    QString dir = QStandardPaths::writableLocation(location);
    if (dir.isEmpty())
        dir = QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
    dir += QStringLiteral("/GymDesk");
    if (!QDir().mkpath(dir))
        return tr("Could not create the export folder.");
    QString name = QStringLiteral("%1-%2.csv").arg(kind, now().toString(QStringLiteral("yyyy-MM-dd-HHmmss")));
    const QString path = dir + QLatin1Char('/') + name;
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        return tr("Could not write the export file.");
    QTextStream stream(&file);
    stream.setEncoding(QStringConverter::Utf8);
    stream << QChar(0xFEFF);
    for (const QString &line : lines)
        stream << line << "\r\n";
    stream.flush();
    if (!file.commit())
        return tr("Could not write the export file.");
    return path;
}

void Backend::tick() {
    const int closed = closeStaleSessions();
    const QString date = today();
    const bool dateChanged = date != m_lastTickDate;
    m_lastTickDate = date;
    if (closed > 0 || dateChanged)
        emit dataChanged();
}

int Backend::closeStaleSessions() {
    if (!m_db.isOpen())
        return 0;
    const int hours = autoCheckoutHours();
    const QString nowStr = now().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    const QString cutoff = now().addSecs(-hours * 3600).toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "UPDATE attendance SET check_out_at = datetime(check_in_at, ?), "
        "note = CASE WHEN note = '' THEN 'Auto check-out' ELSE note END "
        "WHERE check_out_at IS NULL AND check_in_at <= ?"));
    q.addBindValue(QStringLiteral("+%1 hours").arg(hours));
    q.addBindValue(cutoff);
    if (!q.exec())
        return 0;
    return q.numRowsAffected();
}
