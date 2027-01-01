#include "skal_window.h"

#include "skal_keys.h"

#include <QClipboard>
#include <QGuiApplication>

#include <algorithm>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
/// QML may still look at it in this turn of the event loop.
template<class T> void dropLater(std::unique_ptr<T> p)
{
    if (p) p.release()->deleteLater();
}
} // namespace

// MARK: panes

SkalPane::~SkalPane() = default;

void SkalPane::setRatio(double v)
{
    if (std::exchange(m_ratio, std::clamp(v, 0.05, 0.95)) != v) emit ratioChanged();
}

void SkalPane::collect(std::vector<SkalSession *> &out) const
{
    if (m_session) out.push_back(m_session.get());
    if (m_first) m_first->collect(out);
    if (m_second) m_second->collect(out);
}

bool SkalPane::split(const SkalSession *at, bool vertical, std::unique_ptr<SkalSession> &added)
{
    if (!m_session) return m_first->split(at, vertical, added) || m_second->split(at, vertical, added);
    if (m_session.get() != at) return false;
    m_first = std::make_unique<SkalPane>(std::move(m_session));
    m_second = std::make_unique<SkalPane>(std::move(added));
    m_vertical = vertical;
    m_ratio = 0.5;
    emit changed();
    emit ratioChanged();
    return true;
}

std::unique_ptr<SkalSession> SkalPane::remove(const SkalSession *s)
{
    if (m_session) return nullptr;
    for (auto *half : {&m_first, &m_second}) {
        if ((*half)->session() == s) {
            auto out = std::move((*half)->m_session);
            auto gone = std::move(*half), other = std::move(half == &m_first ? m_second : m_first);
            dropLater(std::move(gone));
            take(std::move(other));
            return out;
        }
        if (auto out = (*half)->remove(s)) return out;
    }
    return nullptr;
}

void SkalPane::take(std::unique_ptr<SkalPane> other)
{
    m_session = std::move(other->m_session);
    m_first = std::move(other->m_first);
    m_second = std::move(other->m_second);
    m_vertical = other->m_vertical;
    m_ratio = other->m_ratio;
    dropLater(std::move(other));
    emit changed();
    emit ratioChanged();
}

// MARK: tabs

std::vector<SkalSession *> SkalTab::sessions() const
{
    std::vector<SkalSession *> out;
    m_root.collect(out);
    return out;
}

void SkalTab::activate(SkalSession *s)
{
    if (std::exchange(m_active, s) != s) emit changed();
}

void SkalTab::setBell(bool on)
{
    if (std::exchange(m_bell, on) != on) emit changed();
}

void SkalTab::split(bool vertical, std::unique_ptr<SkalSession> added)
{
    auto *now = added.get();
    m_root.split(m_active, vertical, added);
    m_active = now;
    emit changed();
}

std::unique_ptr<SkalSession> SkalTab::remove(SkalSession *s)
{
    const auto order = sessions();
    const auto i = std::ranges::find(order, s) - order.begin();
    if (m_active == s && order.size() > 1) m_active = order[std::size_t(i > 0 ? i - 1 : 1)];
    auto out = m_root.remove(s);
    emit changed();
    return out;
}

// MARK: search

SkalSearch::SkalSearch(SkalSession *session) : m_session(session)
{
    connect(session, &SkalSession::flowed, this, [this] {
        scan();
        m_at = 0;
        show();
    });
}

SkalSearch::~SkalSearch()
{
    if (m_session) m_session->setMarks({});
}

void SkalSearch::find(const QString &query)
{
    m_query = query;
    m_at = 0;
    scan();
    show();
}

void SkalSearch::step(int by)
{
    const auto old = m_found.empty() ? std::optional<CellPos>() : m_found[std::size_t(m_at)].first;
    scan(); // there may be new output
    m_at = 0;
    if (const int n = count(); old && n > 0) {
        const auto same = std::ranges::find(m_found, *old, &SkalSession::Range::first);
        if (same != m_found.end()) m_at = (int(same - m_found.begin()) + by + n) % n;
    }
    show();
}

void SkalSearch::scan()
{
    m_found.clear();
    if (m_query.isEmpty() || !m_session) return;
    const auto &screen = m_session->screen();
    for (qint64 row = screen.endRow() - 1; row >= screen.firstRow() && count() < kMost; --row) {
        if (screen.line(row).wrapped && row > screen.firstRow()) continue;
        const auto line = LogicalLine::at(screen, row);
        std::vector<SkalSession::Range> here;
        for (qsizetype i = line.text.indexOf(m_query, 0, Qt::CaseInsensitive); i >= 0; i = line.text.indexOf(m_query, i + m_query.size(), Qt::CaseInsensitive))
            here.emplace_back(line.cells[std::size_t(i)], line.ends[std::size_t(i + m_query.size() - 1)]);
        m_found.insert(m_found.end(), here.rbegin(), here.rend());
    }
}

void SkalSearch::show()
{
    if (!m_session) return;
    std::vector<SkalSession::Mark> marks;
    for (int i = 0; i < count(); ++i) marks.push_back({m_found[std::size_t(i)], i == m_at});
    m_session->setMarks(std::move(marks));
    if (!m_found.empty()) {
        const qint64 row = m_found[std::size_t(m_at)].first.row, top = m_session->top();
        const int shown = m_session->screen().rows();
        // Two lines lie under the field itself.
        if (row < top + 3 || row >= top + shown) m_session->scrollTo(row - shown / 2);
    }
    emit changed();
}

// MARK: window

SkalWindow::SkalWindow(SkalSettings *settings, NewSession newSession, std::unique_ptr<SkalSession> first)
    : m_settings(settings), m_newSession(std::move(newSession))
{
    adopt(first.get());
    m_tabs.push_back(std::make_unique<SkalTab>(std::move(first)));
    connect(settings, &SkalSettings::changed, this, &SkalWindow::changed);
}

SkalWindow::~SkalWindow()
{
    for (auto *s : sessions()) s->disconnect(this);
}

QList<QObject *> SkalWindow::tabs() const
{
    QList<QObject *> out;
    for (const auto &t : m_tabs) out << t.get();
    return out;
}

double SkalWindow::fontSize() const
{
    return std::clamp(m_settings->fontSize() + m_zoom, SkalSettings::kLeastFont, SkalSettings::kMostFont);
}

QVariantMap SkalWindow::question() const
{
    if (!m_asked) return {};
    const auto &p = m_asked->programs;
    const bool one = p.size() == 1;
    return {{u"title"_s, one ? u"Do you want to terminate “%1”?"_s.arg(p.first()) : u"Do you want to terminate running programs?"_s},
            {u"message"_s, one ? u"Closing will end this program."_s : u"Closing will end: %1."_s.arg(p.join(u", "_s))}};
}

std::vector<SkalSession *> SkalWindow::sessions() const
{
    std::vector<SkalSession *> out;
    for (const auto &t : m_tabs) t->root()->collect(out);
    return out;
}

void SkalWindow::adopt(SkalSession *s)
{
    connect(s, &SkalSession::changed, this, [this, s] {
        if (s == active()) emit changed();
    });
    connect(s, &SkalSession::rang, this, [this, s] {
        for (const auto &t : m_tabs)
            if (t.get() != tab() && t->has(s)) t->setBell(true);
    });
    connect(s, &SkalSession::finished, this, [this, s] { remove(s); });
}

std::unique_ptr<SkalSession> SkalWindow::another()
{
    auto s = m_newSession(active()->folder());
    adopt(s.get());
    return s;
}

void SkalWindow::newTab()
{
    m_tabs.insert(m_tabs.begin() + m_current + 1, std::make_unique<SkalTab>(another()));
    emit tabsChanged();
    select(m_current + 1);
}

void SkalWindow::select(int index)
{
    if (index < 0 || index >= int(m_tabs.size())) return;
    closeSearch();
    m_current = index;
    tab()->setBell(false);
    emit changed();
}

void SkalWindow::step(int by)
{
    const int n = int(m_tabs.size());
    select((m_current + by + n) % n);
}

void SkalWindow::split(bool vertical)
{
    closeSearch();
    tab()->split(vertical, another());
    emit changed();
}

void SkalWindow::activate(SkalSession *s)
{
    if (active() == s || !tab()->has(s)) return;
    closeSearch();
    tab()->activate(s);
    emit changed();
}

void SkalWindow::stepPane(int by)
{
    const auto all = tab()->sessions();
    const int n = int(all.size()), i = int(std::ranges::find(all, active()) - all.begin());
    activate(all[std::size_t((i + by + n) % n)]);
}

// MARK: closing

void SkalWindow::ask(const std::vector<SkalSession *> &what, std::function<void()> then)
{
    QStringList busy;
    for (const auto *s : what) busy << s->busy();
    busy.removeAll(QString());
    busy.removeDuplicates();
    if (busy.isEmpty()) return then();
    m_asked = {busy, std::move(then)};
    emit changed();
}

void SkalWindow::answer(bool yes)
{
    if (!m_asked) return;
    const auto then = std::exchange(m_asked, std::nullopt)->then;
    emit changed();
    if (yes) then();
}

void SkalWindow::closePane(SkalSession *s)
{
    ask({s}, [this, p = QPointer(s)] {
        if (p) remove(p);
    });
}

void SkalWindow::closeTab(int index)
{
    if (index < 0 || index >= int(m_tabs.size())) return;
    const auto all = m_tabs[std::size_t(index)]->sessions();
    std::vector<QPointer<SkalSession>> there(all.begin(), all.end());
    ask(all, [this, there] {
        for (const auto &s : there)
            if (s) remove(s);
    });
}

bool SkalWindow::mayClose()
{
    if (m_confirmed) return true;
    bool now = false;
    ask(sessions(), [&now] { now = true; }); // at once if nothing runs
    if (now) return true;
    m_asked->then = [this] {
        m_confirmed = true;
        if (close) close();
    };
    return false;
}

void SkalWindow::remove(SkalSession *s)
{
    const auto it = std::ranges::find_if(m_tabs, [&](const auto &t) { return t->has(s); });
    if (it == m_tabs.end()) return;
    const int i = int(it - m_tabs.begin());
    if (m_tabs.size() == 1 && !tab()->divided()) {
        // The picture stays while the window fades out.
        m_confirmed = true;
        if (close) close();
        return;
    }
    if (m_search && m_search->session() == s) closeSearch();
    s->disconnect(this);
    s->hangUp();
    if ((*it)->divided()) {
        dropLater((*it)->remove(s));
    } else {
        auto gone = std::move(*it);
        m_tabs.erase(it);
        if (m_current > i || m_current >= int(m_tabs.size())) --m_current;
        tab()->setBell(false);
        emit tabsChanged();
        dropLater(std::move(gone));
    }
    emit changed();
}

// MARK: search

void SkalWindow::openSearch()
{
    if (!m_search) m_search = std::make_unique<SkalSearch>(active());
    emit changed();
    emit searchWanted();
}

void SkalWindow::closeSearch()
{
    if (!m_search) return;
    dropLater(std::move(m_search));
    active()->setMarks({});
    emit changed();
}

// MARK: actions

void SkalWindow::copy() const
{
    if (const QString text = active()->selectedText(); !text.isEmpty()) QGuiApplication::clipboard()->setText(text);
}

void SkalWindow::paste()
{
    if (const QString text = QGuiApplication::clipboard()->text(); !text.isEmpty()) active()->paste(text);
}

void SkalWindow::zoom(double size)
{
    m_zoom = std::clamp(size, SkalSettings::kLeastFont, SkalSettings::kMostFont) - m_settings->fontSize();
    emit changed();
}

void SkalWindow::closeSettings()
{
    m_settingsOpen = false;
    emit changed();
}

bool SkalWindow::can(const QString &action) const
{
    if (action == "copy"_L1) return active()->selection().has_value();
    if (action == "next_tab"_L1 || action == "previous_tab"_L1) return m_tabs.size() > 1;
    if (action == "next_pane"_L1 || action == "previous_pane"_L1) return tab()->divided();
    if (action == "clear"_L1) return !active()->screen().otherScreen() && !active()->over();
    if (action == "font_bigger"_L1) return fontSize() < SkalSettings::kMostFont;
    if (action == "font_smaller"_L1) return fontSize() > SkalSettings::kLeastFont;
    if (action == "font_default"_L1) return m_zoom != 0;
    return true;
}

void SkalWindow::act(const QString &action)
{
    if (!perform(action) && otherwise) otherwise(action);
}

bool SkalWindow::perform(const QString &action)
{
    static const QStringList always{u"about"_s, u"help"_s, u"minimize"_s, u"zoom"_s, u"snap_left"_s, u"snap_right"_s, u"enter_fullscreen"_s, u"close_window"_s,
                                    u"quit"_s, u"new_window"_s, u"hide"_s, u"hide_others"_s, u"show_all"_s, u"bring_all_to_front"_s};
    if (modal() && !always.contains(action)) return true;
    if (action == "new_window"_L1) {
        if (!openWindow) return false;
        openWindow(active()->folder());
    } else if (action == "new_tab"_L1) newTab();
    else if (action == "split_right"_L1) split(false);
    else if (action == "split_down"_L1) split(true);
    else if (action == "close_pane"_L1) closePane(active());
    else if (action == "copy"_L1) copy();
    else if (action == "paste"_L1) paste();
    else if (action == "select_all"_L1) active()->selectAll();
    else if (action == "clear"_L1) active()->clear();
    else if (action == "find"_L1) openSearch();
    else if (action == "find_next"_L1) m_search ? m_search->step(-1) : openSearch();
    else if (action == "find_previous"_L1) m_search ? m_search->step(1) : openSearch();
    else if (action == "font_default"_L1) zoom(m_settings->fontSize());
    else if (action == "font_bigger"_L1) zoom(fontSize() + 1);
    else if (action == "font_smaller"_L1) zoom(fontSize() - 1);
    else if (action == "next_tab"_L1) step(1);
    else if (action == "previous_tab"_L1) step(-1);
    else if (action == "next_pane"_L1) stepPane(1);
    else if (action == "previous_pane"_L1) stepPane(-1);
    else if (action == "settings"_L1) {
        m_settingsOpen = true;
        emit changed();
    } else if (action.startsWith("tab_"_L1)) select(QStringView(action).sliced(4).toInt() - 1);
    else return false; // minimize, zoom, quit… are the desktop's
    return true;
}

// MARK: keys

bool SkalWindow::scrollKey(const QKeyEvent &e)
{
    auto *s = active();
    if (!(e.modifiers() & Qt::ShiftModifier) || s->screen().otherScreen()) return false;
    const int page = std::max(1, s->screen().rows() * 9 / 10);
    switch (e.key()) {
    case Qt::Key_PageUp: s->scrollBy(-page); return true;
    case Qt::Key_PageDown: s->scrollBy(page); return true;
    case Qt::Key_Home: s->scrollTo(s->screen().firstRow()); return true;
    case Qt::Key_End: s->toEnd(); return true;
    default: return false;
    }
}

void SkalWindow::key(const QKeyEvent &e)
{
    if (e.type() != QEvent::KeyPress || isModifier(e.key())) return;
    if (modal()) {
        if (e.isAutoRepeat()) return;
        const bool yes = e.key() == Qt::Key_Return || e.key() == Qt::Key_Enter;
        if (!yes && e.key() != Qt::Key_Escape) return;
        return m_asked ? answer(yes) : closeSettings();
    }
    if (const QString action = skalShortcut(e); !action.isEmpty()) {
        // Holding the key for Close must not close everything.
        if (!e.isAutoRepeat() || action.startsWith("font_"_L1) || action == "paste"_L1) act(action);
        return;
    }
    if (e.modifiers() & Qt::MetaModifier) return; // never types
    auto *s = active();
    if (s->over()) {
        if (!e.isAutoRepeat()) remove(s);
        return;
    }
    if (scrollKey(e)) return;
    const QByteArray bytes = keyBytes(e, s->screen());
    if (bytes.isEmpty()) return;
    s->clearSelection();
    s->type(bytes);
}

bool SkalWindow::searchKey(int key, int modifiers, int scanCode)
{
    const auto mods = Qt::KeyboardModifiers(modifiers);
    if (key == Qt::Key_Escape) {
        closeSearch();
        return true;
    }
    if (key == Qt::Key_Return || key == Qt::Key_Enter) {
        if (m_search) m_search->step(mods & Qt::ShiftModifier ? -1 : 1);
        return true;
    }
    const QString action = skalShortcut(QKeyEvent(QEvent::KeyPress, key, mods, quint32(scanCode), 0, 0));
    if (action.isEmpty() || action == "copy"_L1 || action == "paste"_L1 || action == "select_all"_L1) return false;
    if (action == "close_pane"_L1) closeSearch();
    else act(action);
    return true;
}

} // namespace nexit
