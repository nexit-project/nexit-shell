#pragma once

#include "skal_session.h"
#include "skal_settings.h"

#include <QKeyEvent>
#include <QPointer>
#include <QVariantMap>

#include <algorithm>
#include <functional>
#include <memory>
#include <vector>

namespace nexit {

class SkalWindow;

/// A pane, or a division of one into two.
class SkalPane : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(nexit::SkalSession *session READ session NOTIFY changed) ///< Null: it is divided.
    Q_PROPERTY(bool vertical MEMBER m_vertical NOTIFY changed)          ///< One below the other.
    Q_PROPERTY(nexit::SkalPane *first READ first NOTIFY changed)
    Q_PROPERTY(nexit::SkalPane *second READ second NOTIFY changed)
    Q_PROPERTY(double ratio MEMBER m_ratio WRITE setRatio NOTIFY ratioChanged) ///< Share of the first.

public:
    explicit SkalPane(std::unique_ptr<SkalSession> session) : m_session(std::move(session)) {}
    ~SkalPane() override;

    [[nodiscard]] SkalSession *session() const { return m_session.get(); }
    [[nodiscard]] SkalPane *first() const { return m_first.get(); }
    [[nodiscard]] SkalPane *second() const { return m_second.get(); }
    void setRatio(double v);
    void collect(std::vector<SkalSession *> &out) const;
    /// The pane with this session becomes two.
    bool split(const SkalSession *at, bool vertical, std::unique_ptr<SkalSession> &added);
    /// The other half takes its place. Not for the only pane.
    std::unique_ptr<SkalSession> remove(const SkalSession *s);

signals:
    void changed();
    void ratioChanged();

private:
    void take(std::unique_ptr<SkalPane> other);

    std::unique_ptr<SkalSession> m_session;
    std::unique_ptr<SkalPane> m_first, m_second;
    bool m_vertical = false;
    double m_ratio = 0.5;
};

class SkalTab : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(nexit::SkalPane *root READ root CONSTANT)
    Q_PROPERTY(nexit::SkalSession *active READ active NOTIFY changed)
    Q_PROPERTY(bool divided READ divided NOTIFY changed)
    Q_PROPERTY(bool bell MEMBER m_bell NOTIFY changed) ///< Rang while it was not shown.

public:
    explicit SkalTab(std::unique_ptr<SkalSession> session) : m_active(session.get()), m_root(std::move(session)) {}

    [[nodiscard]] SkalPane *root() { return &m_root; }
    [[nodiscard]] SkalSession *active() const { return m_active; }
    [[nodiscard]] bool divided() const { return m_root.first() != nullptr; }
    [[nodiscard]] std::vector<SkalSession *> sessions() const;
    [[nodiscard]] bool has(const SkalSession *s) const { return std::ranges::contains(sessions(), s); }
    void activate(SkalSession *s);
    void setBell(bool on);
    void split(bool vertical, std::unique_ptr<SkalSession> added);
    std::unique_ptr<SkalSession> remove(SkalSession *s);

signals:
    void changed();

private:
    SkalSession *m_active;
    SkalPane m_root;
    bool m_bell = false;
};

/// Find in one terminal. Matches count from the newest.
class SkalSearch : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QString query MEMBER m_query WRITE find NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)
    Q_PROPERTY(int position READ position NOTIFY changed) ///< 1 is the newest; 0: none.
    Q_PROPERTY(bool more READ more NOTIFY changed)        ///< There are more than are counted.

public:
    static constexpr int kMost = 1000;

    explicit SkalSearch(SkalSession *session);
    ~SkalSearch() override;

    [[nodiscard]] SkalSession *session() const { return m_session; }
    void find(const QString &query);
    /// 1: the next older one, -1: the next newer one.
    Q_INVOKABLE void step(int by);
    [[nodiscard]] int count() const { return int(m_found.size()); }
    [[nodiscard]] int position() const { return m_found.empty() ? 0 : m_at + 1; }
    [[nodiscard]] bool more() const { return count() >= kMost; }

signals:
    void changed();

private:
    void scan();
    void show();

    QPointer<SkalSession> m_session;
    std::vector<SkalSession::Range> m_found;
    QString m_query;
    int m_at = 0;
};

/// One window of Skal: tabs, panes, and what it asks.
class SkalWindow : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("")
    Q_PROPERTY(QList<QObject *> tabs READ tabs NOTIFY tabsChanged)
    Q_PROPERTY(int current READ current WRITE select NOTIFY changed)
    Q_PROPERTY(nexit::SkalTab *tab READ tab NOTIFY changed)
    Q_PROPERTY(nexit::SkalSession *active READ active NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(double fontSize READ fontSize NOTIFY changed)
    Q_PROPERTY(QVariantMap question READ question NOTIFY changed) ///< {title, message}; empty: none.
    Q_PROPERTY(bool settingsOpen MEMBER m_settingsOpen NOTIFY changed)
    Q_PROPERTY(bool modal READ modal NOTIFY changed)
    Q_PROPERTY(nexit::SkalSearch *search READ search NOTIFY changed)

public:
    using NewSession = std::function<std::unique_ptr<SkalSession>(const QString &dir)>;

    SkalWindow(SkalSettings *settings, NewSession newSession, std::unique_ptr<SkalSession> first);
    ~SkalWindow() override;

    // What only the desktop can do
    std::function<void()> close;
    std::function<void(const QString &dir)> openWindow;
    std::function<void(const QString &action)> otherwise;

    [[nodiscard]] QList<QObject *> tabs() const;
    [[nodiscard]] int current() const { return m_current; }
    [[nodiscard]] SkalTab *tab() const { return m_tabs[std::size_t(m_current)].get(); }
    [[nodiscard]] SkalSession *active() const { return tab()->active(); }
    [[nodiscard]] QString title() const { return active()->windowTitle(); }
    [[nodiscard]] double fontSize() const;
    [[nodiscard]] QVariantMap question() const;
    /// A panel in the window has the keyboard.
    [[nodiscard]] bool modal() const { return m_asked || m_settingsOpen; }
    [[nodiscard]] SkalSearch *search() const { return m_search.get(); }
    [[nodiscard]] std::vector<SkalSession *> sessions() const;

    void select(int index);
    Q_INVOKABLE void activate(nexit::SkalSession *s);
    Q_INVOKABLE void closeTab(int index);
    void closePane(SkalSession *s);
    Q_INVOKABLE void answer(bool yes);
    Q_INVOKABLE void closeSettings();
    Q_INVOKABLE void closeSearch();

    /// An action of the menus. False: it is the desktop's.
    bool perform(const QString &action);
    Q_INVOKABLE void act(const QString &action);
    /// What can be done now: {copy: true, …}, for menus.
    [[nodiscard]] bool can(const QString &action) const;
    /// Whether it may close now; if not, it asks first and closes then.
    bool mayClose();

    void key(const QKeyEvent &e);
    /// A shortcut while the search field has the keyboard.
    Q_INVOKABLE bool searchKey(int key, int modifiers, int scanCode);

signals:
    void changed();
    void tabsChanged();
    void searchWanted(); ///< Its field takes the keyboard.

private:
    struct Question {
        QStringList programs;
        std::function<void()> then;
    };
    std::unique_ptr<SkalSession> another();
    void adopt(SkalSession *s);
    void newTab();
    void split(bool vertical);
    void step(int by);
    void stepPane(int by);
    void ask(const std::vector<SkalSession *> &what, std::function<void()> then);
    void remove(SkalSession *s);
    void openSearch();
    void copy() const;
    void paste();
    void zoom(double size);
    bool scrollKey(const QKeyEvent &e);

    SkalSettings *m_settings;
    NewSession m_newSession;
    std::vector<std::unique_ptr<SkalTab>> m_tabs;
    int m_current = 0;
    double m_zoom = 0; ///< Added to the font size of the settings.
    std::optional<Question> m_asked;
    bool m_settingsOpen = false;
    bool m_confirmed = false; ///< The person agreed to lose what runs.
    std::unique_ptr<SkalSearch> m_search;
};

} // namespace nexit
