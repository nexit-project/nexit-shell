#pragma once

#include "pty.h"
#include "screen.h"

#include <QColor>
#include <QElapsedTimer>
#include <QObject>
#include <QTimer>
#include <QtQmlIntegration/qqmlintegration.h>

#include <functional>
#include <memory>
#include <optional>

namespace nexit {

/// One program in one pane: its screen, its process and what the window shows
/// about it. It lives on while its tab is hidden.
class SkalSession : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(bool over MEMBER m_over NOTIFY changed)
    Q_PROPERTY(bool bell MEMBER m_bell NOTIFY changed)
    // Lines, for the scroll bar
    Q_PROPERTY(int lines READ lines NOTIFY viewChanged)
    Q_PROPERTY(int shownLines READ shownLines NOTIFY viewChanged)
    Q_PROPERTY(int topLine READ topLine WRITE setTopLine NOTIFY viewChanged)

public:
    using MakeLink = std::function<std::unique_ptr<TerminalLink>()>;
    using Range = std::pair<CellPos, CellPos>;
    struct Mark {
        Range range;
        bool current = false;
    };

    SkalSession(TerminalJob job, int scrollback, const MakeLink &link = {}, QObject *parent = nullptr);
    ~SkalSession() override;

    [[nodiscard]] Screen &screen() { return m_screen; }
    [[nodiscard]] const Screen &screen() const { return m_screen; }

    /// The program starts when the size is known for the first time.
    void resize(int columns, int rows);
    /// Ends the program but keeps the picture.
    void hangUp();
    /// It has ended; what it printed stays until a key is pressed.
    [[nodiscard]] bool over() const { return m_over; }

    // Input
    void send(const QByteArray &bytes);
    /// As if it came from the keyboard.
    void type(const QByteArray &bytes);
    void paste(const QString &text);
    /// Only the line that is being edited stays.
    void clear();
    /// Programs that asked (vim, tmux) hear whether they have the keyboard.
    void setFocused(bool focused);

    // What is seen of the text
    [[nodiscard]] qint64 top() const;
    void scrollTo(qint64 row);
    void scrollBy(int rows) { scrollTo(top() + rows); }
    void toEnd() { scrollTo(m_screen.topRow()); }
    [[nodiscard]] int lines() const { return int(m_screen.endRow() - m_screen.firstRow()); }
    [[nodiscard]] int shownLines() const { return m_screen.rows(); }
    [[nodiscard]] int topLine() const { return int(top() - m_screen.firstRow()); }
    void setTopLine(int n) { scrollTo(m_screen.firstRow() + n); }

    // Selection and marks
    [[nodiscard]] const std::optional<Range> &selection() const { return m_selection; }
    void select(CellPos a, CellPos b);
    void clearSelection();
    Q_INVOKABLE void selectAll();
    [[nodiscard]] QString selectedText() const;
    [[nodiscard]] const std::vector<Mark> &marks() const { return m_marks; }
    void setMarks(std::vector<Mark> marks);
    /// The address of a page or file at this place.
    [[nodiscard]] QString linkAt(CellPos at) const;

    // What runs in it
    /// The name of a program that closing would interrupt, or nothing.
    [[nodiscard]] QString busy() const;
    /// The folder the shell is in, for a new tab.
    [[nodiscard]] QString folder() const;
    [[nodiscard]] QString title() const;
    /// "ana — vim — 80×24"
    [[nodiscard]] QString windowTitle() const;
    void setBell(bool on);

signals:
    void changed();
    void viewChanged(); ///< The text, or which part of it is seen.
    void rang();
    void flowed();      ///< Rows have other numbers now.
    void finished(int status); ///< There is nothing left to show.
    void ended(int status);    ///< The program has ended, whatever is left to show.

private:
    void note(const QString &text);
    void onExit(int status);
    void lookSoon();

    TerminalJob m_job;
    Screen m_screen;
    std::unique_ptr<TerminalLink> m_link;
    bool m_started = false, m_over = false, m_gone = false, m_bell = false, m_focused = false, m_wasOther = false;
    QElapsedTimer m_age;
    std::optional<qint64> m_scrolled; ///< Nothing: the end is seen.
    std::optional<Range> m_selection;
    std::vector<Mark> m_marks;
    QString m_title, m_process;
    QTimer m_look;
};

/// A line as the program wrote it: what the screen wrapped is joined again,
/// with the place of every QChar.
struct LogicalLine {
    QString text;
    std::vector<CellPos> cells, ends; ///< Where each QChar is, and the cell after it.
    qint64 next = 0;                  ///< The row below it.

    static LogicalLine at(const Screen &screen, qint64 row);
};

} // namespace nexit
