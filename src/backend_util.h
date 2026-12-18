#pragma once

#include "backend.h"
#include "serialreader.h"

#include <QDate>
#include <QDateTime>
#include <QHash>
#include <QLocale>
#include <QRegularExpression>
#include <QSqlQuery>
#include <QStringList>
#include <QVariant>

#include <optional>

// Small pieces shared by the backend's translation units.
namespace gymutil {

inline const QHash<QString, QString> &defaultSettings() {
    static const QHash<QString, QString> defaults{
        {"gym_name", "Forge Fitness"}, {"currency", "$"},          {"auto_checkout_hours", "4"},
        {"expiring_days", "7"},        {"reader_mode", "keyboard"}, {"serial_port", SerialRfidReader::defaultPort()},
        {"serial_baud", "9600"},
    };
    return defaults;
}

inline const QStringList &avatarTokens() {
    static const QStringList tokens{"blue", "green", "orange", "magenta", "cyan", "yellow", "red", "accent"};
    return tokens;
}

inline const QStringList &planColors() {
    static const QStringList colors{"accent", "blue", "green", "orange", "magenta", "cyan", "yellow", "red"};
    return colors;
}

inline const QString &memberSelect() {
    static const QString sql = QStringLiteral(
        "SELECT m.id, m.member_code, m.first_name, m.last_name, m.email, m.phone, m.address, m.birth_date, "
        "m.emergency_name, m.emergency_phone, m.notes, m.plan_id, m.status, m.joined_on, m.period_start, "
        "m.expires_on, m.frozen_on, m.visits_left, m.card_uid, m.created_at, m.updated_at, "
        "p.name, p.color, p.price_cents, p.duration_days, p.visit_limit "
        "FROM members m LEFT JOIN plans p ON p.id = m.plan_id ");
    return sql;
}

inline MemberRow memberFromRow(const QSqlQuery &q) {
    MemberRow m;
    m.id = q.value(0).toInt();
    m.code = q.value(1).toString();
    m.firstName = q.value(2).toString();
    m.lastName = q.value(3).toString();
    m.email = q.value(4).toString();
    m.phone = q.value(5).toString();
    m.address = q.value(6).toString();
    m.birthDate = q.value(7).toString();
    m.emergencyName = q.value(8).toString();
    m.emergencyPhone = q.value(9).toString();
    m.notes = q.value(10).toString();
    m.planId = q.value(11).toInt();
    m.dbStatus = q.value(12).toString();
    m.joinedOn = q.value(13).toString();
    m.periodStart = q.value(14).toString();
    m.expiresOn = q.value(15).toString();
    m.frozenOn = q.value(16).toString();
    m.visitsLeft = q.value(17);
    m.cardUid = q.value(18).toString();
    m.createdAt = q.value(19).toString();
    m.updatedAt = q.value(20).toString();
    m.planName = q.value(21).toString();
    m.planColor = q.value(22).toString();
    m.planPriceCents = q.value(23).toInt();
    m.planDurationDays = q.value(24).toInt();
    m.planVisitLimit = q.value(25).toInt();
    return m;
}

inline std::optional<MemberRow> readMemberQuery(const QSqlDatabase &db, const QString &sql, const QVariantList &binds) {
    QSqlQuery q(db);
    q.prepare(sql);
    for (const QVariant &b : binds)
        q.addBindValue(b);
    if (!q.exec() || !q.next())
        return std::nullopt;
    return memberFromRow(q);
}

// An ISO date, or an invalid QDate when the text is not a real calendar date.
inline QDate parseIsoDate(const QString &text) {
    const QString trimmed = text.trimmed();
    if (trimmed.size() != 10)
        return {};
    return QDate::fromString(trimmed, Qt::ISODate);
}

inline QDateTime parseDateTime(const QString &text) {
    const QString trimmed = text.trimmed();
    if (trimmed.size() < 19)
        return {};
    QDate date = QDate::fromString(trimmed.left(10), Qt::ISODate);
    QTime time = QTime::fromString(trimmed.mid(11, 8), QStringLiteral("HH:mm:ss"));
    if (!date.isValid() || !time.isValid())
        return {};
    return QDateTime(date, time);
}

// Keep user text from acting as LIKE wildcards.
inline QString escapeLike(QString text) {
    text.replace('\\', "\\\\");
    text.replace('%', "\\%");
    text.replace('_', "\\_");
    return text;
}

// "$1,234.50" is parsed as 123450 cents. Comma grouping and the currency
// symbol are ignored; more than two decimals or any other character is not.
inline bool parseMoney(const QString &raw, const QString &currency, int *cents) {
    QString s = raw.trimmed();
    if (!currency.isEmpty())
        s.remove(currency);
    s.remove(' ');
    s.remove(',');
    s.remove(QChar(0x00A0));
    static const QRegularExpression pattern(QStringLiteral("^(\\d{1,9})(?:\\.(\\d{1,2}))?$"));
    const auto match = pattern.match(s);
    if (!match.hasMatch())
        return false;
    bool ok = false;
    qint64 whole = match.captured(1).toLongLong(&ok);
    if (!ok)
        return false;
    QString fraction = match.captured(2);
    while (fraction.size() < 2)
        fraction.append('0');
    const qint64 value = whole * 100 + fraction.toLongLong();
    if (value > 1000000000LL)
        return false;
    *cents = static_cast<int>(value);
    return true;
}

// Qt's SQLite driver binds a null QString as SQL NULL. NOT NULL text columns
// want a real empty string, so user-cleared fields go through this.
inline QVariant textValue(const QString &text) {
    return text.isNull() ? QVariant(QStringLiteral("")) : QVariant(text);
}

inline QString csvField(QString value) {
    value.replace('\r', ' ');
    value.replace('\n', ' ');
    if (value.contains(',') || value.contains('"')) {
        value.replace('"', "\"\"");
        return '"' + value + '"';
    }
    return value;
}

} // namespace gymutil
