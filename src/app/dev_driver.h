#pragma once

#include <QPointF>
#include <QQuickWindow>
#include <QStringList>

namespace nexit {

/// Plays a script of pointer and keys, and takes pictures. For looking at the
/// desktop without touching it: KLARA_SCRIPT=<file>, one command per line:
///   wait <ms> | move x y | click x y [right] | down x y | up x y
///   drag x1 y1 x2 y2 [ms] | key Ctrl+Up | hold Alt | let Alt | type <text>
///   choose open|save|folder (as a program does) | launch <app>
///   shot <file.png> | size w h | quit
class DevDriver : public QObject {
public:
    DevDriver(QQuickWindow *window, const QString &script, QObject *parent);

private:
    void next();
    /// How long the script waits after it.
    int run(const QStringList &words);
    void mouse(QEvent::Type type, QPointF at, Qt::MouseButton button = Qt::NoButton);
    void key(QEvent::Type type, const QString &combination);

    QQuickWindow *m_window;
    QStringList m_lines;
    Qt::MouseButtons m_buttons;
    Qt::KeyboardModifiers m_held;
};

} // namespace nexit
