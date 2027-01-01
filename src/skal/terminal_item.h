#pragma once

#include "skal_session.h"
#include "skal_settings.h"
#include "skal_window.h"

#include <QElapsedTimer>
#include <QFont>
#include <QHash>
#include <QPointer>
#include <QQuickPaintedItem>
#include <QRawFont>
#include <QTimer>

namespace nexit {

/// Shows a session, and gives it the mouse and, while it is active, the keys.
class TerminalItem : public QQuickPaintedItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(nexit::SkalSession *session READ session WRITE setSession NOTIFY sessionChanged)
    Q_PROPERTY(nexit::SkalWindow *window MEMBER m_window NOTIFY sessionChanged) ///< Gets the keys.
    Q_PROPERTY(nexit::SkalSettings *settings READ settings WRITE setSettings NOTIFY sessionChanged)
    Q_PROPERTY(double fontSize MEMBER m_fontSize WRITE setFontSize NOTIFY fontSizeChanged)
    Q_PROPERTY(bool active MEMBER m_active WRITE setActive NOTIFY activeChanged) ///< It has the keyboard.

public:
    explicit TerminalItem(QQuickItem *parent = nullptr);
    ~TerminalItem() override;

    void paint(QPainter *painter) override;

    [[nodiscard]] SkalSession *session() const { return m_session; }
    void setSession(SkalSession *s);
    [[nodiscard]] SkalSettings *settings() const { return m_settings; }
    void setSettings(SkalSettings *s);
    void setFontSize(double v);
    void setActive(bool v);
    [[nodiscard]] QSizeF cellSize() const { return m_cell; }

signals:
    void sessionChanged();
    void fontSizeChanged();
    void activeChanged();
    void pressed(); ///< Somebody turns to this pane.
    void menuWanted(QPointF at, const QString &link);
    void linkWanted(const QString &link);

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void keyPressEvent(QKeyEvent *e) override;
    void inputMethodEvent(QInputMethodEvent *e) override;
    [[nodiscard]] QVariant inputMethodQuery(Qt::InputMethodQuery query) const override;
    void mousePressEvent(QMouseEvent *e) override;
    void mouseMoveEvent(QMouseEvent *e) override;
    void mouseReleaseEvent(QMouseEvent *e) override;
    void mouseDoubleClickEvent(QMouseEvent *e) override { mousePressEvent(e); }
    void mouseUngrabEvent() override;
    void hoverMoveEvent(QHoverEvent *e) override;
    void wheelEvent(QWheelEvent *e) override;

private:
    struct Face {
        QFont font;
        QRawFont raw;
        QHash<char32_t, quint32> glyphs; ///< 0: another font has it.
    };
    enum class Selecting { No, Characters, Words, Lines };

    void setFonts();
    void fit();
    Face &face(quint16 flags);
    void paintRow(QPainter &p, qint64 row, double y);
    void paintCursor(QPainter &p);
    void paintRange(QPainter &p, const SkalSession::Range &r, QColor color) const;
    void paintGlyph(QPainter &p, const Cell &cell, QPointF at, QColor color);
    [[nodiscard]] double yOf(qint64 row) const;
    /// The cell at a point; `between`: the nearest edge between two cells.
    [[nodiscard]] CellPos cellAt(QPointF at, bool between = false) const;
    [[nodiscard]] bool toProgram(Qt::KeyboardModifiers mods) const;
    void report(std::optional<Screen::Button> button, Screen::Act act, QPointF at, Qt::KeyboardModifiers mods);
    void extend(QPointF to);
    [[nodiscard]] SkalSession::Range unitAt(QPointF at) const;

    QPointer<SkalSession> m_session;
    QPointer<SkalSettings> m_settings;
    QPointer<SkalWindow> m_window;
    double m_fontSize = 13;
    bool m_active = false, m_ready = false, m_fitting = false;
    QSizeF m_cell{8, 16};
    double m_baseline = 12;
    Face m_faces[4];

    Selecting m_selecting = Selecting::No;
    SkalSession::Range m_anchor;
    QPointF m_pressAt, m_dragAt;
    std::optional<Screen::Button> m_reported; ///< The program knows it is down.
    bool m_moved = false;
    int m_clicks = 0;
    QElapsedTimer m_clickTime;
    QTimer m_scroll; ///< While a selection goes beyond the edge.
    CellPos m_hover{-1, -1};
    double m_wheel = 0;
    QString m_composing;
};

/// Draws frames, blocks and prompt arrows to fill the cell exactly: those of a
/// font leave gaps between lines. False: the font has to draw it.
bool paintBoxGlyph(QPainter &p, const QRectF &cell, char32_t code, QColor color);

} // namespace nexit
