#include "backend.h"
#include "backend_util.h"
#include "serialreader.h"

#include <QDate>
#include <QLocale>
#include <QRegularExpression>
#include <QSet>
#include <QSqlError>
#include <QSqlQuery>
#include <QTime>

#include <algorithm>

using namespace gymutil;

// ---------------------------------------------------------------------------
// Check-in / check-out

QVariantMap Backend::denied(const QString &reason, const MemberRow *member, const QString &uid) const {
    const QDateTime at = now();
    QVariantMap out;
    out["ok"] = false;
    out["action"] = QStringLiteral("denied");
    out["reason"] = reason;
    out["uid"] = uid;
    out["at"] = at.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    out["epoch"] = at.toSecsSinceEpoch();
    out["time_label"] = QLocale().toString(at.time(), QLocale::ShortFormat);
    out["date_label"] = dateLabel(at.date().toString(Qt::ISODate));
    if (member)
        out["member"] = summarize(*member);
    else
        out["member"] = QVariant();
    return out;
}

QVariantMap Backend::processMember(int memberId, const QString &method, const QString &uid) {
    const int closed = closeStaleSessions();
    MemberRow m;
    if (!fetchMember(memberId, &m)) {
        QVariantMap r = denied(QStringLiteral("unknown"), nullptr, uid);
        emit scanResult(r);
        return r;
    }
    const QString cardUid = uid.isEmpty() ? m.cardUid : uid;

    auto finish = [this, closed](const QVariantMap &r, bool changed) {
        if (changed || closed > 0)
            emit dataChanged();
        emit scanResult(r);
        return r;
    };

    const QString status = effectiveStatus(m);
    if (status == QStringLiteral("frozen") || status == QStringLiteral("cancelled") || status == QStringLiteral("expired"))
        return finish(denied(status, &m, cardUid), false);

    const QDateTime at = now();
    const QString atStr = at.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    const QString dateIso = at.date().toString(Qt::ISODate);

    // An open visit is closed by the second scan.
    QSqlQuery openQuery(m_db);
    openQuery.prepare(QStringLiteral("SELECT id, check_in_at FROM attendance WHERE member_id = ? AND check_out_at IS NULL "
                                     "ORDER BY check_in_at DESC LIMIT 1"));
    openQuery.addBindValue(memberId);
    if (openQuery.exec() && openQuery.next()) {
        const int attendanceId = openQuery.value(0).toInt();
        const QDateTime checkIn = parseDateTime(openQuery.value(1).toString());
        QSqlQuery update(m_db);
        update.prepare(QStringLiteral("UPDATE attendance SET check_out_at = ? WHERE id = ?"));
        update.addBindValue(atStr);
        update.addBindValue(attendanceId);
        if (!update.exec())
            return finish(denied(QStringLiteral("error"), &m, cardUid), false);
        const int minutes = checkIn.isValid() ? qMax(0, int(checkIn.secsTo(at) / 60)) : 0;
        fetchMember(memberId, &m);
        QVariantMap r;
        r["ok"] = true;
        r["action"] = QStringLiteral("checked_out");
        r["uid"] = cardUid;
        r["attendance_id"] = attendanceId;
        r["at"] = atStr;
        r["epoch"] = at.toSecsSinceEpoch();
        r["time_label"] = QLocale().toString(at.time(), QLocale::ShortFormat);
        r["date_label"] = dateLabel(dateIso);
        r["duration_minutes"] = minutes;
        r["duration_label"] = formatDuration(minutes);
        r["member"] = summarize(m);
        return finish(r, true);
    }

    const bool limited = m.planVisitLimit > 0;
    int remaining = -1;
    if (limited) {
        remaining = m.visitsLeft.isNull() ? m.planVisitLimit : m.visitsLeft.toInt();
        if (remaining <= 0)
            return finish(denied(QStringLiteral("no_visits"), &m, cardUid), false);
    }

    if (!m_db.transaction())
        return finish(denied(QStringLiteral("error"), &m, cardUid), false);

    if (limited) {
        QSqlQuery update(m_db);
        update.prepare(QStringLiteral("UPDATE members SET visits_left = ?, updated_at = ? WHERE id = ?"));
        update.addBindValue(remaining - 1);
        update.addBindValue(atStr);
        update.addBindValue(memberId);
        if (!update.exec()) {
            m_db.rollback();
            return finish(denied(QStringLiteral("error"), &m, cardUid), false);
        }
    }
    QSqlQuery insert(m_db);
    insert.prepare(QStringLiteral("INSERT INTO attendance(member_id, check_in_at, method, note) VALUES(?, ?, ?, '')"));
    insert.addBindValue(memberId);
    insert.addBindValue(atStr);
    insert.addBindValue(method == QStringLiteral("manual") ? QStringLiteral("manual") : QStringLiteral("rfid"));
    if (!insert.exec() || !m_db.commit()) {
        m_db.rollback();
        return finish(denied(QStringLiteral("error"), &m, cardUid), false);
    }
    const int attendanceId = insert.lastInsertId().toInt();
    fetchMember(memberId, &m);
    QVariantMap r;
    r["ok"] = true;
    r["action"] = QStringLiteral("checked_in");
    r["uid"] = cardUid;
    r["attendance_id"] = attendanceId;
    r["at"] = atStr;
    r["epoch"] = at.toSecsSinceEpoch();
    r["time_label"] = QLocale().toString(at.time(), QLocale::ShortFormat);
    r["date_label"] = dateLabel(dateIso);
    r["member"] = summarize(m);
    return finish(r, true);
}

QVariantMap Backend::scanCard(const QString &uid, const QString &method) {
    const QString normalized = SerialRfidReader::normalizeUid(uid);
    if (normalized.isEmpty()) {
        QVariantMap r = denied(QStringLiteral("unknown"), nullptr, QString());
        emit scanResult(r);
        return r;
    }
    MemberRow m;
    if (!fetchMemberByCard(normalized, &m)) {
        QVariantMap r = denied(QStringLiteral("unknown"), nullptr, normalized);
        emit scanResult(r);
        return r;
    }
    return processMember(m.id, method == QStringLiteral("manual") ? QStringLiteral("manual") : QStringLiteral("rfid"), normalized);
}

QVariantMap Backend::checkInMember(int memberId) {
    MemberRow m;
    if (!fetchMember(memberId, &m)) {
        QVariantMap r = denied(QStringLiteral("unknown"), nullptr, QString());
        emit scanResult(r);
        return r;
    }
    return processMember(memberId, QStringLiteral("manual"), m.cardUid);
}

QVariantMap Backend::checkOut(int attendanceId) {
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT member_id, check_in_at, check_out_at FROM attendance WHERE id = ?"));
    q.addBindValue(attendanceId);
    if (!q.exec() || !q.next())
        return {{"ok", false}, {"error", tr("That visit no longer exists.")}};
    const int memberId = q.value(0).toInt();
    if (!q.value(2).toString().isEmpty())
        return {{"ok", false}, {"error", tr("This visit is already checked out.")}};
    const QDateTime checkIn = parseDateTime(q.value(1).toString());
    const QDateTime at = now();
    QSqlQuery update(m_db);
    update.prepare(QStringLiteral("UPDATE attendance SET check_out_at = ? WHERE id = ?"));
    update.addBindValue(at.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss")));
    update.addBindValue(attendanceId);
    if (!update.exec())
        return {{"ok", false}, {"error", tr("Could not check out this visit.")}};
    const int minutes = checkIn.isValid() ? qMax(0, int(checkIn.secsTo(at) / 60)) : 0;
    MemberRow m;
    fetchMember(memberId, &m);
    QVariantMap r;
    r["ok"] = true;
    r["action"] = QStringLiteral("checked_out");
    r["uid"] = m.cardUid;
    r["attendance_id"] = attendanceId;
    r["at"] = at.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    r["epoch"] = at.toSecsSinceEpoch();
    r["time_label"] = QLocale().toString(at.time(), QLocale::ShortFormat);
    r["date_label"] = dateLabel(at.date().toString(Qt::ISODate));
    r["duration_minutes"] = minutes;
    r["duration_label"] = formatDuration(minutes);
    r["member"] = summarize(m);
    emit dataChanged();
    emit scanResult(r);
    return r;
}

QVariantList Backend::inGym() {
    closeStaleSessions();
    QVariantList out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT a.id, a.member_id, m.first_name, m.last_name, p.name, p.color, a.check_in_at "
        "FROM attendance a JOIN members m ON m.id = a.member_id LEFT JOIN plans p ON p.id = m.plan_id "
        "WHERE a.check_out_at IS NULL ORDER BY a.check_in_at DESC"));
    if (!q.exec())
        return out;
    const QDateTime at = now();
    while (q.next()) {
        const int memberId = q.value(1).toInt();
        const QDateTime in = parseDateTime(q.value(6).toString());
        const int minutes = in.isValid() ? qMax(0, int(in.secsTo(at) / 60)) : 0;
        QVariantMap row;
        row["attendance_id"] = q.value(0).toInt();
        row["member_id"] = memberId;
        row["name"] = (q.value(2).toString() + QLatin1Char(' ') + q.value(3).toString()).trimmed();
        row["initials"] = initialsFor(q.value(2).toString(), q.value(3).toString());
        row["avatar"] = avatarToken(memberId);
        row["plan_name"] = q.value(4).toString();
        row["plan_color"] = q.value(5).toString();
        row["check_in_at"] = q.value(6).toString();
        row["time_in_label"] = QLocale().toString(in.time(), QLocale::ShortFormat);
        row["check_in_epoch"] = in.toSecsSinceEpoch();
        row["since_minutes"] = minutes;
        row["since_label"] = formatDuration(minutes);
        out.append(row);
    }
    return out;
}

QVariantList Backend::sampleCards() {
    QVariantList candidates;
    QSet<QString> used;
    const QVariantList all = memberRows({}, QStringLiteral("all"));
    auto hasOpenVisit = [this](int memberId) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT 1 FROM attendance WHERE member_id = ? AND check_out_at IS NULL LIMIT 1"));
        q.addBindValue(memberId);
        return q.exec() && q.next();
    };
    auto add = [&](const QString &kind, const QVariantMap &m) {
        const QString uid = m.value("card_uid").toString();
        if (uid.isEmpty() || used.contains(uid))
            return false;
        used.insert(uid);
        candidates.append(QVariantMap{{"kind", kind}, {"name", m.value("name")}, {"uid", uid}, {"member_id", m.value("id")}});
        return true;
    };

    for (const QVariant &v : all) {
        const QVariantMap m = v.toMap();
        const QString status = m.value("status").toString();
        if ((status == QStringLiteral("active") || status == QStringLiteral("expiring"))
            && (m.value("unlimited").toBool() || m.value("visits_left").toInt() > 0) && !hasOpenVisit(m.value("id").toInt())) {
            if (add(QStringLiteral("active"), m))
                break;
        }
    }
    for (const QVariant &v : all) {
        const QVariantMap m = v.toMap();
        if (m.value("status").toString() == QStringLiteral("expired") && add(QStringLiteral("expired"), m))
            break;
    }
    for (const QVariant &v : all) {
        const QVariantMap m = v.toMap();
        if (m.value("status").toString() == QStringLiteral("frozen") && add(QStringLiteral("frozen"), m))
            break;
    }
    for (const QVariant &v : all) {
        const QVariantMap m = v.toMap();
        if (m.value("status").toString() == QStringLiteral("active") && !m.value("unlimited").toBool() && m.value("visits_left").toInt() <= 0) {
            if (add(QStringLiteral("no_visits"), m))
                break;
        }
    }
    QString unknown = QStringLiteral("0000000000");
    int bump = 0;
    while (used.contains(unknown)) {
        ++bump;
        unknown = QStringLiteral("99999999%1").arg(bump, 2, 10, QLatin1Char('0'));
    }
    candidates.append(QVariantMap{{"kind", QStringLiteral("unknown")}, {"name", QString()}, {"uid", unknown}, {"member_id", 0}});
    return candidates;
}

// ---------------------------------------------------------------------------
// Payments

QVariantList Backend::payments(const QString &query) {
    QVariantList out;
    QString sql = QStringLiteral(
        "SELECT pay.id, pay.member_id, m.first_name, m.last_name, m.member_code, pay.plan_id, COALESCE(pl.name, ''), "
        "COALESCE(pl.color, 'accent'), pay.amount_cents, pay.method, pay.paid_on, pay.note, pay.applied, pay.created_at "
        "FROM payments pay JOIN members m ON m.id = pay.member_id LEFT JOIN plans pl ON pl.id = pay.plan_id ");
    const QString needle = query.trimmed();
    if (!needle.isEmpty())
        sql += QStringLiteral("WHERE LOWER(m.first_name || ' ' || m.last_name || ' ' || m.member_code || ' ' || pay.note || ' ' || pl.name) LIKE ? ESCAPE '\\' ");
    sql += QStringLiteral("ORDER BY pay.paid_on DESC, pay.id DESC LIMIT 500");
    QSqlQuery q(m_db);
    q.prepare(sql);
    if (!needle.isEmpty())
        q.addBindValue(QStringLiteral("%") + escapeLike(needle.toLower()) + QStringLiteral("%"));
    if (!q.exec())
        return out;
    while (q.next()) {
        const int memberId = q.value(1).toInt();
        const QDate paid = QDate::fromString(q.value(10).toString(), Qt::ISODate);
        QVariantMap row;
        row["id"] = q.value(0).toInt();
        row["member_id"] = memberId;
        row["member_name"] = (q.value(2).toString() + QLatin1Char(' ') + q.value(3).toString()).trimmed();
        row["member_code"] = q.value(4).toString();
        row["initials"] = initialsFor(q.value(2).toString(), q.value(3).toString());
        row["avatar"] = avatarToken(memberId);
        row["plan_id"] = q.value(5).toInt();
        row["plan_name"] = q.value(6).toString();
        row["plan_color"] = q.value(7).toString();
        row["amount_cents"] = q.value(8).toInt();
        row["amount_label"] = money(q.value(8).toInt());
        row["method"] = q.value(9).toString();
        row["paid_on"] = q.value(10).toString();
        row["date_label"] = dateLabel(q.value(10).toString());
        row["full_date_label"] = paid.isValid() ? QLocale().toString(paid, QStringLiteral("MMMM d, yyyy")) : q.value(10).toString();
        row["note"] = q.value(11).toString();
        row["applied"] = q.value(12).toInt() != 0;
        row["created_at"] = q.value(13).toString();
        out.append(row);
    }
    return out;
}

QVariantMap Backend::paymentSummary() {
    const QDate todayDate = this->todayDate();
    const QDate monthStart(todayDate.year(), todayDate.month(), 1);
    const QDate monthEnd = monthStart.addMonths(1).addDays(-1);
    const QDate lastStart = monthStart.addMonths(-1);
    const QDate lastEnd = monthStart.addDays(-1);
    auto sum = [this](const QDate &from, const QDate &to, int *count) {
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
    int todayCount = 0, monthCount = 0, lastCount = 0;
    const int todayCents = sum(todayDate, todayDate, &todayCount);
    const int monthCents = sum(monthStart, monthEnd, &monthCount);
    const int lastCents = sum(lastStart, lastEnd, &lastCount);
    QVariantMap out;
    out["today_cents"] = todayCents;
    out["today_label"] = money(todayCents);
    out["today_count"] = todayCount;
    out["month_cents"] = monthCents;
    out["month_label"] = money(monthCents);
    out["month_count"] = monthCount;
    out["last_month_cents"] = lastCents;
    out["last_month_label"] = money(lastCents);
    out["last_month_count"] = lastCount;
    out["average_cents"] = monthCount > 0 ? monthCents / monthCount : 0;
    out["average_label"] = money(monthCount > 0 ? monthCents / monthCount : 0);
    out["month_name"] = QLocale().toString(todayDate, QStringLiteral("MMMM yyyy"));
    return out;
}

QVariantList Backend::monthlyRevenue() {
    QVariantList out;
    const QDate todayDate = this->todayDate();
    const QDate thisMonth(todayDate.year(), todayDate.month(), 1);
    int highest = 0;
    QList<int> values;
    QList<QDate> months;
    for (int i = 5; i >= 0; --i) {
        const QDate start = thisMonth.addMonths(-i);
        const QDate end = start.addMonths(1).addDays(-1);
        months.append(start);
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COALESCE(SUM(amount_cents), 0) FROM payments WHERE paid_on >= ? AND paid_on <= ?"));
        q.addBindValue(start.toString(Qt::ISODate));
        q.addBindValue(end.toString(Qt::ISODate));
        const int value = q.exec() && q.next() ? q.value(0).toInt() : 0;
        values.append(value);
        highest = std::max(highest, value);
    }
    for (int i = 0; i < values.size(); ++i) {
        const QDate start = months.at(i);
        QVariantMap row;
        row["key"] = start.toString(QStringLiteral("yyyy-MM"));
        row["label"] = QLocale().toString(start, QStringLiteral("MMM"));
        row["amount_cents"] = values.at(i);
        row["amount_label"] = money(values.at(i));
        row["is_current"] = (i == values.size() - 1);
        row["fraction"] = highest > 0 ? double(values.at(i)) / highest : 0.0;
        out.append(row);
    }
    return out;
}

QVariantMap Backend::previewRenewal(int memberId, int planId) {
    MemberRow m;
    QVariantMap plan;
    if (!fetchMember(memberId, &m) || !fetchPlan(planId, &plan))
        return {{"ok", false}};
    const QDate todayDate = this->todayDate();
    QDate expiry = parseIsoDate(m.expiresOn);
    QDate base = todayDate;
    if (m.dbStatus == QStringLiteral("frozen") && expiry.isValid())
        base = expiry;
    else if (m.dbStatus != QStringLiteral("cancelled") && expiry.isValid() && expiry >= todayDate)
        base = expiry;
    const QDate newExpiry = base.addDays(plan.value("duration_days").toInt());
    QVariantMap out;
    out["ok"] = true;
    out["base_on"] = base.toString(Qt::ISODate);
    out["base_label"] = dateLabel(base.toString(Qt::ISODate));
    out["expires_on"] = newExpiry.toString(Qt::ISODate);
    out["expires_label"] = dateLabel(newExpiry.toString(Qt::ISODate));
    out["full_expires_label"] = QLocale().toString(newExpiry, QStringLiteral("MMMM d, yyyy"));
    return out;
}

QVariantMap Backend::recordPayment(const QVariantMap &data) {
    const int memberId = data.value("member_id", 0).toInt();
    MemberRow m;
    if (!fetchMember(memberId, &m))
        return {{"ok", false}, {"error", tr("Choose a member.")}};

    int cents = 0;
    if (!parseMoney(data.value("amount").toString(), currencySymbol(), &cents))
        return {{"ok", false}, {"error", tr("Enter a valid amount, like 49 or 49.50.")}};
    const QString method = data.value("method", QStringLiteral("card")).toString();
    if (!QStringList{QStringLiteral("cash"), QStringLiteral("card"), QStringLiteral("bank_transfer"), QStringLiteral("other")}.contains(method))
        return {{"ok", false}, {"error", tr("Choose a payment method.")}};
    const QString paidRaw = data.value("paid_on").toString().trimmed();
    const QDate paidOn = paidRaw.isEmpty() ? todayDate() : parseIsoDate(paidRaw);
    if (!paidOn.isValid())
        return {{"ok", false}, {"error", tr("Enter the payment date as YYYY-MM-DD.")}};
    if (paidOn > todayDate())
        return {{"ok", false}, {"error", tr("The payment date can't be in the future.")}};
    const QString note = data.value("note").toString().trimmed();
    if (note.size() > 300)
        return {{"ok", false}, {"error", tr("The note can be at most 300 characters.")}};

    const bool applyPlan = data.value("apply_plan", true).toBool();
    const int planId = data.value("plan_id", 0).toInt();
    QVariantMap plan;
    const bool hasPlan = fetchPlan(planId, &plan);
    if (applyPlan && !hasPlan)
        return {{"ok", false}, {"error", tr("Choose a plan to renew this membership.")}};

    const QDate todayDate = this->todayDate();
    QDate expiry = parseIsoDate(m.expiresOn);
    QDate base = todayDate;
    if (m.dbStatus == QStringLiteral("frozen") && expiry.isValid())
        base = expiry;
    else if (m.dbStatus != QStringLiteral("cancelled") && expiry.isValid() && expiry >= todayDate)
        base = expiry;
    const QDate newExpiry = applyPlan ? base.addDays(plan.value("duration_days").toInt()) : QDate();
    const QString nowStr = now().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));

    if (!m_db.transaction())
        return {{"ok", false}, {"error", tr("Could not save the payment.")}};
    QSqlQuery insert(m_db);
    insert.prepare(QStringLiteral("INSERT INTO payments(member_id, plan_id, amount_cents, method, paid_on, note, applied, created_at) "
                                  "VALUES(?, ?, ?, ?, ?, ?, ?, ?)"));
    insert.addBindValue(memberId);
    insert.addBindValue(hasPlan ? QVariant(planId) : QVariant());
    insert.addBindValue(cents);
    insert.addBindValue(method);
    insert.addBindValue(paidOn.toString(Qt::ISODate));
    insert.addBindValue(textValue(note));
    insert.addBindValue(applyPlan ? 1 : 0);
    insert.addBindValue(nowStr);
    if (!insert.exec()) {
        m_db.rollback();
        return {{"ok", false}, {"error", tr("Could not save the payment.")}};
    }
    const int paymentId = insert.lastInsertId().toInt();

    if (applyPlan) {
        const QString newStatus = m.dbStatus == QStringLiteral("cancelled") ? QStringLiteral("active") : m.dbStatus;
        const int limit = plan.value("visit_limit").toInt();
        QSqlQuery update(m_db);
        update.prepare(QStringLiteral("UPDATE members SET plan_id = ?, status = ?, period_start = ?, expires_on = ?, "
                                      "visits_left = ?, updated_at = ? WHERE id = ?"));
        update.addBindValue(planId);
        update.addBindValue(newStatus);
        update.addBindValue(base.toString(Qt::ISODate));
        update.addBindValue(newExpiry.toString(Qt::ISODate));
        update.addBindValue(limit > 0 ? QVariant(limit) : QVariant());
        update.addBindValue(nowStr);
        update.addBindValue(memberId);
        if (!update.exec()) {
            m_db.rollback();
            return {{"ok", false}, {"error", tr("Could not renew the membership.")}};
        }
    }
    if (!m_db.commit()) {
        m_db.rollback();
        return {{"ok", false}, {"error", tr("Could not save the payment.")}};
    }

    emit dataChanged();
    QVariantMap out;
    out["ok"] = true;
    out["id"] = paymentId;
    out["applied"] = applyPlan;
    if (applyPlan) {
        out["expires_on"] = newExpiry.toString(Qt::ISODate);
        out["expires_label"] = dateLabel(newExpiry.toString(Qt::ISODate));
    }
    return out;
}

QVariantMap Backend::deletePayment(int id) {
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT 1 FROM payments WHERE id = ?"));
    q.addBindValue(id);
    if (!q.exec() || !q.next())
        return {{"ok", false}, {"error", tr("That payment no longer exists.")}};
    QSqlQuery del(m_db);
    del.prepare(QStringLiteral("DELETE FROM payments WHERE id = ?"));
    del.addBindValue(id);
    if (!del.exec())
        return {{"ok", false}, {"error", tr("Could not delete the payment.")}};
    emit dataChanged();
    return {{"ok", true}};
}

// ---------------------------------------------------------------------------
// Attendance records

QVariantList Backend::attendance(const QString &from, const QString &to, const QString &query) {
    closeStaleSessions();
    QVariantList out;
    QString sql = QStringLiteral(
        "SELECT a.id, a.member_id, m.first_name, m.last_name, m.member_code, a.check_in_at, a.check_out_at, a.method, a.note "
        "FROM attendance a JOIN members m ON m.id = a.member_id WHERE 1 = 1 ");
    QVariantList allBinds;
    if (!from.trimmed().isEmpty()) {
        sql += QStringLiteral("AND substr(a.check_in_at, 1, 10) >= ? ");
        allBinds.append(from.trimmed());
    }
    if (!to.trimmed().isEmpty()) {
        sql += QStringLiteral("AND substr(a.check_in_at, 1, 10) <= ? ");
        allBinds.append(to.trimmed());
    }
    const QString needle = query.trimmed();
    if (!needle.isEmpty()) {
        sql += QStringLiteral("AND LOWER(m.first_name || ' ' || m.last_name || ' ' || m.member_code || ' ' || COALESCE(m.card_uid, '')) LIKE ? ESCAPE '\\' ");
        allBinds.append(QStringLiteral("%") + escapeLike(needle.toLower()) + QStringLiteral("%"));
    }
    sql += QStringLiteral("ORDER BY a.check_in_at DESC, a.id DESC LIMIT 600");

    QSqlQuery q(m_db);
    q.prepare(sql);
    for (const QVariant &b : allBinds)
        q.addBindValue(b);
    if (!q.exec())
        return out;
    const QDate todayDate = this->todayDate();
    const QDateTime nowAt = now();
    while (q.next()) {
        const int memberId = q.value(1).toInt();
        const QDateTime in = parseDateTime(q.value(5).toString());
        const QDateTime outAt = parseDateTime(q.value(6).toString());
        const bool open = !outAt.isValid();
        int minutes = 0;
        if (!open && in.isValid())
            minutes = qMax(0, int(in.secsTo(outAt) / 60));
        else if (open && in.isValid())
            minutes = qMax(0, int(in.secsTo(nowAt) / 60));
        const QString rawNote = q.value(8).toString();
        QVariantMap row;
        row["id"] = q.value(0).toInt();
        row["member_id"] = memberId;
        row["member_name"] = (q.value(2).toString() + QLatin1Char(' ') + q.value(3).toString()).trimmed();
        row["member_code"] = q.value(4).toString();
        row["initials"] = initialsFor(q.value(2).toString(), q.value(3).toString());
        row["avatar"] = avatarToken(memberId);
        row["check_in_at"] = q.value(5).toString();
        row["check_out_at"] = q.value(6).toString();
        row["check_in_date"] = in.date().toString(Qt::ISODate);
        row["date_label"] = in.isValid() ? dateLabel(in.date().toString(Qt::ISODate)) : QString();
        row["full_date_label"] = in.isValid() ? QLocale().toString(in.date(), QStringLiteral("MMM d, yyyy")) : QString();
        row["time_in_label"] = in.isValid() ? QLocale().toString(in.time(), QLocale::ShortFormat) : QString();
        row["time_out_label"] = open || !outAt.isValid() ? QString() : QLocale().toString(outAt.time(), QLocale::ShortFormat);
        row["open"] = open;
        row["duration_minutes"] = minutes;
        row["duration_label"] = formatDuration(minutes);
        row["method"] = q.value(7).toString();
        row["note"] = rawNote == QStringLiteral("Auto check-out") ? tr("Auto check-out") : rawNote;
        row["is_today"] = in.date() == todayDate;
        row["check_in_epoch"] = in.toSecsSinceEpoch();
        out.append(row);
    }
    return out;
}

QVariantMap Backend::attendanceSummary() {
    closeStaleSessions();
    const QDate todayDate = this->todayDate();
    auto countRange = [this](const QDate &from, const QDate &to) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COUNT(*) FROM attendance WHERE substr(check_in_at, 1, 10) >= ? AND substr(check_in_at, 1, 10) <= ?"));
        q.addBindValue(from.toString(Qt::ISODate));
        q.addBindValue(to.toString(Qt::ISODate));
        return q.exec() && q.next() ? q.value(0).toInt() : 0;
    };
    int inGymCount = 0;
    {
        QSqlQuery q(m_db);
        if (q.exec(QStringLiteral("SELECT COUNT(*) FROM attendance WHERE check_out_at IS NULL")) && q.next())
            inGymCount = q.value(0).toInt();
    }
    const QDate monthStart(todayDate.year(), todayDate.month(), 1);
    int totalMinutes = 0, completed = 0;
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT check_in_at, check_out_at FROM attendance WHERE check_out_at IS NOT NULL "
                                 "AND substr(check_in_at, 1, 10) >= ? AND substr(check_in_at, 1, 10) <= ?"));
        q.addBindValue(monthStart.toString(Qt::ISODate));
        q.addBindValue(todayDate.toString(Qt::ISODate));
        if (q.exec()) {
            while (q.next()) {
                const QDateTime in = parseDateTime(q.value(0).toString());
                const QDateTime outAt = parseDateTime(q.value(1).toString());
                if (in.isValid() && outAt.isValid()) {
                    totalMinutes += qMax(0, int(in.secsTo(outAt) / 60));
                    ++completed;
                }
            }
        }
    }
    const int avg = completed > 0 ? totalMinutes / completed : 0;
    QVariantMap out;
    out["today"] = countRange(todayDate, todayDate);
    out["week"] = countRange(todayDate.addDays(-6), todayDate);
    out["in_gym"] = inGymCount;
    out["month"] = completed;
    out["avg_minutes"] = avg;
    out["avg_label"] = completed > 0 ? formatDuration(avg) : QStringLiteral("—");
    out["month_name"] = QLocale().toString(todayDate, QStringLiteral("MMMM"));
    return out;
}

QVariantMap Backend::deleteAttendance(int attendanceId) {
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT member_id, check_in_at FROM attendance WHERE id = ?"));
    q.addBindValue(attendanceId);
    if (!q.exec() || !q.next())
        return {{"ok", false}, {"error", tr("That visit no longer exists.")}};
    const int memberId = q.value(0).toInt();
    const QString checkInAt = q.value(1).toString();
    MemberRow m;
    bool refunded = false;

    if (!m_db.transaction())
        return {{"ok", false}, {"error", tr("Could not delete the visit.")}};
    if (fetchMember(memberId, &m) && m.planVisitLimit > 0) {
        const QDate visitDate = parseIsoDate(checkInAt.left(10));
        const QDate periodStart = parseIsoDate(m.periodStart);
        if (visitDate.isValid() && (!periodStart.isValid() || visitDate >= periodStart)) {
            const int current = m.visitsLeft.isNull() ? m.planVisitLimit : m.visitsLeft.toInt();
            if (current < m.planVisitLimit) {
                QSqlQuery update(m_db);
                update.prepare(QStringLiteral("UPDATE members SET visits_left = ?, updated_at = ? WHERE id = ?"));
                update.addBindValue(current + 1);
                update.addBindValue(now().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss")));
                update.addBindValue(memberId);
                if (update.exec())
                    refunded = true;
            }
        }
    }
    QSqlQuery del(m_db);
    del.prepare(QStringLiteral("DELETE FROM attendance WHERE id = ?"));
    del.addBindValue(attendanceId);
    if (!del.exec() || !m_db.commit()) {
        m_db.rollback();
        return {{"ok", false}, {"error", tr("Could not delete the visit.")}};
    }
    emit dataChanged();
    return {{"ok", true}, {"refunded", refunded}};
}
