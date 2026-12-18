#include <QDate>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QDirIterator>
#include <QFontDatabase>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlError>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSet>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

#ifdef Q_OS_UNIX
#include <pty.h>
#include <unistd.h>
#endif

#include "backend.h"
#include "serialreader.h"
#include "theme.h"
#include "translator.h"

namespace {

bool writeFile(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

QVariantMap memberByName(Backend &b, const QString &name) {
    for (const QVariant &v : b.members({}, QStringLiteral("all"))) {
        if (v.toMap().value("name").toString() == name)
            return v.toMap();
    }
    return {};
}

QVariantMap planByName(Backend &b, const QString &name) {
    for (const QVariant &v : b.plans(true)) {
        if (v.toMap().value("name").toString() == name)
            return v.toMap();
    }
    return {};
}

QDateTime fixedClock() {
    return QDateTime(QDate(2026, 12, 18), QTime(10, 0));
}

QString decodeLiteral(QString text) {
    QString out;
    out.reserve(text.size());
    for (int i = 0; i < text.size(); ++i) {
        const QChar c = text.at(i);
        if (c == '\\' && i + 1 < text.size()) {
            const QChar next = text.at(++i);
            if (next == 'n') out += '\n';
            else if (next == 't') out += '\t';
            else if (next == 'r') out += '\r';
            else out += next;
        } else {
            out += c;
        }
    }
    return out;
}

QSet<QString> translatableSourceStrings() {
    QSet<QString> strings;
    const QRegularExpression qmlRe(QStringLiteral(R"re(qsTr\("((?:[^"\\]|\\.)*)")re"));
    const QRegularExpression cppRe(QStringLiteral(R"re((?<![\w:])tr\("((?:[^"\\]|\\.)*)")re"));
    const QString root = QStringLiteral(GYMDESK_SOURCE_DIR "/src");
    QDirIterator it(root, QStringList{"*.qml", "*.cpp", "*.h"}, QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString path = it.next();
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString text = QString::fromUtf8(file.readAll());
        const bool isQml = path.endsWith(".qml");
        QRegularExpressionMatchIterator matches = (isQml ? qmlRe : cppRe).globalMatch(text);
        while (matches.hasNext()) {
            const QString literal = matches.next().captured(1);
            if (!literal.isEmpty())
                strings.insert(decodeLiteral(literal));
        }
    }
    return strings;
}

QStringList sortedList(const QSet<QString> &set) {
    QStringList list(set.begin(), set.end());
    list.sort(Qt::CaseInsensitive);
    return list;
}

} // namespace

class GymDeskTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void demoDatabaseIsSeeded() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        const QVariantMap ov = b.overview();
        QCOMPARE(b.members({}, "all").size(), 30);
        QCOMPARE(b.plans(true).size(), 5);
        QVERIFY(ov.value("active_members").toInt() >= 18);
        QCOMPARE(ov.value("in_gym").toInt(), 3);
        QVERIFY(ov.value("checkins_today").toInt() >= 3);
        QVERIFY(ov.value("revenue_month_cents").toInt() > 0);
        QCOMPARE(b.weeklyCheckins().size(), 7);
        QVERIFY(!b.expiringSoon(10).isEmpty());
        QVERIFY(!b.inGym().isEmpty());
        QVERIFY(!b.recentActivity(5).isEmpty());
        QCOMPARE(b.sampleCards().last().toMap().value("kind").toString(), QString("unknown"));
    }

    void rfidScanChecksInAndOut() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        QSignalSpy spy(&b, &Backend::scanResult);

        // Maya's card has a colon in it here: cards are normalized.
        const QVariantMap in = b.scanCard("00:04:18:27:36");
        QCOMPARE(in.value("ok").toBool(), true);
        QCOMPARE(in.value("action").toString(), QString("checked_in"));
        QCOMPARE(in.value("member").toMap().value("name").toString(), QString("Maya Patel"));
        QCOMPARE(spy.count(), 1);
        QCOMPARE(b.overview().value("in_gym").toInt(), 4);

        const QVariantMap out = b.scanCard("0004182736");
        QCOMPARE(out.value("ok").toBool(), true);
        QCOMPARE(out.value("action").toString(), QString("checked_out"));
        QCOMPARE(out.value("member").toMap().value("name").toString(), QString("Maya Patel"));
        QVERIFY(out.contains("duration_label"));
        QCOMPARE(b.overview().value("in_gym").toInt(), 3);

        const QVariantMap unknown = b.scanCard("DEADBEEF00");
        QCOMPARE(unknown.value("action").toString(), QString("denied"));
        QCOMPARE(unknown.value("reason").toString(), QString("unknown"));

        QCOMPARE(b.scanCard("0008529471").value("reason").toString(), QString("expired"));   // Aisha
        QCOMPARE(b.scanCard("0009572086").value("reason").toString(), QString("frozen"));    // Mateo
        QCOMPARE(b.scanCard("0009472975").value("reason").toString(), QString("cancelled")); // Nina
    }

    void dayPassVisitsAreLimited() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        const QVariantMap ben = memberByName(b, "Ben Carter");
        QCOMPARE(ben.value("visits_left").toInt(), 1);
        QCOMPARE(ben.value("status").toString(), QString("expiring"));

        const QVariantMap in = b.scanCard(ben.value("card_uid").toString());
        QCOMPARE(in.value("action").toString(), QString("checked_in"));
        QCOMPARE(in.value("member").toMap().value("visits_left").toInt(), 0);
        QCOMPARE(b.scanCard(ben.value("card_uid").toString()).value("action").toString(), QString("checked_out"));
        const QVariantMap denied = b.scanCard(ben.value("card_uid").toString());
        QCOMPARE(denied.value("reason").toString(), QString("no_visits"));

        // Removing a visit from the current period gives the visit back.
        for (const QVariant &v : b.attendance(fixedClock().date().toString(Qt::ISODate), {}, "Ben Carter")) {
            const QVariantMap row = v.toMap();
            const QVariantMap deleted = b.deleteAttendance(row.value("id").toInt());
            QCOMPARE(deleted.value("ok").toBool(), true);
            QCOMPARE(deleted.value("refunded").toBool(), true);
            break;
        }
        QCOMPARE(memberByName(b, "Ben Carter").value("visits_left").toInt(), 1);
    }

    void manualCheckInWorksWithoutACard() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        const QVariantMap hana = memberByName(b, "Hana Sato");
        QVERIFY(hana.value("card_uid").toString().isEmpty());
        const QVariantMap r = b.checkInMember(hana.value("id").toInt());
        QCOMPARE(r.value("action").toString(), QString("checked_in"));
        const QVariantMap detail = b.member(hana.value("id").toInt());
        QCOMPARE(detail.value("in_gym").toBool(), true);
        bool foundManual = false;
        for (const QVariant &v : b.attendance({}, {}, "Hana Sato")) {
            if (v.toMap().value("open").toBool() && v.toMap().value("method").toString() == "manual")
                foundManual = true;
        }
        QVERIFY(foundManual);
    }

    void staleVisitsCloseAutomatically() {
        QTemporaryDir dir;
        QDateTime clock = fixedClock();
        Backend b(dir.path() + "/gym.sqlite", nullptr, [&clock] { return clock; });
        const QVariantMap marcus = memberByName(b, "Marcus Chen");
        QCOMPARE(b.scanCard(marcus.value("card_uid").toString()).value("action").toString(), QString("checked_in"));

        clock = clock.addSecs(5 * 3600);
        b.tick();
        bool found = false;
        for (const QVariant &v : b.attendance({}, {}, "Marcus Chen")) {
            const QVariantMap row = v.toMap();
            if (row.value("check_in_date").toString() == "2026-12-18") {
                QCOMPARE(row.value("open").toBool(), false);
                QCOMPARE(row.value("duration_minutes").toInt(), 240);
                QCOMPARE(row.value("note").toString(), QString("Auto check-out"));
                found = true;
                break;
            }
        }
        QVERIFY(found);
        // He can check in again now that the stale visit was closed.
        QCOMPARE(b.scanCard(marcus.value("card_uid").toString()).value("action").toString(), QString("checked_in"));
    }

    void paymentRenewsMembership() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        const QVariantMap aisha = memberByName(b, "Aisha Thompson");
        QCOMPARE(aisha.value("status").toString(), QString("expired"));
        const QVariantMap monthly = planByName(b, "Monthly");

        const QVariantMap preview = b.previewRenewal(aisha.value("id").toInt(), monthly.value("id").toInt());
        QCOMPARE(preview.value("ok").toBool(), true);
        QCOMPARE(preview.value("expires_on").toString(), QString("2027-01-17"));

        const QVariantMap paid = b.recordPayment({{"member_id", aisha.value("id")}, {"plan_id", monthly.value("id")},
                                                  {"amount", "49"}, {"method", "card"}, {"paid_on", "2026-12-18"},
                                                  {"apply_plan", true}, {"note", "Renewal"}});
        QCOMPARE(paid.value("ok").toBool(), true);
        QCOMPARE(paid.value("expires_on").toString(), QString("2027-01-17"));
        const QVariantMap renewed = b.member(aisha.value("id").toInt());
        QCOMPARE(renewed.value("status").toString(), QString("active"));
        QCOMPARE(renewed.value("expires_on").toString(), QString("2027-01-17"));
        QCOMPARE(b.scanCard(aisha.value("card_uid").toString()).value("action").toString(), QString("checked_in"));

        // Early renewal extends from the current expiry, not from today.
        const QVariantMap maya = memberByName(b, "Maya Patel");
        QCOMPARE(maya.value("expires_on").toString(), QString("2026-12-22"));
        const QVariantMap early = b.recordPayment({{"member_id", maya.value("id")}, {"plan_id", monthly.value("id")},
                                                   {"amount", "49.50"}, {"method", "cash"}, {"paid_on", "2026-12-18"},
                                                   {"apply_plan", true}});
        QCOMPARE(early.value("ok").toBool(), true);
        QCOMPARE(b.member(maya.value("id").toInt()).value("expires_on").toString(), QString("2027-01-21"));

        // A payment not applied to the plan leaves the dates alone.
        const QVariantMap jordan = memberByName(b, "Jordan Ellis");
        const QString before = jordan.value("expires_on").toString();
        QCOMPARE(b.recordPayment({{"member_id", jordan.value("id")}, {"amount", "25"}, {"method", "cash"},
                                  {"paid_on", "2026-12-18"}, {"apply_plan", false}, {"note", "Guest pass"}}).value("ok").toBool(), true);
        QCOMPARE(b.member(jordan.value("id").toInt()).value("expires_on").toString(), before);

        // Validation.
        QCOMPARE(b.recordPayment({{"member_id", jordan.value("id")}, {"amount", "abc"}, {"apply_plan", false}}).value("ok").toBool(), false);
        QCOMPARE(b.recordPayment({{"member_id", jordan.value("id")}, {"amount", "10"}, {"paid_on", "2027-01-01"}, {"apply_plan", false}}).value("ok").toBool(), false);
    }

    void freezePausesMembership() {
        QTemporaryDir dir;
        QDateTime clock = fixedClock();
        Backend b(dir.path() + "/gym.sqlite", nullptr, [&clock] { return clock; });
        const QVariantMap maya = memberByName(b, "Maya Patel");
        const int id = maya.value("id").toInt();
        QCOMPARE(b.setMembershipStatus(id, "freeze").value("ok").toBool(), true);
        QCOMPARE(b.member(id).value("status").toString(), QString("frozen"));
        QCOMPARE(b.scanCard(maya.value("card_uid").toString()).value("reason").toString(), QString("frozen"));

        clock = clock.addDays(10);
        QCOMPARE(b.setMembershipStatus(id, "unfreeze").value("ok").toBool(), true);
        const QVariantMap thawed = b.member(id);
        // Ten days passed while frozen and were added back, so four days remain.
        QCOMPARE(thawed.value("status").toString(), QString("expiring"));
        QCOMPARE(thawed.value("expires_on").toString(), QString("2027-01-01"));

        QCOMPARE(b.setMembershipStatus(id, "cancel").value("ok").toBool(), true);
        QCOMPARE(b.member(id).value("status").toString(), QString("cancelled"));
        QCOMPARE(b.scanCard(maya.value("card_uid").toString()).value("reason").toString(), QString("cancelled"));
        QCOMPARE(b.setMembershipStatus(id, "reactivate").value("ok").toBool(), true);
        QCOMPARE(b.member(id).value("status").toString(), QString("expiring"));
    }

    void memberCrudAndValidation() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        const QVariantMap monthly = planByName(b, "Monthly");
        QSignalSpy changed(&b, &Backend::dataChanged);

        const QVariantMap bad = b.saveMember({{"first_name", ""}, {"last_name", "Test"}});
        QCOMPARE(bad.value("ok").toBool(), false);

        const QVariantMap created = b.saveMember({{"first_name", "Alex"}, {"last_name", "Morgan"},
                                                  {"email", "alex@example.com"}, {"phone", "555-0100"},
                                                  {"plan_id", monthly.value("id")}, {"joined_on", "2026-12-18"},
                                                  {"card_uid", "aa-bb-cc-dd"}});
        QCOMPARE(created.value("ok").toBool(), true);
        const int id = created.value("id").toInt();
        const QVariantMap alex = b.member(id);
        QCOMPARE(alex.value("code").toString(), QString("GD-0031"));
        QCOMPARE(alex.value("card_uid").toString(), QString("AABBCCDD"));
        QCOMPARE(alex.value("expires_on").toString(), QString("2027-01-17"));
        QCOMPARE(alex.value("status").toString(), QString("active"));
        QVERIFY(changed.count() >= 1);

        // The same card cannot be on two members.
        const QVariantMap duplicate = b.saveMember({{"first_name", "Sam"}, {"last_name", "Dup"},
                                                    {"plan_id", monthly.value("id")}, {"card_uid", "AABBCCDD"}});
        QCOMPARE(duplicate.value("ok").toBool(), false);
        QVERIFY(duplicate.value("error").toString().contains("Alex Morgan"));

        QCOMPARE(b.saveMember({{"id", id}, {"first_name", "Alexandra"}, {"last_name", "Morgan"},
                               {"email", "not-an-email"}, {"card_uid", "AABBCCDD"}}).value("ok").toBool(), false);
        QCOMPARE(b.saveMember({{"id", id}, {"first_name", "Alexandra"}, {"last_name", "Morgan"},
                               {"email", "alexandra@example.com"}, {"card_uid", "AABBCCDD"}}).value("ok").toBool(), true);
        QCOMPARE(b.member(id).value("first_name").toString(), QString("Alexandra"));
        QCOMPARE(b.member(id).value("expires_on").toString(), QString("2027-01-17"));

        QCOMPARE(b.scanCard("AABBCCDD").value("action").toString(), QString("checked_in"));
        QCOMPARE(b.deleteMember(id).value("ok").toBool(), true);
        QVERIFY(b.member(id).isEmpty());
        QCOMPARE(b.scanCard("AABBCCDD").value("reason").toString(), QString("unknown"));
        QVERIFY(b.attendance({}, {}, "Alexandra").isEmpty());
    }

    void planCrudAndArchiving() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        QCOMPARE(b.savePlan({{"name", "Weekend"}, {"price", "abc"}, {"duration_days", 30}}).value("ok").toBool(), false);
        QCOMPARE(b.savePlan({{"name", "Weekend"}, {"price", "19.99"}, {"duration_days", 0}}).value("ok").toBool(), false);
        const QVariantMap created = b.savePlan({{"name", "Weekend Warrior"}, {"description", "Saturday and Sunday only."},
                                               {"price", "19.99"}, {"duration_days", 7}, {"visit_limit", 2}, {"color", "orange"}});
        QCOMPARE(created.value("ok").toBool(), true);
        const int id = created.value("id").toInt();
        QVariantMap plan = planByName(b, "Weekend Warrior");
        QCOMPARE(plan.value("price_cents").toInt(), 1999);
        QCOMPARE(plan.value("visit_limit").toInt(), 2);
        QCOMPARE(plan.value("unlimited").toBool(), false);
        QCOMPARE(plan.value("color").toString(), QString("orange"));
        QCOMPARE(b.plans(false).size(), 6);

        QCOMPARE(b.setPlanArchived(id, true).value("ok").toBool(), true);
        QCOMPARE(planByName(b, "Weekend Warrior").value("active").toBool(), false);
        QCOMPARE(b.plans(false).size(), 5);
        QCOMPARE(b.plans(true).size(), 6);
        QCOMPARE(b.setPlanArchived(id, false).value("ok").toBool(), true);
        QCOMPARE(planByName(b, "Weekend Warrior").value("active").toBool(), true);
    }

    void settingsAndReset() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        QCOMPARE(b.settings().value("gym_name").toString(), QString("Forge Fitness"));
        QCOMPARE(b.readerConnected(), true);
        QCOMPARE(b.saveSettings({{"gym_name", ""}, {"currency", "$"}, {"auto_checkout_hours", 4}, {"expiring_days", 7},
                                 {"reader_mode", "keyboard"}, {"serial_port", "/dev/ttyUSB0"}, {"serial_baud", 9600}}).value("ok").toBool(), false);
        const QVariantMap saved = b.saveSettings({{"gym_name", "Iron House"}, {"currency", "€"}, {"auto_checkout_hours", 6},
                                                  {"expiring_days", 14}, {"reader_mode", "keyboard"}, {"serial_port", "/dev/ttyUSB0"},
                                                  {"serial_baud", 9600}});
        QCOMPARE(saved.value("ok").toBool(), true);
        QCOMPARE(b.gymName(), QString("Iron House"));
        QCOMPARE(b.money(123456), QString("€1,234.56"));
        QCOMPARE(b.plans(false).size(), 5);

        QCOMPARE(b.resetData("fresh").value("ok").toBool(), true);
        QVERIFY(b.members({}, "all").isEmpty());
        QCOMPARE(b.plans(true).size(), 5);
        QCOMPARE(b.overview().value("revenue_month_cents").toInt(), 0);
        QCOMPARE(b.gymName(), QString("Forge Fitness"));

        QCOMPARE(b.resetData("demo").value("ok").toBool(), true);
        QCOMPARE(b.members({}, "all").size(), 30);
    }

    void csvExportsWriteFiles() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        QStringList paths;
        for (const char *kindName : {"members", "payments", "attendance", "plans"}) {
            const QString kind = QString::fromLatin1(kindName);
            const QString path = b.exportCsv(kind);
            QVERIFY2(QDir::isAbsolutePath(path), qPrintable(path));
            QVERIFY(QFileInfo::exists(path));
            QFile file(path);
            QVERIFY(file.open(QIODevice::ReadOnly));
            const QString text = QString::fromUtf8(file.readAll());
            const QString needle = kind == "plans" ? QStringLiteral("Monthly")
                                   : kind == "members" ? QStringLiteral("Maya,Patel") : QStringLiteral("Maya Patel");
            QVERIFY2(text.contains(needle), qPrintable(kind));
            paths << path;
        }
        QVERIFY(!QDir::isAbsolutePath(b.exportCsv("nonsense")));
        for (const QString &path : paths)
            QFile::remove(path);
    }

    void serialReaderReadsCardIds() {
#ifdef Q_OS_UNIX
        int master = -1, slave = -1;
        char name[256] = {};
        QVERIFY(openpty(&master, &slave, name, nullptr, nullptr) == 0);
        ::close(slave);
        SerialRfidReader reader;
        QSignalSpy spy(&reader, &SerialRfidReader::cardRead);
        QVERIFY2(reader.open(QString::fromLocal8Bit(name), 9600), qPrintable(reader.error()));
        QVERIFY(reader.isOpen());
        const QByteArray first = "04:A1:B2\n";
        QCOMPARE(::write(master, first.constData(), first.size()), first.size());
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 1, 2000);
        QCOMPARE(spy.at(0).at(0).toString(), QString("04A1B2"));

        // A reader that sends no line ending still delivers after the idle gap.
        const QByteArray second = "0004182736";
        QCOMPARE(::write(master, second.constData(), second.size()), second.size());
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 2, 2000);
        QCOMPARE(spy.at(1).at(0).toString(), QString("0004182736"));
        reader.close();
        QVERIFY(!reader.isOpen());
        ::close(master);
#else
        QSKIP("The pseudo-terminal card test needs a Unix pty");
#endif
    }

    void serialReaderReportsMissingDevice() {
        QTemporaryDir dir;
        Backend b(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });
        const QVariantMap saved = b.saveSettings({{"gym_name", "Forge Fitness"}, {"currency", "$"}, {"auto_checkout_hours", 4},
                                                  {"expiring_days", 7}, {"reader_mode", "serial"},
                                                  {"serial_port", dir.path() + "/does-not-exist"}, {"serial_baud", 9600}});
        QCOMPARE(saved.value("ok").toBool(), true);
        QCOMPARE(b.readerMode(), QString("serial"));
        QCOMPARE(b.readerConnected(), false);
        QVERIFY(b.readerStatus().contains("unavailable"));
    }

    // --- Theme and translator, from the Omarchy app template ---

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                             "theme_type = \"dark\"\n"
                                                             "accent = \"#112233\"\n"
                                                             "bg = #fafafa # paper\n"
                                                             "foreground = '#202020'\n"
                                                             "color1 = \"#aa0000\"\n"));
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(writeFile(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(writeFile(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(writeFile(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(writeFile(dir.path() + "/language", "ru\n"));
        QVERIFY(writeFile(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(writeFile(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    // --- Catalogs and the window, from the Omarchy app template ---

    void englishCatalogListsEveryString() {
        const QJsonObject en = readCatalog(":/i18n/en.json");
        QSet<QString> catalogKeys;
        for (auto it = en.begin(); it != en.end(); ++it)
            catalogKeys.insert(it.key());

        const QSet<QString> used = translatableSourceStrings();
        const QSet<QString> missing = used - catalogKeys;
        const QSet<QString> extra = catalogKeys - used;
        QVERIFY2(missing.isEmpty(), qPrintable("Missing from en.json: " + sortedList(missing).join(", ")));
        QVERIFY2(extra.isEmpty(), qPrintable("Unused keys in en.json: " + sortedList(extra).join(", ")));
        QVERIFY(!en.isEmpty());
    }

    void catalogsMatchTheEnglishOne() {
        const QJsonObject en = readCatalog(":/i18n/en.json");
        const QJsonObject da = readCatalog(":/i18n/da.json");
        QCOMPARE(da.size(), en.size());
        for (auto it = en.begin(); it != en.end(); ++it) {
            const QString key = it.key();
            QVERIFY2(da.contains(key), qPrintable("Missing from da.json: " + key));
            const QJsonValue value = da.value(key);
            if (it.value().isObject()) {
                QVERIFY2(value.isObject(), qPrintable("Expected plural object: " + key));
                QCOMPARE(value.toObject().size(), it.value().toObject().size());
            } else {
                QVERIFY2(value.isString(), qPrintable("Expected string: " + key));
                QVERIFY2(!value.toString().trimmed().isEmpty(), qPrintable("Empty translation: " + key));
                const QRegularExpression placeholder(QStringLiteral("%(\\d+|n)"));
                QStringList sourceTokens, translatedTokens;
                auto si = placeholder.globalMatch(it.value().toString());
                while (si.hasNext()) sourceTokens << si.next().captured(0);
                auto ti = placeholder.globalMatch(value.toString());
                while (ti.hasNext()) translatedTokens << ti.next().captured(0);
                sourceTokens.sort();
                translatedTokens.sort();
                QVERIFY2(sourceTokens == translatedTokens, qPrintable("Placeholder mismatch for: " + key));
            }
        }
        QCOMPARE(da.value("Settings").toString(), QString::fromUtf8("Indstillinger"));
        QCOMPARE(da.value("Members").toString(), QString::fromUtf8("Medlemmer"));
    }

    void danishCatalogLoadsInTranslator() {
        QTemporaryDir dir;
        QVERIFY(writeFile(dir.path() + "/language", "da\n"));
        Translator translator(dir.path() + "/language", ":/i18n");
        QCOMPARE(translator.language(), QString("da"));
        QCOMPARE(translator.translate("Main", "Overview"), QString::fromUtf8("Overblik"));
        QCOMPARE(translator.translate("Main", "Record payment"), QString::fromUtf8("Registrér betaling"));
    }

    void windowLoadsWithoutWarnings() {
        QTemporaryDir dir;
        QVERIFY(writeFile(dir.path() + "/language", "en\n"));
        QQuickStyle::setStyle("Material");

        const int fontId = QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/fa-solid-900.woff2"));
        QString iconFamily = QStringLiteral("Font Awesome 7 Free Solid");
        for (const QString &family : QFontDatabase::applicationFontFamilies(fontId)) {
            if (family.contains(QStringLiteral("Solid"))) {
                iconFamily = family;
                break;
            }
        }

        Theme theme(dir.path());
        Translator translator(dir.path() + "/language", ":/i18n");
        Backend backend(dir.path() + "/gym.sqlite", nullptr, [] { return fixedClock(); });

        QQmlApplicationEngine engine;
        QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("iconFontFamily", iconFamily);
        engine.rootContext()->setContextProperty("initialPage", QVariant(0));

        QList<QQmlError> warnings;
        QObject::connect(&engine, &QQmlEngine::warnings, [&warnings](const QList<QQmlError> &list) {
            warnings += list;
        });
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml did not load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        QVERIFY(window);
        QCoreApplication::processEvents();
        QStringList warningTexts;
        for (const QQmlError &warning : warnings)
            warningTexts << warning.toString();
        QVERIFY2(warningTexts.isEmpty(), qPrintable(warningTexts.join("\n")));
        QVERIFY(window->title().contains(QStringLiteral("Forge Fitness")));
        QCOMPARE(window->property("page").toInt(), 0);

        // Every page and dialog is instantiated by Main, so switching pages
        // checks that each one can bind against a real backend without errors.
        for (int page = 0; page < 7; ++page) {
            QMetaObject::invokeMethod(window, "goTo", Q_ARG(QVariant, page));
            QCoreApplication::processEvents();
            QCOMPARE(window->property("page").toInt(), page);
        }
        // Open every dialog once so its bindings and helper functions run
        // against real data, and close it again so the modal counter returns.
        auto findDialog = [window](const QString &fragment) -> QObject * {
            for (QObject *child : window->findChildren<QObject *>()) {
                if (QString::fromLatin1(child->metaObject()->className()).contains(fragment))
                    return child;
            }
            return nullptr;
        };
        auto openAndClose = [&](QObject *dialog, const char *method, const QVariantMap &args = {}) {
            QVERIFY2(dialog, method);
            bool invoked = false;
            if (args.isEmpty()) {
                invoked = QMetaObject::invokeMethod(dialog, method);
            } else if (method == QByteArray("openRenew")) {
                invoked = QMetaObject::invokeMethod(dialog, method, Q_ARG(QVariant, args.value("memberId")),
                                                    Q_ARG(QVariant, args.value("planId")));
            } else if (method == QByteArray("openEdit")) {
                invoked = QMetaObject::invokeMethod(dialog, method, Q_ARG(QVariant, args.value("id")));
            } else if (method == QByteArray("openWith")) {
                invoked = QMetaObject::invokeMethod(dialog, method, Q_ARG(QVariant, args.value("title")),
                                                    Q_ARG(QVariant, args.value("message")),
                                                    Q_ARG(QVariant, args.value("label")),
                                                    Q_ARG(QVariant, args.value("danger")),
                                                    Q_ARG(QVariant, args.value("icon")));
            }
            QVERIFY2(invoked, method);
            QCoreApplication::processEvents();
            QCoreApplication::processEvents();
            QMetaObject::invokeMethod(dialog, "close");
            QCoreApplication::processEvents();
        };

        const QVariantList members = backend.members({}, QStringLiteral("all"));
        QVERIFY(!members.isEmpty());
        const int memberId = members.constFirst().toMap().value("id").toInt();
        const QVariantList plans = backend.plans(false);
        QVERIFY(!plans.isEmpty());
        const int planId = plans.constFirst().toMap().value("id").toInt();

        QObject *memberDialog = findDialog("MemberDialog");
        openAndClose(memberDialog, "openNew");
        openAndClose(memberDialog, "openEdit", {{"id", memberId}});

        QObject *planDialog = findDialog("PlanDialog");
        openAndClose(planDialog, "openNew");
        openAndClose(planDialog, "openEdit", {{"id", planId}});

        QObject *paymentDialog = findDialog("PaymentDialog");
        openAndClose(paymentDialog, "openNew");
        openAndClose(paymentDialog, "openRenew", {{"memberId", memberId}, {"planId", planId}});

        openAndClose(findDialog("HelpDialog"), "open");
        // ConfirmDialog's openWith takes five arguments; find an instance and
        // call it through QML's method dispatcher with QVariant values.
        QObject *confirmDialog = findDialog("ConfirmDialog");
        QVERIFY(confirmDialog);
        QVERIFY(QMetaObject::invokeMethod(confirmDialog, "openWith", Q_ARG(QVariant, QVariant(QStringLiteral("Delete?"))),
                                          Q_ARG(QVariant, QVariant(QStringLiteral("Really delete?"))),
                                          Q_ARG(QVariant, QVariant(QStringLiteral("Delete"))),
                                          Q_ARG(QVariant, QVariant(true)),
                                          Q_ARG(QVariant, QVariant(QStringLiteral("trash")))));
        QCoreApplication::processEvents();
        QMetaObject::invokeMethod(confirmDialog, "close");
        QCoreApplication::processEvents();

        warningTexts.clear();
        for (const QQmlError &warning : warnings)
            warningTexts << warning.toString();
        QVERIFY2(warningTexts.isEmpty(), qPrintable(warningTexts.join("\n")));
        window->close();
    }
};

QTEST_MAIN(GymDeskTests)
#include "gymdesk_tests.moc"
