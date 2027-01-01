#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QObject>
#include <QProcessEnvironment>
#include <QSize>
#include <QStringList>
#include <QTimer>

#include <memory>
#include <optional>

class QSocketNotifier;

namespace nexit {

/// What a terminal is to run.
struct TerminalJob {
    QStringList argv; ///< Empty: the shell of the user.
    QString dir;
    QProcessEnvironment environment;
};

/// A program and the line to it.
class TerminalLink : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;

    /// An error, or nothing if it runs.
    virtual QString start(const TerminalJob &job, QSize cells) = 0;
    virtual void write(const QByteArray &bytes) = 0;
    virtual void resize(QSize cells) = 0;
    /// Somebody closed the terminal.
    virtual void hangUp() = 0;
    [[nodiscard]] virtual int pid() const = 0;
    /// The program that has the terminal now: this one or what it runs.
    [[nodiscard]] virtual int foreground() const = 0;

signals:
    void output(const QByteArray &bytes);
    void exited(int status);
};

/// A program on a pseudo terminal. Output comes in short slices, so a flood of
/// it leaves the desktop time to draw.
class Pty : public TerminalLink {
    Q_OBJECT
public:
    explicit Pty(QObject *parent = nullptr);
    ~Pty() override;

    QString start(const TerminalJob &job, QSize cells) override;
    void write(const QByteArray &bytes) override;
    void resize(QSize cells) override;
    void hangUp() override;
    [[nodiscard]] int pid() const override { return m_pid; }
    [[nodiscard]] int foreground() const override;

private:
    void read();
    void flush();
    void end();

    int m_master = -1, m_pid = 0, m_end = -1;
    std::unique_ptr<QSocketNotifier> m_readable, m_writable, m_ended;
    QByteArray m_waiting; ///< Typed, but the program does not read it yet.
    QTimer m_more;
    std::optional<int> m_status;
    qint64 m_lastWords = 0;
};

/// What the system says about a process; empty if it is gone.
QString processName(int pid);
QString processFolder(int pid);

/// The shell of the user.
QString userShell();

} // namespace nexit
