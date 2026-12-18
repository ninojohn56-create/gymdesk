#pragma once

#include <QByteArray>
#include <QObject>
#include <QString>
#include <QTimer>

class QSerialPort;

// Reads newline-terminated card IDs from a serial RFID reader (for example a
// USB-UART module on /dev/ttyUSB0 or COM3). It uses Qt SerialPort, so it works
// on Linux, Windows and macOS.
class SerialRfidReader : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool open READ isOpen NOTIFY statusChanged)
    Q_PROPERTY(QString error READ error NOTIFY statusChanged)

public:
    explicit SerialRfidReader(QObject *parent = nullptr);
    ~SerialRfidReader() override;

    bool open(const QString &port, int baud);
    void close();
    bool isOpen() const;
    QString error() const { return m_error; }
    QString port() const { return m_port; }

    static QString normalizeUid(const QString &raw);
    static bool isSupportedBaud(int baud);
    // The usual device name for the platform, used as a default and hint.
    static QString defaultPort();

signals:
    void cardRead(const QString &uid);
    void statusChanged();

private:
    void readAvailable();
    void processBuffer(bool wholeBuffer);
    void fail(const QString &message);

    QSerialPort *m_serial = nullptr;
    QString m_port;
    QString m_error;
    QByteArray m_buffer;
    QTimer m_idle;
    bool m_open = false;
};
