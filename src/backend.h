#pragma once

#include <QDateTime>
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QSqlDatabase>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class SerialRfidReader;

// One members row joined with its plan, as read from SQLite.
struct MemberRow {
    int id = 0;
    QString code, firstName, lastName, email, phone, address, birthDate, emergencyName, emergencyPhone, notes;
    int planId = 0;
    QString planName, planColor;
    int planPriceCents = 0, planDurationDays = 0, planVisitLimit = 0;
    QString dbStatus, joinedOn, periodStart, expiresOn, frozenOn, cardUid;
    QVariant visitsLeft;
    QString createdAt, updatedAt;
};

// The whole gym: members, plans, RFID attendance, payments and settings, kept
// in a local SQLite database. QML calls the Q_INVOKABLE methods and re-reads
// what it shows whenever dataChanged() fires.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString readerStatus READ readerStatus NOTIFY readerStatusChanged)
    Q_PROPERTY(bool readerConnected READ readerConnected NOTIFY readerStatusChanged)
    Q_PROPERTY(QString readerMode READ readerMode NOTIFY settingsChanged)
    Q_PROPERTY(QString gymName READ gymName NOTIFY settingsChanged)
    Q_PROPERTY(QString currencySymbol READ currencySymbol NOTIFY settingsChanged)
    Q_PROPERTY(QString databasePath READ databasePath CONSTANT)
    Q_PROPERTY(QString defaultSerialPort READ defaultSerialPort CONSTANT)
    Q_PROPERTY(QString serialPortHint READ serialPortHint CONSTANT)
    Q_PROPERTY(bool scanEnabled READ scanEnabled WRITE setScanEnabled NOTIFY scanEnabledChanged)

public:
    using Clock = std::function<QDateTime()>;

    explicit Backend(const QString &databasePath = {}, QObject *parent = nullptr, Clock clock = {});
    ~Backend() override;

    QString readerStatus() const { return m_readerStatus; }
    bool readerConnected() const { return m_readerConnected; }
    QString readerMode() const;
    QString gymName() const { return m_settings.value("gym_name"); }
    QString currencySymbol() const { return m_settings.value("currency"); }
    QString databasePath() const { return m_dbPath; }
    QString defaultSerialPort() const;
    QString serialPortHint() const;
    Q_INVOKABLE QStringList serialPorts() const;
    bool scanEnabled() const { return m_scanEnabled; }
    void setScanEnabled(bool enabled);

    // Check-in / check-out
    Q_INVOKABLE QVariantMap scanCard(const QString &uid, const QString &method = QStringLiteral("rfid"));
    Q_INVOKABLE QVariantMap checkInMember(int memberId);
    Q_INVOKABLE QVariantMap checkOut(int attendanceId);
    Q_INVOKABLE QVariantList inGym();
    Q_INVOKABLE QVariantList sampleCards();

    // Overview
    Q_INVOKABLE QVariantMap overview();
    Q_INVOKABLE QVariantList weeklyCheckins();
    Q_INVOKABLE QVariantList recentActivity(int limit = 8);
    Q_INVOKABLE QVariantList expiringSoon(int limit = 6);

    // Members
    Q_INVOKABLE QVariantList members(const QString &query = {}, const QString &filter = QStringLiteral("all"));
    Q_INVOKABLE QVariantMap member(int id);
    Q_INVOKABLE QVariantMap saveMember(const QVariantMap &data);
    Q_INVOKABLE QVariantMap deleteMember(int id);
    Q_INVOKABLE QVariantMap setMembershipStatus(int id, const QString &action);

    // Plans
    Q_INVOKABLE QVariantList plans(bool includeArchived = true);
    Q_INVOKABLE QVariantMap savePlan(const QVariantMap &data);
    Q_INVOKABLE QVariantMap setPlanArchived(int id, bool archived);

    // Payments
    Q_INVOKABLE QVariantList payments(const QString &query = {});
    Q_INVOKABLE QVariantMap paymentSummary();
    Q_INVOKABLE QVariantList monthlyRevenue();
    Q_INVOKABLE QVariantMap recordPayment(const QVariantMap &data);
    Q_INVOKABLE QVariantMap deletePayment(int id);
    Q_INVOKABLE QVariantMap previewRenewal(int memberId, int planId);

    // Attendance records
    Q_INVOKABLE QVariantList attendance(const QString &from = {}, const QString &to = {}, const QString &query = {});
    Q_INVOKABLE QVariantMap attendanceSummary();
    Q_INVOKABLE QVariantMap deleteAttendance(int attendanceId);

    // Settings and data tools
    Q_INVOKABLE QVariantMap settings();
    Q_INVOKABLE QVariantMap saveSettings(const QVariantMap &data);
    Q_INVOKABLE QVariantMap resetData(const QString &mode);
    Q_INVOKABLE QString exportCsv(const QString &kind);
    Q_INVOKABLE void tick();
    Q_INVOKABLE void reconnectReader();

    // Formatting helpers shared with QML.
    Q_INVOKABLE QString todayIso() const { return today(); }
    Q_INVOKABLE QString money(int cents) const;
    Q_INVOKABLE QString plainMoney(int cents) const;
    Q_INVOKABLE QString formatDuration(int minutes) const;
    Q_INVOKABLE QString dateLabel(const QString &isoDate) const;
    Q_INVOKABLE QString statusLabel(const QString &status) const;
    Q_INVOKABLE QString methodLabel(const QString &method) const;

signals:
    void dataChanged();
    void settingsChanged();
    void readerStatusChanged();
    void scanEnabledChanged();
    void scanResult(const QVariantMap &result);
    void cardRead(const QString &uid);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    bool openDatabase();
    void closeDatabase();
    bool exec(const QString &sql);
    void createSchema();
    void seedDefaults();
    void seedDemo();
    void seedPlans();
    void seedDemoMembers();
    void loadSettings();
    void writeSetting(const QString &key, const QString &value);
    bool isFreshDatabase();

    QString today() const;
    QDate todayDate() const;
    QDateTime now() const;
    QDateTime parseDateTime(const QString &text) const;
    QString effectiveStatus(const MemberRow &m) const;
    int daysLeft(const MemberRow &m) const;
    QVariantMap summarize(const MemberRow &m) const;
    QVariantMap memberMap(const MemberRow &m, bool withDetail) const;
    QVariantList memberRows(const QString &query, const QString &filter) const;
    bool fetchMember(int id, MemberRow *out) const;
    bool fetchMemberByCard(const QString &cardUid, MemberRow *out) const;
    bool fetchPlan(int id, QVariantMap *out) const;
    QVariantList allPlans() const;
    QVariantMap processMember(int memberId, const QString &method, const QString &uid);
    QVariantMap denied(const QString &reason, const MemberRow *member, const QString &uid) const;
    int closeStaleSessions();
    QString avatarToken(int id) const;
    QString initialsFor(const QString &first, const QString &last) const;
    QString nextMemberCode() const;
    void loadReader();
    void refreshReaderStatus();
    void setReaderStatus(const QString &status, bool connected);
    int autoCheckoutHours() const;
    int expiringDays() const;

    QSqlDatabase m_db;
    QString m_connectionName;
    QString m_dbPath;
    Clock m_clock;
    QHash<QString, QString> m_settings;
    SerialRfidReader *m_serial = nullptr;
    QString m_readerStatus;
    bool m_readerConnected = false;
    bool m_scanEnabled = true;
    QString m_lastTickDate;

    // Keyboard-wedge capture: a USB RFID reader types the ID in a fast burst.
    QByteArray m_wedge;
    qint64 m_wedgeStart = 0;
    qint64 m_wedgeLast = 0;
    QElapsedTimer m_wedgeClock;
};
