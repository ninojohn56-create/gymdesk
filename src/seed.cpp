#include "backend.h"
#include "backend_util.h"

#include <QDate>
#include <QDateTime>
#include <QRandomGenerator>
#include <QSet>
#include <QSqlError>
#include <QSqlQuery>
#include <QTime>

using namespace gymutil;

namespace {

struct SeedPlan {
    const char *name;
    const char *description;
    int priceCents;
    int durationDays;
    int visitLimit;
    const char *color;
};

const SeedPlan kPlans[] = {
    {"Monthly", "Unlimited access, month to month.", 4900, 30, 0, "accent"},
    {"Quarterly", "Three months of unlimited training.", 12900, 90, 0, "blue"},
    {"Annual", "The best value for committed members.", 39900, 365, 0, "green"},
    {"Student Monthly", "Discounted monthly membership for students.", 3500, 30, 0, "magenta"},
    {"Day Pass", "Full access for a single day.", 1500, 1, 1, "yellow"},
};

struct SeedMember {
    const char *first;
    const char *last;
    const char *plan;
    int extraCycles;
    int remainingDays;
    const char *dbStatus;
    const char *card;
    const char *notes;
};

const SeedMember kMembers[] = {
    {"Maya", "Patel", "Monthly", 1, 4, "active", "0004182736", "Prefers morning sessions. Training for a half marathon."},
    {"Jordan", "Ellis", "Annual", 0, 252, "active", "0005291047", ""},
    {"Sofia", "Ramirez", "Quarterly", 1, 20, "active", "0006374821", "Corporate wellness member."},
    {"Marcus", "Chen", "Monthly", 0, 19, "active", "0007418293", ""},
    {"Aisha", "Thompson", "Student Monthly", 2, -15, "active", "0008529471", "Student at State College."},
    {"Liam", "O'Connor", "Monthly", 1, 1, "active", "0009638512", ""},
    {"Priya", "Nair", "Annual", 0, 160, "active", "0001746298", ""},
    {"Noah", "Williams", "Monthly", 1, -24, "active", "C4A9F203", ""},
    {"Emma", "Larsson", "Quarterly", 2, 5, "active", "0002864719", "Interested in personal training."},
    {"Daniel", "Okafor", "Monthly", 0, 17, "active", "0003975620", ""},
    {"Chloe", "Dubois", "Student Monthly", 1, 22, "active", "0004086731", ""},
    {"Ethan", "Brooks", "Annual", 1, 300, "active", "D91E4A7C", "Powerlifting club."},
    {"Hana", "Sato", "Monthly", 2, 8, "active", "", "Needs a card printed."},
    {"Lucas", "Moreau", "Quarterly", 0, 63, "active", "7B2E9D41", ""},
    {"Zoe", "Carter", "Monthly", 0, 6, "active", "0006249753", ""},
    {"Ibrahim", "Hassan", "Annual", 0, 98, "active", "0007350864", ""},
    {"Freya", "Nilsson", "Student Monthly", 0, 12, "active", "0008461975", ""},
    {"Mateo", "Silva", "Monthly", 3, 11, "frozen", "0009572086", "Frozen while travelling for work."},
    {"Olivia", "Bennett", "Quarterly", 1, 37, "active", "2C8F5E19", ""},
    {"Kwame", "Mensah", "Monthly", 1, -3, "active", "0001683197", ""},
    {"Yuki", "Tanaka", "Annual", 2, 190, "active", "0002794208", ""},
    {"Isla", "Murphy", "Student Monthly", 0, -8, "active", "0003815319", ""},
    {"Omar", "Farouk", "Monthly", 0, 25, "active", "0004926420", ""},
    {"Grace", "Kim", "Quarterly", 0, 75, "active", "", "Card not issued yet."},
    {"Leo", "Fischer", "Monthly", 2, 13, "frozen", "8E1A6C52", "Recovering from a knee injury."},
    {"Amara", "Adeyemi", "Annual", 1, 12, "active", "0007250753", ""},
    {"Ben", "Carter", "Day Pass", 0, 0, "active", "0008361864", "Day pass from the front desk."},
    {"Nina", "Petrova", "Quarterly", 2, 44, "cancelled", "0009472975", "Moved to another city."},
    {"Theo", "Laurent", "Monthly", 0, 3, "active", "0001584086", ""},
    {"Sam", "Rivera", "Monthly", 1, 9, "active", "0002695197", ""},
};

QString slug(const QString &text) {
    QString out;
    for (const QChar c : text) {
        if (c.isLetterOrNumber())
            out.append(c.toLower());
    }
    return out;
}

QString paymentMethod(QRandomGenerator &rng) {
    const int roll = rng.bounded(100);
    if (roll < 46)
        return QStringLiteral("card");
    if (roll < 72)
        return QStringLiteral("cash");
    return QStringLiteral("bank_transfer");
}

} // namespace

void Backend::seedPlans() {
    for (const SeedPlan &p : kPlans) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("INSERT INTO plans(name, description, price_cents, duration_days, visit_limit, color, active, created_at) "
                                 "VALUES(?, ?, ?, ?, ?, ?, 1, ?)"));
        q.addBindValue(QString::fromLatin1(p.name));
        q.addBindValue(QString::fromLatin1(p.description));
        q.addBindValue(p.priceCents);
        q.addBindValue(p.durationDays);
        q.addBindValue(p.visitLimit);
        q.addBindValue(QString::fromLatin1(p.color));
        q.addBindValue(now().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss")));
        if (!q.exec())
            qWarning("GymDesk: could not seed a plan: %s", qPrintable(q.lastError().text()));
    }
}

void Backend::seedDemo() {
    if (!m_db.transaction()) {
        qWarning("GymDesk: could not start the demo seed transaction");
        return;
    }
    seedPlans();
    seedDemoMembers();
    if (!m_db.commit())
        qWarning("GymDesk: could not commit the demo seed transaction");
}

void Backend::seedDemoMembers() {
    QHash<QString, int> planIds;
    {
        QSqlQuery q(m_db);
        if (q.exec(QStringLiteral("SELECT id, name FROM plans"))) {
            while (q.next())
                planIds.insert(q.value(1).toString(), q.value(0).toInt());
        }
    }

    const QDate todayDate = this->todayDate();
    const QDateTime nowAt = now();
    const QString nowStr = nowAt.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    QRandomGenerator rng(0x51A7C0DE);

    struct MemberSeedInfo {
        int id;
        QString dbStatus;
        QString joinedOn;
        QString expiresOn;
        QString periodStart;
        int extraCycles;
        int remaining;
        int visitLimit;
        int durationDays;
        int priceCents;
        QString planName;
        QString frozenOn;
    };
    QList<MemberSeedInfo> seeded;

    int index = 0;
    for (const SeedMember &sm : kMembers) {
        const QString first = QString::fromLatin1(sm.first);
        const QString last = QString::fromLatin1(sm.last);
        const QString planName = QString::fromLatin1(sm.plan);
        const int planId = planIds.value(planName);
        QSqlQuery pq(m_db);
        pq.prepare(QStringLiteral("SELECT name, price_cents, duration_days, visit_limit FROM plans WHERE id = ?"));
        pq.addBindValue(planId);
        if (!pq.exec() || !pq.next())
            continue;
        const int priceCents = pq.value(1).toInt();
        const int duration = pq.value(2).toInt();
        const int visitLimit = pq.value(3).toInt();

        const int cycles = 1 + sm.extraCycles;
        const QDate expiryDate = todayDate.addDays(sm.remainingDays);
        const QDate joinedDate = expiryDate.addDays(-cycles * duration);
        const QDate periodStart = expiryDate.addDays(-duration);
        const bool expired = sm.remainingDays < 0;
        const int paidPeriods = cycles - (expired ? 1 : 0);
        const QString card = QString::fromLatin1(sm.card);
        const QString frozenOn = QString::fromLatin1(sm.dbStatus) == QStringLiteral("frozen")
                                     ? todayDate.addDays(-(4 + (index % 5))).toString(Qt::ISODate)
                                     : QString();
        const QString email = slug(first) + QLatin1Char('.') + slug(last) + QStringLiteral("@example.com");
        const QString phone = QStringLiteral("(555) 010-%1").arg(1000 + index * 37 + 11);
        const QString emergencyName = QStringLiteral("Jamie ") + last;
        const QString emergencyPhone = QStringLiteral("(555) 019-%1").arg(2000 + index * 41 + 7);
        const QString address = (index % 3 == 0) ? QStringLiteral("%1 Cedar Lane, Springfield").arg(100 + index * 13) : QString();
        const QString birth = (index % 4 == 0) ? QDate(1988 + (index % 12), 1 + (index % 12), 1 + (index % 27)).toString(Qt::ISODate) : QString();

        QSqlQuery q(m_db);
        q.prepare(QStringLiteral(
            "INSERT INTO members(member_code, first_name, last_name, email, phone, address, birth_date, emergency_name, "
            "emergency_phone, notes, plan_id, status, joined_on, period_start, expires_on, frozen_on, visits_left, card_uid, "
            "created_at, updated_at) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"));
        q.addBindValue(QStringLiteral("GD-%1").arg(index + 1, 4, 10, QLatin1Char('0')));
        q.addBindValue(textValue(first));
        q.addBindValue(textValue(last));
        q.addBindValue(textValue(email));
        q.addBindValue(textValue(phone));
        q.addBindValue(textValue(address));
        q.addBindValue(textValue(birth));
        q.addBindValue(textValue(emergencyName));
        q.addBindValue(textValue(emergencyPhone));
        q.addBindValue(textValue(QString::fromLatin1(sm.notes)));
        q.addBindValue(planId);
        q.addBindValue(QString::fromLatin1(sm.dbStatus));
        q.addBindValue(joinedDate.toString(Qt::ISODate));
        q.addBindValue(periodStart.toString(Qt::ISODate));
        q.addBindValue(expiryDate.toString(Qt::ISODate));
        q.addBindValue(frozenOn.isEmpty() ? QVariant() : QVariant(frozenOn));
        q.addBindValue(visitLimit > 0 ? QVariant(visitLimit) : QVariant());
        q.addBindValue(card.isEmpty() ? QVariant() : QVariant(card));
        q.addBindValue(joinedDate.toString(Qt::ISODate) + QStringLiteral(" 09:00:00"));
        q.addBindValue(nowStr);
        if (!q.exec()) {
            qWarning("GymDesk: could not seed member %s: %s", qPrintable(first), qPrintable(q.lastError().text()));
            continue;
        }
        const int memberId = q.lastInsertId().toInt();
        seeded.append({memberId, QString::fromLatin1(sm.dbStatus), joinedDate.toString(Qt::ISODate),
                       expiryDate.toString(Qt::ISODate), periodStart.toString(Qt::ISODate), sm.extraCycles, sm.remainingDays,
                       visitLimit, duration, priceCents, planName, frozenOn});

        // Payments for every period that was actually paid.
        for (int period = 0; period < paidPeriods; ++period) {
            const QDate payDate = joinedDate.addDays(period * duration);
            QSqlQuery pay(m_db);
            pay.prepare(QStringLiteral("INSERT INTO payments(member_id, plan_id, amount_cents, method, paid_on, note, applied, created_at) "
                                       "VALUES(?, ?, ?, ?, ?, ?, 1, ?)"));
            pay.addBindValue(memberId);
            pay.addBindValue(planId);
            pay.addBindValue(priceCents);
            pay.addBindValue(paymentMethod(rng));
            pay.addBindValue(payDate.toString(Qt::ISODate));
            pay.addBindValue(period == 0 ? QStringLiteral("Initial sign-up") : QStringLiteral("Membership renewal"));
            pay.addBindValue(payDate.toString(Qt::ISODate) + QStringLiteral(" 10:15:00"));
            if (!pay.exec())
                qWarning("GymDesk: could not seed a payment: %s", qPrintable(pay.lastError().text()));
        }
        ++index;
    }

    // A few extra purchases this month (never applied to membership dates) so
    // revenue is meaningful even on the first day of a month.
    {
        QDate monthStart(todayDate.year(), todayDate.month(), 1);
        auto addExtra = [&](int memberIndex, int cents, const QString &note, const QDate &date, const QString &method) {
            if (memberIndex < 0 || memberIndex >= seeded.size())
                return;
            QSqlQuery pay(m_db);
            pay.prepare(QStringLiteral("INSERT INTO payments(member_id, plan_id, amount_cents, method, paid_on, note, applied, created_at) "
                                       "VALUES(?, NULL, ?, ?, ?, ?, 0, ?)"));
            pay.addBindValue(seeded.at(memberIndex).id);
            pay.addBindValue(cents);
            pay.addBindValue(method);
            pay.addBindValue(date.toString(Qt::ISODate));
            pay.addBindValue(note);
            pay.addBindValue(date.toString(Qt::ISODate) + QStringLiteral(" 16:40:00"));
            pay.exec();
        };
        addExtra(0, 3500, QStringLiteral("Personal training session"), todayDate, QStringLiteral("card"));
        addExtra(9, 1500, QStringLiteral("Guest pass"), todayDate, QStringLiteral("cash"));
        addExtra(1, 4500, QStringLiteral("Personal training session"), monthStart.addDays(rng.bounded(qMax(1, int(monthStart.daysTo(todayDate) + 1)))), QStringLiteral("card"));
        addExtra(6, 2500, QStringLiteral("Guest pass"), monthStart.addDays(rng.bounded(qMax(1, int(monthStart.daysTo(todayDate) + 1)))), QStringLiteral("cash"));
        addExtra(13, 6000, QStringLiteral("Personal training pack"), monthStart.addDays(rng.bounded(qMax(1, int(monthStart.daysTo(todayDate) + 1)))), QStringLiteral("bank_transfer"));
        addExtra(15, 2500, QStringLiteral("Guest pass"), monthStart.addDays(rng.bounded(qMax(1, int(monthStart.daysTo(todayDate) + 1)))), QStringLiteral("card"));
    }

    // Attendance for the previous 90 days.
    auto eligible = [&](const MemberSeedInfo &m, const QDate &date) {
        if (m.visitLimit > 0)
            return false; // keep day passes unused for the demo scan
        const QString ds = date.toString(Qt::ISODate);
        if (ds < m.joinedOn || ds > m.expiresOn || date > todayDate)
            return false;
        if (m.dbStatus == QStringLiteral("cancelled"))
            return date < todayDate.addDays(-30);
        if (m.dbStatus == QStringLiteral("frozen") && !m.frozenOn.isEmpty() && ds >= m.frozenOn)
            return false;
        return true;
    };

    auto insertVisit = [&](int memberId, const QDateTime &in, const QDateTime &outTime, const QString &method) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("INSERT INTO attendance(member_id, check_in_at, check_out_at, method, note) VALUES(?, ?, ?, ?, '')"));
        q.addBindValue(memberId);
        q.addBindValue(in.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss")));
        q.addBindValue(outTime.isValid() ? QVariant(outTime.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"))) : QVariant());
        q.addBindValue(method);
        return q.exec();
    };

    for (int daysAgo = 90; daysAgo >= 1; --daysAgo) {
        const QDate date = todayDate.addDays(-daysAgo);
        const int dow = date.dayOfWeek();
        const bool weekend = dow == 6 || dow == 7;
        const int target = weekend ? (dow == 6 ? 4 + rng.bounded(4) : 2 + rng.bounded(4)) : 6 + rng.bounded(6);
        QSet<int> chosen;
        int attempts = 0;
        while (chosen.size() < target && attempts < 80) {
            ++attempts;
            const MemberSeedInfo &m = seeded.at(rng.bounded(seeded.size()));
            if (chosen.contains(m.id) || !eligible(m, date))
                continue;
            const int roll = rng.bounded(100);
            int slot = 0;
            if (weekend) {
                if (roll < 55) slot = 0;
                else if (roll < 85) slot = 1;
                else slot = 2;
            } else {
                if (roll < 35) slot = 0;
                else if (roll < 55) slot = 1;
                else slot = 2;
            }
            int minuteOfDay = 0;
            if (slot == 0) minuteOfDay = 6 * 60 + rng.bounded(210);
            else if (slot == 1) minuteOfDay = 11 * 60 + rng.bounded(180);
            else minuteOfDay = 17 * 60 + rng.bounded(270);
            const QTime time(minuteOfDay / 60, minuteOfDay % 60);
            const QDateTime in(date, time);
            const QDateTime outTime = in.addSecs((35 + rng.bounded(60)) * 60);
            if (insertVisit(m.id, in, outTime, rng.bounded(10) == 0 ? QStringLiteral("manual") : QStringLiteral("rfid")))
                chosen.insert(m.id);
        }
    }

    // Today: some completed visits earlier, then a few members still in the gym.
    QSet<int> todayMembers;
    const QDateTime earliest = QDateTime(todayDate, QTime(5, 0));
    const QDateTime latestCompletedStart = nowAt.addSecs(-80 * 60);
    if (latestCompletedStart > earliest) {
        const int span = qMax(1, int(earliest.secsTo(latestCompletedStart)));
        const int targetToday = 3 + rng.bounded(3);
        int attempts = 0;
        while (todayMembers.size() < targetToday && attempts < 80) {
            ++attempts;
            const MemberSeedInfo &m = seeded.at(rng.bounded(seeded.size()));
            if (todayMembers.contains(m.id) || !eligible(m, todayDate))
                continue;
            const QDateTime in = earliest.addSecs(rng.bounded(span));
            const int duration = 30 + rng.bounded(45);
            if (in.addSecs(duration * 60) > nowAt)
                continue;
            if (insertVisit(m.id, in, in.addSecs(duration * 60), rng.bounded(10) == 0 ? QStringLiteral("manual") : QStringLiteral("rfid")))
                todayMembers.insert(m.id);
        }
    }
    {
        const QDateTime dayStart(todayDate, QTime(0, 0));
        int openCount = 0;
        int attempts = 0;
        while (openCount < 3 && attempts < 120) {
            ++attempts;
            const MemberSeedInfo &m = seeded.at(rng.bounded(seeded.size()));
            if (todayMembers.contains(m.id) || !eligible(m, todayDate))
                continue;
            if (m.dbStatus != QStringLiteral("active") || m.remaining < 0)
                continue;
            QDateTime in = nowAt.addSecs(-(12 + rng.bounded(55)) * 60);
            if (in < dayStart)
                in = dayStart;
            if (in >= nowAt)
                in = nowAt.addSecs(-60);
            if (insertVisit(m.id, in, QDateTime(), QStringLiteral("rfid"))) {
                todayMembers.insert(m.id);
                ++openCount;
            }
        }
    }

    // Day passes keep their single visit until it is used.
    for (const MemberSeedInfo &m : seeded) {
        if (m.visitLimit > 0) {
            QSqlQuery count(m_db);
            count.prepare(QStringLiteral("SELECT COUNT(*) FROM attendance WHERE member_id = ? AND substr(check_in_at, 1, 10) >= ?"));
            count.addBindValue(m.id);
            count.addBindValue(m.periodStart);
            const int used = count.exec() && count.next() ? count.value(0).toInt() : 0;
            QSqlQuery update(m_db);
            update.prepare(QStringLiteral("UPDATE members SET visits_left = ? WHERE id = ?"));
            update.addBindValue(qMax(0, m.visitLimit - used));
            update.addBindValue(m.id);
            update.exec();
        }
    }
}
