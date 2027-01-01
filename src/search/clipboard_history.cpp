#include "clipboard_history.h"

#include "core/json_file.h"

#include <QBuffer>
#include <QClipboard>
#include <QGuiApplication>
#include <QImageReader>

#include <algorithm>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
ClipboardHistory *s_instance = nullptr;
/// Password managers mark with it what nobody may keep.
const QString kSecret = u"x-kde-passwordManagerHint"_s;
} // namespace

ClipboardHistory::ClipboardHistory(ShellController *shell, QString config, QObject *parent)
    : QObject(parent), m_shell(shell), m_config(std::move(config)), m_remember(readJson(m_config)["remember"_L1].toBool(true))
{
    s_instance = this;
    connect(QGuiApplication::clipboard(), &QClipboard::dataChanged, this, [this] { add(QGuiApplication::clipboard()->mimeData()); });
}

ClipboardHistory::~ClipboardHistory()
{
    m_shell->setModal(this, false);
    if (s_instance == this) s_instance = nullptr;
}

ClipboardHistory *ClipboardHistory::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    return s_instance;
}

void ClipboardHistory::setRemember(bool on)
{
    if (std::exchange(m_remember, on) == on) return;
    if (!on) m_items.clear();
    writeJson(m_config, {{u"remember"_s, on}});
    emit changed();
}

// MARK: what was copied

void ClipboardHistory::add(const QMimeData *data)
{
    if (!data || !m_remember || data->hasFormat(kSecret)) return;
    if (data->hasText()) return addText(data->text());
    if (data->hasFormat(u"image/png"_s)) return addPicture(data->data(u"image/png"_s));
    if (!data->hasImage()) return;
    QByteArray png;
    QBuffer out(&png);
    out.open(QIODevice::WriteOnly);
    if (data->imageData().value<QImage>().save(&out, "PNG")) addPicture(png);
}

void ClipboardHistory::addText(const QString &text)
{
    if (!text.trimmed().isEmpty()) put({.text = text});
}

void ClipboardHistory::addPicture(const QByteArray &png)
{
    if (!png.isEmpty() && png.size() <= kMostPictures) put({.png = png});
}

void ClipboardHistory::put(Item item)
{
    if (!m_remember) return;
    const auto it = std::ranges::find_if(m_items, [&](const Item &i) { return i.text == item.text && i.png == item.png; });
    item.number = it == m_items.end() ? ++m_last : it->number;
    if (it != m_items.end()) m_items.erase(it);
    m_items.insert(m_items.begin(), std::move(item));
    if (m_items.size() > kMost) m_items.pop_back();
    qint64 bytes = 0;
    std::erase_if(m_items, [&](const Item &i) { return !i.png.isEmpty() && (bytes += i.png.size()) > kMostPictures; });
    emit changed();
}

void ClipboardHistory::remove(int number)
{
    if (std::erase_if(m_items, [&](const Item &i) { return i.number == number; })) emit changed();
}

void ClipboardHistory::clear()
{
    m_items.clear();
    emit changed();
}

QByteArray ClipboardHistory::pictureOf(int number) const
{
    const auto it = std::ranges::find(m_items, number, &Item::number);
    return it == m_items.end() ? QByteArray() : it->png;
}

// MARK: the panel

void ClipboardHistory::show()
{
    if (m_open) return;
    m_open = true;
    m_shell->setAppGrid(false);
    m_shell->dismissSpread();
    m_shell->setModal(this, true);
    emit openChanged();
}

void ClipboardHistory::close()
{
    if (!m_open) return;
    m_open = false;
    m_shell->setModal(this, false);
    emit openChanged();
}

QVariantList ClipboardHistory::find(const QString &query) const
{
    const QString q = query.trimmed();
    QVariantList out;
    for (const auto &i : m_items) {
        if (!q.isEmpty() && !i.text.contains(q, Qt::CaseInsensitive)) continue;
        QVariantMap m{{u"number"_s, i.number}};
        // The beginning, on as few lines as possible.
        if (i.png.isEmpty()) m[u"text"_s] = i.text.left(400).simplified();
        else m[u"picture"_s] = u"image://copied/%1"_s.arg(i.number);
        out << m;
    }
    return out;
}

void ClipboardHistory::choose(int number)
{
    close(); // the program has the keyboard again
    const auto it = std::ranges::find(m_items, number, &Item::number);
    if (it == m_items.end()) return;
    auto *data = new QMimeData;
    if (it->png.isEmpty()) {
        data->setText(it->text);
    } else {
        data->setData(u"image/png"_s, it->png);
        data->setImageData(QImage::fromData(it->png, "PNG"));
    }
    QGuiApplication::clipboard()->setMimeData(data);
    // Paste in Klara Files is for files.
    const QString app = m_shell->focusedAppId();
    if (app != kFilesAppId && m_shell->focusedWindow()) m_shell->performMenuAction(app, u"paste"_s);
}

QImage CopiedPictures::requestImage(const QString &id, QSize *size, const QSize &requested)
{
    QByteArray png = m_history->pictureOf(id.toInt());
    QBuffer in(&png);
    QImageReader reader(&in, "PNG");
    const QSize whole = reader.size();
    // Not all of a large picture for a small one.
    if (whole.isValid() && requested.height() > 0 && requested.height() < whole.height())
        reader.setScaledSize(whole.scaled(QSize(whole.width(), requested.height()), Qt::KeepAspectRatio));
    const QImage out = reader.read();
    if (size) *size = whole;
    return out;
}

} // namespace nexit
