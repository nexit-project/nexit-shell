#include "text_head.h"

#include "task.h"

#include <QFile>

namespace nexit {

namespace {

std::optional<QString> headOf(const QString &path)
{
    static constexpr qint64 kMost = 64 * 1024;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) return std::nullopt;
    const QByteArray bytes = f.read(kMost);
    if (bytes.first(std::min<qsizetype>(4096, bytes.size())).contains('\0')) return std::nullopt;
    return QString::fromUtf8(bytes) + (f.atEnd() ? QString() : QStringLiteral("\n…"));
}

} // namespace

void TextHead::setPath(const QString &path)
{
    if (path == m_path) return;
    m_path = path;
    m_text.clear();
    m_failed = false;
    emit changed();
    if (path.isEmpty()) return;
    [](TextHead *self, QString path) -> Task<> {
        const auto head = co_await Background(self, [path] { return headOf(path); });
        if (path != self->m_path) co_return;
        self->m_text = head.value_or(QString());
        self->m_failed = !head;
        emit self->changed();
    }(this, path).detach();
}

} // namespace nexit
