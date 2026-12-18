#pragma once

#include <QByteArray>
#include <QObject>
#include <QString>
#include <QTimer>

class QSocketNotifier;

// Reads newline-terminated card IDs from a serial RFID reader (for example a
// USB-UART module on /dev/ttyUSB0). It uses POSIX termios directly, so the app
// does not need the Qt SerialPort module.
class SerialRfidReader : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool open READ isOpen NOTIFY statusChanged)
    Q_PROPERTY(QString error READ error NOTIFY statusChanged)

public:
    explicit SerialRfidReader(QObject *parent = nullptr);
    ~SerialRfidReader() override;

    bool open(const QString &port, int baud);
    void close();
    bool isOpen() const { return m_fd >= 0; }
    QString error() const { return m_error; }
    QString port() const { return m_port; }

    static QString normalizeUid(const QString &raw);

signals:
    void cardRead(const QString &uid);
    void statusChanged();

private:
    void readAvailable();
    void processBuffer(bool wholeBuffer);
    void fail(const QString &message);

    int m_fd = -1;
    QString m_port;
    QString m_error;
    QSocketNotifier *m_notifier = nullptr;
    QByteArray m_buffer;
    QTimer m_idle;
};
