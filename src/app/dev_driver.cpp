#include "dev_driver.h"

#include "files/files_service.h"
#include "sora.h"

#include <QFile>
#include <QGuiApplication>
#include <QKeySequence>
#include <QMouseEvent>
#include <QTimer>

namespace nexit {

using namespace Qt::StringLiterals;

DevDriver::DevDriver(QQuickWindow *window, const QString &script, QObject *parent) : QObject(parent), m_window(window)
{
    QFile file(script);
    if (!file.open(QIODevice::ReadOnly)) return;
    m_lines = QString::fromUtf8(file.readAll()).split(u'\n', Qt::SkipEmptyParts);
    QTimer::singleShot(1000, this, &DevDriver::next);
}

void DevDriver::next()
{
    if (m_lines.isEmpty()) return;
    const int wait = run(m_lines.takeFirst().split(u' ', Qt::SkipEmptyParts));
    QTimer::singleShot(wait, this, &DevDriver::next);
}

int DevDriver::run(const QStringList &words)
{
    const QString what = words.value(0);
    const auto n = [&](int i) { return words.value(i).toDouble(); };
    const QPointF at(n(1), n(2));
    if (what == "wait"_L1) return words.value(1).toInt();
    if (what == "quit"_L1) QGuiApplication::quit();
    else if (what == "size"_L1) m_window->resize(words.value(1).toInt(), words.value(2).toInt());
    else if (what == "shot"_L1) m_window->grabWindow().save(words.value(1));
    else if (what == "move"_L1) mouse(QEvent::MouseMove, at);
    else if (what == "down"_L1) { mouse(QEvent::MouseMove, at); mouse(QEvent::MouseButtonPress, at, Qt::LeftButton); }
    else if (what == "up"_L1) mouse(QEvent::MouseButtonRelease, at, Qt::LeftButton);
    else if (what == "click"_L1) {
        const auto button = words.value(3) == "right"_L1 ? Qt::RightButton : Qt::LeftButton;
        mouse(QEvent::MouseMove, at);
        mouse(QEvent::MouseButtonPress, at, button);
        mouse(QEvent::MouseButtonRelease, at, button);
    } else if (what == "drag"_L1) {
        QStringList steps{u"down %1 %2"_s.arg(n(1)).arg(n(2))};
        const int count = 20, ms = words.size() > 5 ? words.value(5).toInt() : 300;
        for (int i = 1; i <= count; ++i) {
            const double f = double(i) / count;
            steps << u"move %1 %2"_s.arg(n(1) + (n(3) - n(1)) * f).arg(n(2) + (n(4) - n(2)) * f) << u"wait %1"_s.arg(ms / count);
        }
        m_lines = steps + QStringList{u"up %1 %2"_s.arg(n(3)).arg(n(4))} + m_lines;
    } else if (what == "key"_L1) { key(QEvent::KeyPress, words.value(1)); key(QEvent::KeyRelease, words.value(1)); }
    else if (what == "hold"_L1) key(QEvent::KeyPress, words.value(1));
    else if (what == "let"_L1) key(QEvent::KeyRelease, words.value(1));
    else if (what == "launch"_L1) Sora::create(nullptr, nullptr)->shell()->activate(words.value(1));
    else if (what == "choose"_L1) {
        ChooserRequest r{.appId = kFilesAppId, .multiple = true, .name = u"untitled.txt"_s};
        r.kind = words.value(1) == "save"_L1 ? ChooserRequest::SaveFile : words.value(1) == "folder"_L1 ? ChooserRequest::OpenFolder : ChooserRequest::OpenFile;
        if (r.kind == ChooserRequest::OpenFile) r.filters = {{u"Images"_s, {}, {u"image/*"_s}}, {u"All Files"_s, {u"*"_s}, {}}};
        r.choices = {{u"encoding"_s, u"Encoding:"_s, {{u"utf8"_s, u"UTF-8"_s}, {u"latin1"_s, u"Latin 1"_s}}, u"utf8"_s}, {u"backup"_s, u"Keep a backup"_s, {}, u"true"_s}};
        FilesService::create(nullptr, nullptr)->choose(r);
    } else if (what == "type"_L1) {
        for (const QChar c : words.mid(1).join(u' ')) {
            QKeyEvent e(QEvent::KeyPress, c.toUpper().unicode(), {}, QString(c));
            QCoreApplication::sendEvent(m_window, &e);
        }
    }
    return 0;
}

void DevDriver::mouse(QEvent::Type type, QPointF at, Qt::MouseButton button)
{
    if (type == QEvent::MouseButtonPress) m_buttons |= button;
    if (type == QEvent::MouseButtonRelease) m_buttons &= ~button;
    QMouseEvent e(type, at, m_window->mapToGlobal(at), button, m_buttons, m_held);
    QCoreApplication::sendEvent(m_window, &e);
}

void DevDriver::key(QEvent::Type type, const QString &combination)
{
    QString name = combination;
    name.replace("Super"_L1, "Meta"_L1);
    static const QHash<QString, std::pair<Qt::Key, Qt::KeyboardModifier>> modifiers{
        {u"Alt"_s, {Qt::Key_Alt, Qt::AltModifier}}, {u"Shift"_s, {Qt::Key_Shift, Qt::ShiftModifier}},
        {u"Ctrl"_s, {Qt::Key_Control, Qt::ControlModifier}}, {u"Meta"_s, {Qt::Key_Meta, Qt::MetaModifier}}};
    int code;
    Qt::KeyboardModifiers mods = m_held;
    if (const auto it = modifiers.constFind(name); it != modifiers.cend()) {
        code = it->first;
        m_held.setFlag(it->second, type == QEvent::KeyPress);
    } else {
        const auto combined = QKeySequence(name)[0];
        code = combined.key();
        mods |= combined.keyboardModifiers();
    }
    // The person uses another window meanwhile.
    if (!m_window->isActive()) {
        QFocusEvent in(QEvent::FocusIn);
        QCoreApplication::sendEvent(m_window, &in);
    }
    QKeyEvent e(type, code, mods);
    QCoreApplication::sendEvent(m_window, &e);
}

} // namespace nexit
