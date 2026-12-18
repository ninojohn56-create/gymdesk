#include "serialreader.h"

#include <QSocketNotifier>

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <termios.h>
#include <unistd.h>

namespace {

speed_t baudConstant(int baud) {
    switch (baud) {
    case 1200: return B1200;
    case 2400: return B2400;
    case 4800: return B4800;
    case 9600: return B9600;
    case 19200: return B19200;
    case 38400: return B38400;
    case 57600: return B57600;
    case 115200: return B115200;
    default: return 0;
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

bool SerialRfidReader::open(const QString &port, int baud) {
    close();
    m_error.clear();
    m_port.clear();
    const speed_t speed = baudConstant(baud);
    if (port.trimmed().isEmpty()) {
        m_error = tr("No serial device is set");
        emit statusChanged();
        return false;
    }
    if (speed == 0) {
        m_error = tr("Unsupported baud rate: %1").arg(baud);
        emit statusChanged();
        return false;
    }

    const QByteArray path = port.trimmed().toLocal8Bit();
    const int fd = ::open(path.constData(), O_RDWR | O_NOCTTY | O_NONBLOCK);
    if (fd < 0) {
        m_error = QString::fromLocal8Bit(std::strerror(errno));
        emit statusChanged();
        return false;
    }

    termios tty{};
    if (tcgetattr(fd, &tty) != 0) {
        const QString message = QString::fromLocal8Bit(std::strerror(errno));
        ::close(fd);
        m_error = message;
        emit statusChanged();
        return false;
    }
    cfmakeraw(&tty);
    tty.c_cflag |= (CLOCAL | CREAD);
    tty.c_cflag &= ~CRTSCTS;
    tty.c_cc[VMIN] = 0;
    tty.c_cc[VTIME] = 0;
    cfsetispeed(&tty, speed);
    cfsetospeed(&tty, speed);
    if (tcsetattr(fd, TCSANOW, &tty) != 0) {
        const QString message = QString::fromLocal8Bit(std::strerror(errno));
        ::close(fd);
        m_error = message;
        emit statusChanged();
        return false;
    }

    m_fd = fd;
    m_port = port.trimmed();
    m_buffer.clear();
    m_notifier = new QSocketNotifier(m_fd, QSocketNotifier::Read, this);
    connect(m_notifier, &QSocketNotifier::activated, this, [this] { readAvailable(); });
    emit statusChanged();
    return true;
}

void SerialRfidReader::close() {
    const bool wasOpen = m_fd >= 0;
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_fd >= 0) {
        ::close(m_fd);
        m_fd = -1;
    }
    m_buffer.clear();
    m_idle.stop();
    if (wasOpen)
        emit statusChanged();
}

void SerialRfidReader::fail(const QString &message) {
    const bool wasOpen = m_fd >= 0;
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_fd >= 0) {
        ::close(m_fd);
        m_fd = -1;
    }
    m_error = message;
    m_buffer.clear();
    m_idle.stop();
    if (wasOpen)
        emit statusChanged();
}

void SerialRfidReader::readAvailable() {
    char chunk[512];
    for (;;) {
        const ssize_t count = ::read(m_fd, chunk, sizeof(chunk));
        if (count > 0) {
            m_buffer.append(chunk, static_cast<int>(count));
            // A reader may send its ID without a line ending; an idle gap ends it.
            m_idle.start();
        } else if (count == 0) {
            // No more bytes (or a hang-up); wait for the next readable event.
            break;
        } else if (errno == EAGAIN || errno == EWOULDBLOCK) {
            break;
        } else if (errno == EINTR) {
            continue;
        } else {
            fail(QString::fromLocal8Bit(std::strerror(errno)));
            return;
        }
    }
    if (m_buffer.contains('\n') || m_buffer.contains('\r'))
        processBuffer(false);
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
