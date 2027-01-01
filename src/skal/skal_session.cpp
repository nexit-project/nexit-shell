#include "skal_session.h"

#include <QRegularExpression>

#include <algorithm>
#include <array>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

LogicalLine LogicalLine::at(const Screen &screen, qint64 row)
{
    while (row > screen.firstRow() && screen.line(row).wrapped) --row;
    LogicalLine out;
    bool first = true;
    for (; row < screen.endRow() && (first || screen.line(row).wrapped); ++row, first = false) {
        const auto &line = screen.line(row);
        const int n = line.length();
        for (int x = 0; x < n; ++x) {
            const auto &c = line.cells[std::size_t(x)];
            if (c.width == 0) continue;
            QString s = c.code ? QString::fromUcs4(&c.code, 1) : u" "_s;
            if (c.mark) s += QString::fromUcs4(&c.mark, 1);
            out.text += s;
            out.cells.insert(out.cells.end(), std::size_t(s.size()), {row, x});
            out.ends.insert(out.ends.end(), std::size_t(s.size()), {row, x + c.width});
        }
    }
    out.next = row;
    return out;
}

SkalSession::SkalSession(TerminalJob job, int scrollback, const MakeLink &link, QObject *parent)
    : QObject(parent), m_job(std::move(job)), m_screen(scrollback), m_link(link ? link() : std::make_unique<Pty>())
{
    m_screen.onAnswer = [this](const QByteArray &bytes) { send(bytes); };
    m_screen.onBell = [this] { emit rang(); };
    m_screen.onTitle = [this](QString title) {
        m_title = title.removeIf([](QChar c) { return c < u' ' || c == u'\x7f'; }).trimmed();
        emit changed();
    };
    m_look.setSingleShot(true);
    m_look.setInterval(250);
    connect(&m_look, &QTimer::timeout, this, [this] {
        const QString name = processName(m_link->foreground());
        if (!name.isEmpty() && std::exchange(m_process, name) != name) emit changed();
    });
    connect(m_link.get(), &TerminalLink::output, this, [this](const QByteArray &bytes) {
        m_screen.write(bytes);
        if (std::exchange(m_wasOther, m_screen.otherScreen()) != m_wasOther) {
            m_selection.reset(); // it was on the one that is gone
            m_scrolled.reset();
            emit flowed();
        }
        lookSoon();
        emit viewChanged();
    });
    connect(m_link.get(), &TerminalLink::exited, this, &SkalSession::onExit);
}

SkalSession::~SkalSession()
{
    m_link->disconnect(this);
}

// MARK: start and end

void SkalSession::resize(int columns, int rows)
{
    if (m_gone) return;
    if (columns == m_screen.columns() && rows == m_screen.rows() && m_started) return;
    std::vector<CellPos *> follow;
    if (m_selection) follow = {&m_selection->first, &m_selection->second};
    CellPos top{this->top(), 0};
    if (m_scrolled) follow.push_back(&top);
    const bool flows = columns != m_screen.columns();
    m_screen.resize(columns, rows, follow);
    if (m_scrolled) scrollTo(top.row);
    if (flows) emit flowed();
    if (!m_started) {
        m_started = true;
        m_age.start();
        if (const QString error = m_link->start(m_job, {columns, rows}); !error.isEmpty()) note(error);
        lookSoon();
    } else {
        m_link->resize({columns, rows});
    }
    emit viewChanged();
    emit changed(); // the size is in the title
}

void SkalSession::hangUp()
{
    m_gone = true;
    m_look.stop();
    m_link->disconnect(this);
    m_link->hangUp();
}

void SkalSession::note(const QString &text)
{
    m_over = true;
    m_screen.write("\x1b[!p\x1b[?1049l\r\n\x1b[2m[" + text.toUtf8() + "]\x1b[0m\r\n\x1b[?25l");
    m_scrolled.reset();
    emit viewChanged();
    emit changed();
}

void SkalSession::onExit(int status)
{
    m_look.stop();
    emit ended(status);
    // A shell that somebody left closes its pane, whatever its last command
    // returned. One that fails right away has something to say.
    const bool failed = status != 0 && m_age.elapsed() < 2000;
    if (m_job.argv.isEmpty() && !failed) {
        m_over = true;
        emit finished(status);
        return;
    }
    note(status == 0 ? u"Process completed"_s : u"Process exited with code %1"_s.arg(status));
}

// MARK: input

void SkalSession::send(const QByteArray &bytes)
{
    if (!m_over && !m_gone && m_started) m_link->write(bytes);
}

void SkalSession::type(const QByteArray &bytes)
{
    send(bytes);
    toEnd();
    lookSoon();
}

void SkalSession::paste(const QString &text)
{
    // Return is what the key sends. The end mark inside the text would let the
    // rest run as if it was typed.
    QString t = text;
    t.replace("\r\n"_L1, "\r"_L1).replace(u'\n', u'\r');
    if (m_screen.pastesMarked()) {
        static const QRegularExpression marks(u"\x1b\\[20[01]~"_s);
        // Removing one may make another.
        while (t.contains(marks)) t.remove(marks);
        t = "\x1b[200~"_L1 + t + "\x1b[201~"_L1;
    }
    clearSelection();
    type(t.toUtf8());
}

void SkalSession::clear()
{
    if (m_screen.otherScreen() || m_over) return;
    const bool idle = busy().isEmpty();
    m_screen.write("\x1b[2J\x1b[3J\x1b[H");
    if (idle) send("\x0c"); // the shell draws its prompt again
    clearSelection();
    toEnd();
    emit flowed();
    emit viewChanged();
}

void SkalSession::setFocused(bool focused)
{
    if (std::exchange(m_focused, focused) != focused && m_screen.reportsFocus()) send(focused ? "\x1b[I" : "\x1b[O");
}

// MARK: view

qint64 SkalSession::top() const
{
    return m_scrolled ? std::clamp(*m_scrolled, m_screen.firstRow(), m_screen.topRow()) : m_screen.topRow();
}

void SkalSession::scrollTo(qint64 row)
{
    const qint64 before = top();
    if (row >= m_screen.topRow()) m_scrolled.reset();
    else m_scrolled = std::max(row, m_screen.firstRow());
    if (top() != before) emit viewChanged();
}

void SkalSession::select(CellPos a, CellPos b)
{
    if (b < a) std::swap(a, b);
    m_selection = {a, b};
    emit viewChanged();
}

void SkalSession::clearSelection()
{
    if (!m_selection) return;
    m_selection.reset();
    emit viewChanged();
}

void SkalSession::selectAll()
{
    select({m_screen.firstRow(), 0}, {m_screen.endRow() - 1, m_screen.columns()});
}

QString SkalSession::selectedText() const
{
    if (!m_selection) return {};
    QString s = m_screen.text(m_selection->first, m_selection->second);
    while (s.endsWith(u'\n')) s.chop(1); // not the empty rows below the text
    return s;
}

void SkalSession::setMarks(std::vector<Mark> marks)
{
    if (marks.empty() && m_marks.empty()) return;
    m_marks = std::move(marks);
    emit viewChanged();
}

QString SkalSession::linkAt(CellPos at) const
{
    if (at.row < m_screen.firstRow() || at.row >= m_screen.endRow()) return {};
    static const QRegularExpression address(uR"((?:https?|ftp|file)://[^\s<>"'`{}|\\^]+)"_s);
    const auto line = LogicalLine::at(m_screen, at.row);
    for (auto it = address.globalMatch(line.text); it.hasNext();) {
        const auto match = it.next();
        QString url = match.captured();
        // What belongs to the sentence, not to the address.
        while (!url.isEmpty() && (u".,;:!?"_s.contains(url.back()) || (url.endsWith(u')') && !url.contains(u'(')) || (url.endsWith(u']') && !url.contains(u'[')))) url.chop(1);
        for (auto i = match.capturedStart(); i < match.capturedStart() + url.size(); ++i) {
            const auto a = line.cells[std::size_t(i)], b = line.ends[std::size_t(i)];
            if (a.row == at.row && at.x >= a.x && at.x < b.x) return url;
        }
    }
    return {};
}

// MARK: what runs

void SkalSession::lookSoon()
{
    if (!m_over && !m_gone && !m_look.isActive()) m_look.start();
}

QString SkalSession::busy() const
{
    const int own = m_link->pid();
    if (m_over || m_gone || own == 0) return {};
    const int front = m_link->foreground();
    if (m_job.argv.isEmpty() && front == own) return {};
    const QString name = processName(front);
    return name.isEmpty() ? processName(own) : name;
}

QString SkalSession::folder() const
{
    for (const int p : {m_link->foreground(), m_link->pid()})
        if (const QString dir = processFolder(p); !dir.isEmpty()) return dir;
    return m_job.dir;
}

QString SkalSession::title() const
{
    if (!m_title.isEmpty()) return m_title;
    if (!m_job.argv.isEmpty()) return m_job.argv.join(u' ');
    return m_process.isEmpty() ? u"Skal"_s : m_process;
}

QString SkalSession::windowTitle() const
{
    QStringList parts{m_title.isEmpty() ? qEnvironmentVariable("USER") : m_title, m_process, u"%1×%2"_s.arg(m_screen.columns()).arg(m_screen.rows())};
    parts.removeAll(QString());
    return parts.join(u" — "_s);
}

void SkalSession::setBell(bool on)
{
    if (std::exchange(m_bell, on) != on) emit changed();
}

} // namespace nexit
