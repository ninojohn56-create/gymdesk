#include "backend.h"
#include "backend_util.h"
#include "serialreader.h"

#include <QDate>
#include <QLocale>
#include <QRegularExpression>
#include <QSqlError>
#include <QSqlQuery>
#include <QTime>

#include <algorithm>

using namespace gymutil;

// ---------------------------------------------------------------------------
// Member helpers

QVariantMap Backend::summarize(const MemberRow &m) const {
    const bool unlimited = m.planVisitLimit == 0;
    QVariantMap out;
    out["id"] = m.id;
    out["code"] = m.code;
    out["name"] = (m.firstName + QLatin1Char(' ') + m.lastName).trimmed();
    out["first_name"] = m.firstName;
    out["last_name"] = m.lastName;
    out["initials"] = initialsFor(m.firstName, m.lastName);
    out["avatar"] = avatarToken(m.id);
    out["plan_id"] = m.planId;
    out["plan_name"] = m.planName.isEmpty() ? tr("No plan") : m.planName;
    out["plan_color"] = m.planColor.isEmpty() ? QStringLiteral("accent") : m.planColor;
    out["status"] = effectiveStatus(m);
    out["db_status"] = m.dbStatus;
    out["days_left"] = daysLeft(m);
    out["expires_on"] = m.expiresOn;
    out["expires_label"] = m.expiresOn.isEmpty() ? QString() : dateLabel(m.expiresOn);
    out["joined_on"] = m.joinedOn;
    out["unlimited"] = unlimited;
    out["visits_left"] = unlimited ? -1 : (m.visitsLeft.isNull() ? m.planVisitLimit : m.visitsLeft.toInt());
    out["visit_limit"] = m.planVisitLimit;
    out["card_uid"] = m.cardUid;
    out["has_card"] = !m.cardUid.isEmpty();
    out["email"] = m.email;
    out["phone"] = m.phone;
    return out;
}

QVariantMap Backend::memberMap(const MemberRow &m, bool withDetail) const {
    QVariantMap out = summarize(m);
    out["email"] = m.email;
    out["phone"] = m.phone;
    out["address"] = m.address;
    out["birth_date"] = m.birthDate;
    out["emergency_name"] = m.emergencyName;
    out["emergency_phone"] = m.emergencyPhone;
    out["notes"] = m.notes;
    out["period_start"] = m.periodStart;
    out["period_start_label"] = m.periodStart.isEmpty() ? QString() : dateLabel(m.periodStart);
    out["joined_label"] = m.joinedOn.isEmpty() ? QString() : dateLabel(m.joinedOn);
    out["frozen_on"] = m.frozenOn;
    out["plan_price_cents"] = m.planPriceCents;
    out["plan_price_label"] = money(m.planPriceCents);
    out["plan_duration_days"] = m.planDurationDays;
    out["has_expiry"] = !m.expiresOn.isEmpty();
    out["created_at"] = m.createdAt;

    const QDate todayDate = this->todayDate();
    const QDate joined = QDate::fromString(m.joinedOn, Qt::ISODate);
    out["since_label"] = joined.isValid() ? QLocale().toString(joined, QStringLiteral("MMM yyyy")) : QString();

    // Days through the current period, clamped for early renewals and freezes.
    double progress = 0.0;
    if (!m.expiresOn.isEmpty() && m.planDurationDays > 0) {
        const int left = daysLeft(m);
        progress = double(m.planDurationDays - left) / m.planDurationDays;
        progress = qBound(0.0, progress, 1.0);
    }
    out["progress"] = progress;

    const QString monthPrefix = todayDate.toString(QStringLiteral("yyyy-MM"));
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COUNT(*) FROM attendance WHERE member_id = ? AND substr(check_in_at, 1, 7) = ?"));
        q.addBindValue(m.id);
        q.addBindValue(monthPrefix);
        out["visits_this_month"] = q.exec() && q.next() ? q.value(0).toInt() : 0;
    }
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COUNT(*) FROM attendance WHERE member_id = ?"));
        q.addBindValue(m.id);
        out["total_visits"] = q.exec() && q.next() ? q.value(0).toInt() : 0;
    }
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT COALESCE(SUM(amount_cents), 0) FROM payments WHERE member_id = ?"));
        q.addBindValue(m.id);
        const int cents = q.exec() && q.next() ? q.value(0).toInt() : 0;
        out["total_paid_cents"] = cents;
        out["total_paid_label"] = money(cents);
    }
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT check_in_at FROM attendance WHERE member_id = ? ORDER BY check_in_at DESC LIMIT 1"));
        q.addBindValue(m.id);
        QString label;
        if (q.exec() && q.next()) {
            const QDateTime at = parseDateTime(q.value(0).toString());
            if (at.isValid()) {
                const QString day = dateLabel(at.date().toString(Qt::ISODate));
                label = day + QStringLiteral(" · ") + QLocale().toString(at.time(), QLocale::ShortFormat);
                out["last_visit_at"] = q.value(0).toString();
            }
        }
        out["last_visit_label"] = label;
    }
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT id, check_in_at FROM attendance WHERE member_id = ? AND check_out_at IS NULL ORDER BY check_in_at DESC LIMIT 1"));
        q.addBindValue(m.id);
        const bool open = q.exec() && q.next();
        out["in_gym"] = open;
        out["open_attendance_id"] = open ? q.value(0).toInt() : 0;
        if (open) {
            const QDateTime at = parseDateTime(q.value(1).toString());
            out["in_gym_since_label"] = at.isValid() ? formatDuration(qMax(0, int(at.secsTo(now()) / 60))) : QString();
        }
    }

    if (withDetail) {
        QVariantList visits;
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT id, check_in_at, check_out_at, method FROM attendance WHERE member_id = ? ORDER BY check_in_at DESC LIMIT 5"));
        q.addBindValue(m.id);
        if (q.exec()) {
            while (q.next()) {
                const QDateTime in = parseDateTime(q.value(1).toString());
                const QDateTime outTime = parseDateTime(q.value(2).toString());
                const bool open = !outTime.isValid();
                QVariantMap row;
                row["id"] = q.value(0).toInt();
                row["date_label"] = dateLabel(in.date().toString(Qt::ISODate));
                row["time_in_label"] = QLocale().toString(in.time(), QLocale::ShortFormat);
                row["time_out_label"] = open ? QString() : QLocale().toString(outTime.time(), QLocale::ShortFormat);
                row["duration_label"] = open ? tr("In the gym") : formatDuration(qMax(0, int(in.secsTo(outTime) / 60)));
                row["open"] = open;
                row["method"] = q.value(3).toString();
                visits.append(row);
            }
        }
        out["recent_visits"] = visits;

        QVariantList pays;
        QSqlQuery pq(m_db);
        pq.prepare(QStringLiteral("SELECT pay.id, pay.paid_on, pay.amount_cents, pay.method, pay.note, COALESCE(pl.name, '') "
                                  "FROM payments pay LEFT JOIN plans pl ON pl.id = pay.plan_id "
                                  "WHERE pay.member_id = ? ORDER BY pay.paid_on DESC, pay.id DESC LIMIT 5"));
        pq.addBindValue(m.id);
        if (pq.exec()) {
            while (pq.next()) {
                QVariantMap row;
                row["id"] = pq.value(0).toInt();
                row["date_label"] = dateLabel(pq.value(1).toString());
                row["amount_label"] = money(pq.value(2).toInt());
                row["method"] = pq.value(3).toString();
                row["note"] = pq.value(4).toString();
                row["plan_name"] = pq.value(5).toString();
                pays.append(row);
            }
        }
        out["recent_payments"] = pays;
    }
    return out;
}

QVariantList Backend::memberRows(const QString &query, const QString &filter) const {
    QVariantList out;
    if (!m_db.isOpen())
        return out;
    QString sql = memberSelect();
    const QString needle = query.trimmed();
    if (!needle.isEmpty())
        sql += QStringLiteral("WHERE LOWER(m.first_name || ' ' || m.last_name || ' ' || m.member_code || ' ' || "
                              "COALESCE(m.card_uid, '') || ' ' || m.email || ' ' || m.phone) LIKE ? ESCAPE '\\' ");
    sql += QStringLiteral("ORDER BY m.last_name COLLATE NOCASE, m.first_name COLLATE NOCASE, m.id");

    QSqlQuery q(m_db);
    q.prepare(sql);
    if (!needle.isEmpty())
        q.addBindValue(QStringLiteral("%") + escapeLike(needle.toLower()) + QStringLiteral("%"));
    if (!q.exec())
        return out;

    const QString wanted = filter.isEmpty() ? QStringLiteral("all") : filter;
    QList<MemberRow> rows;
    while (q.next()) {
        const MemberRow m = memberFromRow(q);
        if (wanted == QStringLiteral("all") || effectiveStatus(m) == wanted)
            rows.append(m);
    }
    if (wanted == QStringLiteral("expiring")) {
        std::sort(rows.begin(), rows.end(), [](const MemberRow &a, const MemberRow &b) {
            if (a.expiresOn != b.expiresOn)
                return a.expiresOn < b.expiresOn;
            return a.id < b.id;
        });
    } else if (wanted == QStringLiteral("expired")) {
        std::sort(rows.begin(), rows.end(), [](const MemberRow &a, const MemberRow &b) {
            if (a.expiresOn != b.expiresOn)
                return a.expiresOn > b.expiresOn;
            return a.id < b.id;
        });
    }
    out.reserve(rows.size());
    for (const MemberRow &m : rows)
        out.append(memberMap(m, false));
    return out;
}

bool Backend::fetchMember(int id, MemberRow *out) const {
    if (!m_db.isOpen())
        return false;
    const auto row = readMemberQuery(m_db, memberSelect() + QStringLiteral("WHERE m.id = ?"), {id});
    if (!row)
        return false;
    if (out)
        *out = *row;
    return true;
}

bool Backend::fetchMemberByCard(const QString &cardUid, MemberRow *out) const {
    if (!m_db.isOpen() || cardUid.isEmpty())
        return false;
    const auto row = readMemberQuery(m_db, memberSelect() + QStringLiteral("WHERE m.card_uid = ?"), {cardUid});
    if (!row)
        return false;
    if (out)
        *out = *row;
    return true;
}

bool Backend::fetchPlan(int id, QVariantMap *out) const {
    if (!m_db.isOpen())
        return false;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT id, name, description, price_cents, duration_days, visit_limit, color, active, created_at "
                             "FROM plans WHERE id = ?"));
    q.addBindValue(id);
    if (!q.exec() || !q.next())
        return false;
    QVariantMap p;
    p["id"] = q.value(0).toInt();
    p["name"] = q.value(1).toString();
    p["description"] = q.value(2).toString();
    p["price_cents"] = q.value(3).toInt();
    p["price_label"] = money(q.value(3).toInt());
    p["plain_price"] = plainMoney(q.value(3).toInt());
    p["duration_days"] = q.value(4).toInt();
    p["visit_limit"] = q.value(5).toInt();
    p["unlimited"] = q.value(5).toInt() == 0;
    p["color"] = q.value(6).toString();
    p["active"] = q.value(7).toInt() != 0;
    p["created_at"] = q.value(8).toString();
    if (out)
        *out = p;
    return true;
}

QVariantList Backend::members(const QString &query, const QString &filter) {
    return memberRows(query, filter);
}

QVariantMap Backend::member(int id) {
    MemberRow m;
    if (!fetchMember(id, &m))
        return {};
    return memberMap(m, true);
}

QVariantMap Backend::saveMember(const QVariantMap &data) {
    const int id = data.value("id", 0).toInt();
    const QString first = data.value("first_name").toString().trimmed();
    const QString last = data.value("last_name").toString().trimmed();
    const QString email = data.value("email").toString().trimmed();
    const QString phone = data.value("phone").toString().trimmed();
    const QString address = data.value("address").toString().trimmed();
    const QString birth = data.value("birth_date").toString().trimmed();
    const QString emergencyName = data.value("emergency_name").toString().trimmed();
    const QString emergencyPhone = data.value("emergency_phone").toString().trimmed();
    const QString notes = data.value("notes").toString().trimmed();
    const QString card = SerialRfidReader::normalizeUid(data.value("card_uid").toString());

    if (first.isEmpty() || last.isEmpty())
        return {{"ok", false}, {"error", tr("First and last name are required.")}};
    if (first.size() > 60 || last.size() > 60)
        return {{"ok", false}, {"error", tr("Names can be at most 60 characters.")}};
    if (!email.isEmpty()) {
        static const QRegularExpression emailPattern(QStringLiteral("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$"));
        if (!emailPattern.match(email).hasMatch())
            return {{"ok", false}, {"error", tr("Enter a valid email address.")}};
    }
    if (phone.size() > 40 || emergencyPhone.size() > 40)
        return {{"ok", false}, {"error", tr("Phone numbers are too long.")}};
    if (!birth.isEmpty()) {
        const QDate date = parseIsoDate(birth);
        if (!date.isValid() || date > todayDate())
            return {{"ok", false}, {"error", tr("Enter the birth date as YYYY-MM-DD.")}};
    }
    if (notes.size() > 1000)
        return {{"ok", false}, {"error", tr("Notes can be at most 1000 characters.")}};
    if (!card.isEmpty() && card.size() < 4)
        return {{"ok", false}, {"error", tr("A card ID must be at least 4 characters.")}};
    if (!card.isEmpty()) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT id, first_name, last_name FROM members WHERE card_uid = ? AND id != ?"));
        q.addBindValue(card);
        q.addBindValue(id);
        if (q.exec() && q.next())
            return {{"ok", false},
                    {"error", tr("This card is already assigned to %1.").arg(q.value(1).toString() + QLatin1Char(' ') + q.value(2).toString())}};
    }

    const QVariant cardBind = card.isEmpty() ? QVariant() : QVariant(card);
    const QString nowStr = now().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));

    if (id > 0) {
        MemberRow existing;
        if (!fetchMember(id, &existing))
            return {{"ok", false}, {"error", tr("That member no longer exists.")}};
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("UPDATE members SET first_name = ?, last_name = ?, email = ?, phone = ?, address = ?, "
                                 "birth_date = ?, emergency_name = ?, emergency_phone = ?, notes = ?, card_uid = ?, updated_at = ? "
                                 "WHERE id = ?"));
        q.addBindValue(textValue(first));
        q.addBindValue(textValue(last));
        q.addBindValue(textValue(email));
        q.addBindValue(textValue(phone));
        q.addBindValue(textValue(address));
        q.addBindValue(textValue(birth));
        q.addBindValue(textValue(emergencyName));
        q.addBindValue(textValue(emergencyPhone));
        q.addBindValue(textValue(notes));
        q.addBindValue(cardBind);
        q.addBindValue(nowStr);
        q.addBindValue(id);
        if (!q.exec()) {
            qWarning("GymDesk: update member failed: %s", qPrintable(q.lastError().text()));
            return {{"ok", false}, {"error", tr("Could not save the member.")}};
        }
        emit dataChanged();
        return {{"ok", true}, {"id", id}};
    }

    const int planId = data.value("plan_id", 0).toInt();
    QVariantMap plan;
    if (!fetchPlan(planId, &plan))
        return {{"ok", false}, {"error", tr("Choose a membership plan.")}};
    const QString joinedRaw = data.value("joined_on").toString().trimmed();
    const QDate joined = joinedRaw.isEmpty() ? todayDate() : parseIsoDate(joinedRaw);
    if (!joined.isValid())
        return {{"ok", false}, {"error", tr("Enter the join date as YYYY-MM-DD.")}};
    if (joined > todayDate().addYears(1))
        return {{"ok", false}, {"error", tr("The join date is too far in the future.")}};
    const int duration = plan.value("duration_days").toInt();
    const QDate expires = joined.addDays(duration);
    const int limit = plan.value("visit_limit").toInt();

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("INSERT INTO members(member_code, first_name, last_name, email, phone, address, birth_date, "
                             "emergency_name, emergency_phone, notes, plan_id, status, joined_on, period_start, expires_on, "
                             "visits_left, card_uid, created_at, updated_at) "
                             "VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?, ?, ?, ?, ?)"));
    q.addBindValue(nextMemberCode());
    q.addBindValue(textValue(first));
    q.addBindValue(textValue(last));
    q.addBindValue(textValue(email));
    q.addBindValue(textValue(phone));
    q.addBindValue(textValue(address));
    q.addBindValue(textValue(birth));
    q.addBindValue(textValue(emergencyName));
    q.addBindValue(textValue(emergencyPhone));
    q.addBindValue(textValue(notes));
    q.addBindValue(planId);
    q.addBindValue(joined.toString(Qt::ISODate));
    q.addBindValue(joined.toString(Qt::ISODate));
    q.addBindValue(expires.toString(Qt::ISODate));
    q.addBindValue(limit > 0 ? QVariant(limit) : QVariant());
    q.addBindValue(cardBind);
    q.addBindValue(nowStr);
    q.addBindValue(nowStr);
    if (!q.exec()) {
        qWarning("GymDesk: insert member failed: %s", qPrintable(q.lastError().text()));
        return {{"ok", false}, {"error", tr("Could not save the member.")}};
    }
    const int newId = q.lastInsertId().toInt();
    emit dataChanged();
    return {{"ok", true}, {"id", newId}};
}

QVariantMap Backend::deleteMember(int id) {
    MemberRow m;
    if (!fetchMember(id, &m))
        return {{"ok", false}, {"error", tr("That member no longer exists.")}};
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("DELETE FROM members WHERE id = ?"));
    q.addBindValue(id);
    if (!q.exec())
        return {{"ok", false}, {"error", tr("Could not delete the member.")}};
    emit dataChanged();
    return {{"ok", true}};
}

QVariantMap Backend::setMembershipStatus(int id, const QString &action) {
    MemberRow m;
    if (!fetchMember(id, &m))
        return {{"ok", false}, {"error", tr("That member no longer exists.")}};
    const QString nowStr = now().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    const QDate todayDate = this->todayDate();
    QSqlQuery q(m_db);

    if (action == QStringLiteral("freeze")) {
        const QString status = effectiveStatus(m);
        if (status == QStringLiteral("frozen"))
            return {{"ok", false}, {"error", tr("This membership is already frozen.")}};
        if (status != QStringLiteral("active") && status != QStringLiteral("expiring"))
            return {{"ok", false}, {"error", tr("Only an active membership can be frozen. Renew it first.")}};
        q.prepare(QStringLiteral("UPDATE members SET status = 'frozen', frozen_on = ?, updated_at = ? WHERE id = ?"));
        q.addBindValue(todayDate.toString(Qt::ISODate));
        q.addBindValue(nowStr);
        q.addBindValue(id);
    } else if (action == QStringLiteral("unfreeze")) {
        if (m.dbStatus != QStringLiteral("frozen"))
            return {{"ok", false}, {"error", tr("This membership is not frozen.")}};
        const QDate frozen = parseIsoDate(m.frozenOn);
        const int paused = frozen.isValid() ? qMax(0, int(frozen.daysTo(todayDate))) : 0;
        QString newExpiry = m.expiresOn;
        QString newStart = m.periodStart;
        const QDate expiry = parseIsoDate(m.expiresOn);
        if (expiry.isValid())
            newExpiry = expiry.addDays(paused).toString(Qt::ISODate);
        const QDate start = parseIsoDate(m.periodStart);
        if (start.isValid())
            newStart = start.addDays(paused).toString(Qt::ISODate);
        q.prepare(QStringLiteral("UPDATE members SET status = 'active', frozen_on = NULL, expires_on = ?, period_start = ?, updated_at = ? WHERE id = ?"));
        q.addBindValue(newExpiry.isEmpty() ? QVariant() : QVariant(newExpiry));
        q.addBindValue(newStart.isEmpty() ? QVariant() : QVariant(newStart));
        q.addBindValue(nowStr);
        q.addBindValue(id);
    } else if (action == QStringLiteral("cancel")) {
        if (m.dbStatus == QStringLiteral("cancelled"))
            return {{"ok", false}, {"error", tr("This membership is already cancelled.")}};
        q.prepare(QStringLiteral("UPDATE members SET status = 'cancelled', frozen_on = NULL, updated_at = ? WHERE id = ?"));
        q.addBindValue(nowStr);
        q.addBindValue(id);
    } else if (action == QStringLiteral("reactivate")) {
        if (m.dbStatus != QStringLiteral("cancelled"))
            return {{"ok", false}, {"error", tr("Only a cancelled membership can be reactivated.")}};
        q.prepare(QStringLiteral("UPDATE members SET status = 'active', frozen_on = NULL, updated_at = ? WHERE id = ?"));
        q.addBindValue(nowStr);
        q.addBindValue(id);
    } else {
        return {{"ok", false}, {"error", tr("Unknown membership action.")}};
    }

    if (!q.exec())
        return {{"ok", false}, {"error", tr("Could not update the membership.")}};
    MemberRow updated;
    fetchMember(id, &updated);
    emit dataChanged();
    return {{"ok", true}, {"status", effectiveStatus(updated)}};
}

// ---------------------------------------------------------------------------
// Plans

QVariantList Backend::allPlans() const {
    QVariantList out;
    if (!m_db.isOpen())
        return out;
    const QDate todayDate = this->todayDate();
    const QDate monthStart(todayDate.year(), todayDate.month(), 1);
    const QDate monthEnd = monthStart.addMonths(1).addDays(-1);
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT p.id, p.name, p.description, p.price_cents, p.duration_days, p.visit_limit, p.color, p.active, p.created_at, "
        "(SELECT COUNT(*) FROM members m WHERE m.plan_id = p.id AND m.status IN ('active', 'frozen') "
        " AND (m.expires_on IS NULL OR m.expires_on >= ?)), "
        "(SELECT COUNT(*) FROM members m WHERE m.plan_id = p.id AND m.status != 'cancelled'), "
        "(SELECT COALESCE(SUM(pay.amount_cents), 0) FROM payments pay WHERE pay.plan_id = p.id AND pay.paid_on >= ? AND pay.paid_on <= ?) "
        "FROM plans p ORDER BY p.active DESC, p.price_cents ASC, p.id ASC"));
    q.addBindValue(todayDate.toString(Qt::ISODate));
    q.addBindValue(monthStart.toString(Qt::ISODate));
    q.addBindValue(monthEnd.toString(Qt::ISODate));
    if (!q.exec())
        return out;
    while (q.next()) {
        QVariantMap p;
        p["id"] = q.value(0).toInt();
        p["name"] = q.value(1).toString();
        p["description"] = q.value(2).toString();
        p["price_cents"] = q.value(3).toInt();
        p["price_label"] = money(q.value(3).toInt());
        p["plain_price"] = plainMoney(q.value(3).toInt());
        p["duration_days"] = q.value(4).toInt();
        p["visit_limit"] = q.value(5).toInt();
        p["unlimited"] = q.value(5).toInt() == 0;
        p["color"] = q.value(6).toString();
        p["active"] = q.value(7).toInt() != 0;
        p["created_at"] = q.value(8).toString();
        p["active_count"] = q.value(9).toInt();
        p["member_count"] = q.value(10).toInt();
        p["month_revenue_cents"] = q.value(11).toInt();
        p["month_revenue_label"] = money(q.value(11).toInt());
        out.append(p);
    }
    return out;
}

QVariantList Backend::plans(bool includeArchived) {
    QVariantList all = allPlans();
    if (includeArchived)
        return all;
    QVariantList out;
    for (const QVariant &v : all)
        if (v.toMap().value("active").toBool())
            out.append(v);
    return out;
}

QVariantMap Backend::savePlan(const QVariantMap &data) {
    const int id = data.value("id", 0).toInt();
    const QString name = data.value("name").toString().trimmed();
    const QString description = data.value("description").toString().trimmed();
    const int duration = data.value("duration_days", 30).toInt();
    const int visitLimit = data.value("visit_limit", 0).toInt();
    const QString color = data.value("color", QStringLiteral("accent")).toString();
    const bool active = data.value("active", true).toBool();

    if (name.isEmpty() || name.size() > 60)
        return {{"ok", false}, {"error", tr("Enter a plan name of up to 60 characters.")}};
    if (description.size() > 300)
        return {{"ok", false}, {"error", tr("The description can be at most 300 characters.")}};
    if (duration < 1 || duration > 3650)
        return {{"ok", false}, {"error", tr("Duration must be between 1 and 3650 days.")}};
    if (visitLimit < 0 || visitLimit > 100000)
        return {{"ok", false}, {"error", tr("Visit limit must be zero (unlimited) or a positive number.")}};

    int cents = 0;
    if (data.contains("price")) {
        if (!parseMoney(data.value("price").toString(), currencySymbol(), &cents))
            return {{"ok", false}, {"error", tr("Enter a valid price, like 49 or 49.50.")}};
    } else {
        cents = data.value("price_cents", 0).toInt();
        if (cents < 0)
            return {{"ok", false}, {"error", tr("Enter a valid price, like 49 or 49.50.")}};
    }

    const QString safeColor = planColors().contains(color) ? color : QStringLiteral("accent");
    QSqlQuery q(m_db);
    if (id > 0) {
        QVariantMap existing;
        if (!fetchPlan(id, &existing))
            return {{"ok", false}, {"error", tr("That plan no longer exists.")}};
        q.prepare(QStringLiteral("UPDATE plans SET name = ?, description = ?, price_cents = ?, duration_days = ?, "
                                 "visit_limit = ?, color = ?, active = ? WHERE id = ?"));
        q.addBindValue(name);
        q.addBindValue(description);
        q.addBindValue(cents);
        q.addBindValue(duration);
        q.addBindValue(visitLimit);
        q.addBindValue(safeColor);
        q.addBindValue(active ? 1 : 0);
        q.addBindValue(id);
        if (!q.exec())
            return {{"ok", false}, {"error", tr("Could not save the plan.")}};
        emit dataChanged();
        return {{"ok", true}, {"id", id}};
    }

    q.prepare(QStringLiteral("INSERT INTO plans(name, description, price_cents, duration_days, visit_limit, color, active, created_at) "
                             "VALUES(?, ?, ?, ?, ?, ?, ?, ?)"));
    q.addBindValue(name);
    q.addBindValue(description);
    q.addBindValue(cents);
    q.addBindValue(duration);
    q.addBindValue(visitLimit);
    q.addBindValue(safeColor);
    q.addBindValue(active ? 1 : 0);
    q.addBindValue(now().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss")));
    if (!q.exec())
        return {{"ok", false}, {"error", tr("Could not save the plan.")}};
    const int newId = q.lastInsertId().toInt();
    emit dataChanged();
    return {{"ok", true}, {"id", newId}};
}

QVariantMap Backend::setPlanArchived(int id, bool archived) {
    QVariantMap plan;
    if (!fetchPlan(id, &plan))
        return {{"ok", false}, {"error", tr("That plan no longer exists.")}};
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("UPDATE plans SET active = ? WHERE id = ?"));
    q.addBindValue(archived ? 0 : 1);
    q.addBindValue(id);
    if (!q.exec())
        return {{"ok", false}, {"error", tr("Could not update the plan.")}};
    emit dataChanged();
    return {{"ok", true}};
}
