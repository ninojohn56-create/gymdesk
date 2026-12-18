#include "serialreader.h"

#include <QSerialPort>

namespace {

bool supportedBaud(int baud) {
    switch (baud) {
    case 1200:
    case 2400:
    case 4800:
    case 9600:
    case 19200:
    case 38400:
    case 57600:
    case 115200:
        return true;
    default:
        return false;
    }
}

qint32 qtBaud(int baud) {
    switch (baud) {
    case 1200: return QSerialPort::Baud1200;
    case 2400: return QSerialPort::Baud2400;
    case 4800: return QSerialPort::Baud4800;
    case 9600: return QSerialPort::Baud9600;
    case 19200: return QSerialPort::Baud19200;
    case 38400: return QSerialPort::Baud38400;
    case 57600: return QSerialPort::Baud57600;
    case 115200: return QSerialPort::Baud115200;
    default: return QSerialPort::Baud9600;
    }
}

} // namespace

SerialRfidReader::SerialRfidReader(QObject *parent) : QObject(parent) {
    m_idle.setSingleShot(true);
    m_idle.setInterval(70);
    connect(&m_idle, &QTimer::timeout, this, [this] { processBuffer(true); });
}

SerialRfidReader::~SerialRfidReader() {
    close();
}

// Card IDs are compared uppercase and without separators, because different
// readers print the same tag as "04:A1:B2", "04-a1-b2" or "04A1B2".
QString SerialRfidReader::normalizeUid(const QString &raw) {
    QString out;
    out.reserve(raw.size());
    for (const QChar c : raw) {
        if (c.isLetterOrNumber())
            out.append(c.toUpper());
    }
    return out;
}

bool SerialRfidReader::isSupportedBaud(int baud) {
    return supportedBaud(baud);
}

bool SerialRfidReader::isOpen() const {
    return m_open && m_serial && m_serial->isOpen();
}

QString SerialRfidReader::defaultPort() {
#if defined(Q_OS_WIN)
    return QStringLiteral("COM3");
#elif defined(Q_OS_MACOS)
    return QStringLiteral("/dev/cu.usbserial");
#else
    return QStringLiteral("/dev/ttyUSB0");
#endif
}

bool SerialRfidReader::open(const QString &port, int baud) {
    close();
    m_error.clear();
    m_port.clear();
    if (port.trimmed().isEmpty()) {
        m_error = tr("No serial device is set");
        emit statusChanged();
        return false;
    }
    if (!supportedBaud(baud)) {
        m_error = tr("Unsupported baud rate: %1").arg(baud);
        emit statusChanged();
        return false;
    }

    if (!m_serial) {
        m_serial = new QSerialPort(this);
        connect(m_serial, &QSerialPort::readyRead, this, &SerialRfidReader::readAvailable);
        connect(m_serial, &QSerialPort::errorOccurred, this, [this](QSerialPort::SerialPortError error) {
            if (error == QSerialPort::NoError)
                return;
            if (m_open)
                fail(m_serial->errorString());
        });
    }

    m_serial->setPortName(port.trimmed());
    m_serial->setBaudRate(qtBaud(baud));
    m_serial->setDataBits(QSerialPort::Data8);
    m_serial->setParity(QSerialPort::NoParity);
    m_serial->setStopBits(QSerialPort::OneStop);
    m_serial->setFlowControl(QSerialPort::NoFlowControl);
    if (!m_serial->open(QIODevice::ReadWrite)) {
        m_error = m_serial->errorString();
        emit statusChanged();
        return false;
    }
    m_serial->clear();
    m_port = port.trimmed();
    m_buffer.clear();
    m_open = true;
    emit statusChanged();
    return true;
}

void SerialRfidReader::close() {
    const bool wasOpen = m_open;
    m_open = false;
    if (m_serial && m_serial->isOpen())
        m_serial->close();
    m_buffer.clear();
    m_idle.stop();
    if (wasOpen)
        emit statusChanged();
}

void SerialRfidReader::fail(const QString &message) {
    const bool wasOpen = m_open;
    m_open = false;
    if (m_serial && m_serial->isOpen())
        m_serial->close();
    m_error = message;
    m_buffer.clear();
    m_idle.stop();
    if (wasOpen)
        emit statusChanged();
}

void SerialRfidReader::readAvailable() {
    const QByteArray chunk = m_serial ? m_serial->readAll() : QByteArray();
    if (!chunk.isEmpty()) {
        m_buffer.append(chunk);
        // A reader may send its ID without a line ending; an idle gap ends it.
        m_idle.start();
    }
    if (m_buffer.contains('\n') || m_buffer.contains('\r'))
        processBuffer(false);
    else if (!m_buffer.isEmpty())
        m_idle.start();
}

void SerialRfidReader::processBuffer(bool wholeBuffer) {
    if (m_buffer.isEmpty())
        return;
    if (wholeBuffer) {
        const QString uid = normalizeUid(QString::fromLatin1(m_buffer).trimmed());
        m_buffer.clear();
        if (!uid.isEmpty())
            emit cardRead(uid);
        return;
    }
    // Split on CR/LF and keep any partial tail for the next read.
    int start = 0;
    for (int i = 0; i < m_buffer.size(); ++i) {
        if (m_buffer.at(i) == '\n' || m_buffer.at(i) == '\r') {
            const QString uid = normalizeUid(QString::fromLatin1(m_buffer.mid(start, i - start)).trimmed());
            if (!uid.isEmpty())
                emit cardRead(uid);
            start = i + 1;
        }
    }
    m_buffer.remove(0, start);
    if (!m_buffer.isEmpty())
        m_idle.start();
    else
        m_idle.stop();
}
