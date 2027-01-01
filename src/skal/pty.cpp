#include "pty.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QSocketNotifier>
#include <QStandardPaths>

#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <pwd.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <thread>
#include <unistd.h>
#include <vector>
#ifdef __FreeBSD__
#include <sys/types.h>
#include <sys/sysctl.h>
#include <sys/user.h>
#endif

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

constexpr int kSlice = 6;                     ///< Milliseconds of output at a time.
constexpr qint64 kLastWords = 4 * 1024 * 1024; ///< Of what is left behind when the program has ended.

QString lastError() { return QString::fromLocal8Bit(std::strerror(errno)); }

winsize sizeOf(QSize cells)
{
    winsize s{};
    s.ws_col = static_cast<unsigned short>(cells.width());
    s.ws_row = static_cast<unsigned short>(cells.height());
    return s;
}

/// Argument lists for exec, made before the fork.
struct Strings {
    explicit Strings(const QStringList &list)
    {
        for (const auto &s : list) bytes.push_back(QFile::encodeName(s));
        for (auto &b : bytes) pointers.push_back(b.data());
        pointers.push_back(nullptr);
    }
    std::vector<QByteArray> bytes;
    std::vector<char *> pointers;
};

QProcessEnvironment environmentFor(QProcessEnvironment env, const QString &dir)
{
    env.insert(u"TERM"_s, u"xterm-256color"_s);
    env.insert(u"COLORTERM"_s, u"truecolor"_s);
    env.insert(u"TERM_PROGRAM"_s, u"Skal"_s);
    env.insert(u"PWD"_s, dir);
    // What another terminal said about itself does not hold here.
    for (const auto &stale : {u"TERM_PROGRAM_VERSION"_s, u"COLUMNS"_s, u"LINES"_s, u"VTE_VERSION"_s, u"WT_SESSION"_s, u"TMUX"_s, u"STY"_s, u"TERMCAP"_s})
        env.remove(stale);
    if (!env.contains(u"LANG"_s) && !env.contains(u"LC_ALL"_s) && !env.contains(u"LC_CTYPE"_s)) env.insert(u"LC_CTYPE"_s, u"C.UTF-8"_s);
    return env;
}

} // namespace

QString userShell()
{
    const QString chosen = qEnvironmentVariable("SHELL");
    if (!chosen.isEmpty() && QFileInfo(chosen).isExecutable()) return chosen;
    const passwd *pw = ::getpwuid(::getuid());
    const QString own = pw && pw->pw_shell ? QFile::decodeName(pw->pw_shell) : QString();
    return QFileInfo(own).isExecutable() && !own.isEmpty() ? own : u"/bin/sh"_s;
}

Pty::Pty(QObject *parent) : TerminalLink(parent)
{
    m_more.setSingleShot(true);
    connect(&m_more, &QTimer::timeout, this, &Pty::read);
}

Pty::~Pty()
{
    hangUp();
    m_ended.reset();
    if (m_end >= 0) ::close(m_end);
}

QString Pty::start(const TerminalJob &job, QSize cells)
{
    const QString dir = !job.dir.isEmpty() && QDir(job.dir).exists() ? job.dir : QDir::homePath();
    const auto env = environmentFor(job.environment, dir);

    // All that needs memory happens before the fork.
    QString program;
    QStringList argv = job.argv;
    if (argv.isEmpty()) {
        program = userShell();
        argv << u'-' + QFileInfo(program).fileName(); // a login shell, it reads the profile
    } else {
        program = argv.first().contains(u'/') ? QDir(dir).absoluteFilePath(argv.first())
                                               : QStandardPaths::findExecutable(argv.first(), env.value(u"PATH"_s).split(u':', Qt::SkipEmptyParts));
        if (program.isEmpty()) return u"%1: not found"_s.arg(argv.first());
    }
    const QByteArray file = QFile::encodeName(program), folder = QFile::encodeName(dir);
    Strings args(argv), variables(env.toStringList());
    const winsize size = sizeOf(cells);

    const int master = ::posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (master < 0) return lastError();
    if (::grantpt(master) != 0 || ::unlockpt(master) != 0) {
        const QString error = lastError();
        ::close(master);
        return error;
    }
    // Open from the start, so that nobody takes the line for dead before the
    // program has it.
    const int slave = ::open(::ptsname(master), O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (slave < 0) {
        const QString error = lastError();
        ::close(master);
        return error;
    }
    ::ioctl(slave, TIOCSWINSZ, &size);
    const int files = int(std::min<long>(::sysconf(_SC_OPEN_MAX), 65536));

    const pid_t pid = ::fork();
    if (pid < 0) {
        const QString error = lastError();
        ::close(slave);
        ::close(master);
        return error;
    }
    if (pid == 0) {
        // The child has only this thread: nothing here may need another.
        ::setsid();
        ::ioctl(slave, TIOCSCTTY, 0);
        for (int i = 0; i < 3; ++i) ::dup2(slave, i);
#ifdef __FreeBSD__
        ::closefrom(3);
        (void)files;
#else
        for (int i = 3; i < files; ++i) ::close(i);
#endif
        for (int s = 1; s < 32; ++s) ::signal(s, SIG_DFL);
        sigset_t none;
        ::sigemptyset(&none);
        ::sigprocmask(SIG_SETMASK, &none, nullptr);
        if (::chdir(folder.constData()) != 0) { /* then where we are */ }
        ::execve(file.constData(), args.pointers.data(), variables.pointers.data());
        const char *why = std::strerror(errno);
        for (const char *s : {"skal: ", file.constData(), ": ", why, "\r\n"})
            if (::write(2, s, std::strlen(s)) < 0) break;
        ::_exit(127);
    }

    ::close(slave);
    m_pid = pid;
    m_master = master;
    ::fcntl(master, F_SETFL, ::fcntl(master, F_GETFL) | O_NONBLOCK);
    m_readable = std::make_unique<QSocketNotifier>(master, QSocketNotifier::Read);
    m_writable = std::make_unique<QSocketNotifier>(master, QSocketNotifier::Write);
    m_writable->setEnabled(false);
    connect(m_readable.get(), &QSocketNotifier::activated, this, &Pty::read);
    connect(m_writable.get(), &QSocketNotifier::activated, this, &Pty::flush);

    // A thread waits for its end and writes the status into a pipe. It needs
    // nothing of ours, so it may live longer.
    int pipe[2];
    if (::pipe(pipe) != 0) return {};
    for (const int fd : pipe) ::fcntl(fd, F_SETFD, FD_CLOEXEC);
    m_end = pipe[0];
    std::thread([pid, out = pipe[1]] {
        sigset_t all;
        ::sigfillset(&all);
        ::pthread_sigmask(SIG_BLOCK, &all, nullptr);
        int status = 0;
        while (::waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
        const int code = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
        if (::write(out, &code, sizeof(code)) < 0) { /* nobody listens any more */ }
        ::close(out);
    }).detach();
    m_ended = std::make_unique<QSocketNotifier>(m_end, QSocketNotifier::Read);
    connect(m_ended.get(), &QSocketNotifier::activated, this, [this] {
        m_ended->setEnabled(false);
        int code = 0;
        if (::read(m_end, &code, sizeof(code)) != sizeof(code)) code = 0;
        m_status = code;
        if (m_master < 0) end();
        else read();
    });
    return {};
}

void Pty::read()
{
    if (m_master < 0) return;
    m_more.stop();
    QElapsedTimer time;
    time.start();
    const QPointer<Pty> there(this);
    bool gone = false, all = false;
    while (!all && time.elapsed() < kSlice) {
        char buffer[16384];
        const auto n = ::read(m_master, buffer, sizeof(buffer));
        if (n > 0) {
            if (m_status) m_lastWords += n;
            emit output(QByteArray(buffer, n)); // may close this terminal
            if (!there || m_master < 0) return;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            gone = n == 0 || errno != EAGAIN;
            all = true;
        }
    }
    // All that it wrote has been read.
    if (m_status && (all || m_lastWords > kLastWords)) return end();
    m_readable->setEnabled(all && !gone);
    if (!all) m_more.start(1);
    else if (gone && m_end < 0) end();
}

void Pty::end()
{
    m_pid = 0;
    hangUp();
    emit exited(m_status.value_or(0));
}

void Pty::write(const QByteArray &bytes)
{
    m_waiting += bytes;
    flush();
}

void Pty::flush()
{
    while (m_master >= 0 && !m_waiting.isEmpty()) {
        const auto n = ::write(m_master, m_waiting.constData(), std::size_t(m_waiting.size()));
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        m_waiting.remove(0, n);
    }
    if (m_writable) m_writable->setEnabled(!m_waiting.isEmpty());
}

void Pty::resize(QSize cells)
{
    const winsize size = sizeOf(cells);
    if (m_master >= 0) ::ioctl(m_master, TIOCSWINSZ, &size);
}

void Pty::hangUp()
{
    m_more.stop();
    m_readable.reset();
    m_writable.reset();
    if (m_master >= 0) ::close(m_master); // SIGHUP for what has the terminal
    m_master = -1;
    if (m_pid > 0 && !m_status) {
        ::kill(m_pid, SIGHUP);
        ::kill(m_pid, SIGCONT); // one that is stopped would never notice
    }
    m_pid = 0;
}

int Pty::foreground() const
{
    if (m_master < 0) return 0;
    const pid_t group = ::tcgetpgrp(m_master);
    return group > 0 ? group : m_pid;
}

#ifdef __FreeBSD__
QString processName(int pid)
{
    kinfo_proc info{};
    std::size_t size = sizeof(info);
    const int what[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
    if (pid <= 0 || ::sysctl(what, 4, &info, &size, nullptr, 0) != 0 || size == 0) return {};
    return QString::fromLocal8Bit(info.ki_comm);
}

QString processFolder(int pid)
{
    kinfo_file info{};
    std::size_t size = sizeof(info);
    const int what[] = {CTL_KERN, KERN_PROC, KERN_PROC_CWD, pid};
    if (pid <= 0 || ::sysctl(what, 4, &info, &size, nullptr, 0) != 0 || size == 0) return {};
    return QFile::decodeName(info.kf_path);
}
#else
QString processName(int pid)
{
    QFile f(u"/proc/%1/comm"_s.arg(pid));
    return pid > 0 && f.open(QIODevice::ReadOnly) ? QString::fromLocal8Bit(f.readAll().trimmed()) : QString();
}

QString processFolder(int pid)
{
    return pid > 0 ? QFile::symLinkTarget(u"/proc/%1/cwd"_s.arg(pid)) : QString();
}
#endif

} // namespace nexit
