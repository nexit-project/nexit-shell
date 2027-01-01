#include "compositor.h"

#include <QClipboard>
#include <QGuiApplication>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
/// Names programs have for plain text in UTF-8.
const QStringList kText{u"text/plain;charset=utf-8"_s, u"UTF8_STRING"_s};
} // namespace

Compositor::Compositor()
{
    setRetainedSelectionEnabled(true);
    connect(QGuiApplication::clipboard(), &QClipboard::dataChanged, this, &Compositor::offer);
}

void Compositor::retainedSelectionReceived(QMimeData *data)
{
    if (m_offering || data->formats().isEmpty()) return;
    auto *copy = new QMimeData;
    for (const auto &format : data->formats()) copy->setData(format, data->data(format));
    for (const auto &format : kText)
        if (!copy->hasText() && data->hasFormat(format)) copy->setText(QString::fromUtf8(data->data(format)));
    m_shared = copy;
    QGuiApplication::clipboard()->setMimeData(copy);
}

void Compositor::offer()
{
    const auto *data = QGuiApplication::clipboard()->mimeData();
    if (!data || data == m_shared || data->formats().isEmpty()) return;
    m_shared = data;
    QMimeData all;
    for (const auto &format : data->formats())
        if (const QByteArray bytes = data->data(format); !bytes.isEmpty()) all.setData(format, bytes);
    if (data->hasText())
        for (const auto &format : kText) all.setData(format, data->text().toUtf8());
    m_offering = true;
    overrideSelection(&all);
    m_offering = false;
}

} // namespace nexit
