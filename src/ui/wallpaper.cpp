#include "wallpaper.h"

#include <QColor>
#include <QImageReader>

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace nexit {

namespace {

/// One direction of the blur, written transposed so that two passes give the
/// picture back upright and both read along the rows.
std::vector<std::array<float, 4>> pass(const std::vector<std::array<float, 4>> &in, int w, int h, const std::vector<float> &kernel)
{
    const int radius = static_cast<int>(kernel.size()) / 2;
    std::vector<std::array<float, 4>> out(in.size());
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            std::array<float, 4> sum{};
            for (int k = -radius; k <= radius; ++k) {
                const auto &p = in[static_cast<std::size_t>(y) * w + std::clamp(x + k, 0, w - 1)];
                const float f = kernel[k + radius];
                for (int c = 0; c < 4; ++c) sum[c] += p[c] * f;
            }
            out[static_cast<std::size_t>(x) * h + y] = sum;
        }
    }
    return out;
}

} // namespace

QImage blurred(const QImage &image, double sigma)
{
    const int radius = std::max(1, static_cast<int>(std::ceil(sigma * 3)));
    std::vector<float> kernel;
    float total = 0;
    for (int i = -radius; i <= radius; ++i) {
        kernel.push_back(static_cast<float>(std::exp(-i * i / (2 * sigma * sigma))));
        total += kernel.back();
    }
    for (auto &k : kernel) k /= total;

    const QImage src = image.convertToFormat(QImage::Format_RGBA8888_Premultiplied);
    const int w = src.width(), h = src.height();
    std::vector<std::array<float, 4>> px(static_cast<std::size_t>(w) * h);
    for (int y = 0; y < h; ++y) {
        const uchar *line = src.constScanLine(y);
        for (int x = 0; x < w; ++x)
            for (int c = 0; c < 4; ++c) px[static_cast<std::size_t>(y) * w + x][c] = line[x * 4 + c];
    }
    px = pass(pass(px, w, h, kernel), h, w, kernel);
    QImage out(w, h, QImage::Format_RGBA8888_Premultiplied);
    for (int y = 0; y < h; ++y) {
        uchar *line = out.scanLine(y);
        for (int x = 0; x < w; ++x)
            for (int c = 0; c < 4; ++c) line[x * 4 + c] = static_cast<uchar>(std::lround(px[static_cast<std::size_t>(y) * w + x][c]));
    }
    return out;
}

const QImage &WallpaperProvider::main(const QString &file, QSize size)
{
    if (m_main.size() == size && m_file == file) return m_main;
    m_file = file;
    QImageReader reader(file);
    reader.setAutoTransform(true);
    // Large photos are read smaller at once.
    if (QSize s = reader.size(); s.isValid()) {
        const bool turned = reader.transformation() & QImageIOHandler::TransformationRotate90;
        const QSize cover = s.scaled(turned ? size.transposed() : size, Qt::KeepAspectRatioByExpanding);
        if (cover.width() < s.width()) reader.setScaledSize(cover);
    }
    const QImage photo = reader.read();
    if (photo.isNull()) {
        if (!file.isEmpty()) qWarning("[Wallpaper] %s: %s", qPrintable(file), qPrintable(reader.errorString()));
        m_main = QImage(size, QImage::Format_RGB32);
        m_main.fill(QColor(0x4a, 0x55, 0x68));
        return m_main;
    }
    const QImage big = photo.scaled(size, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    return m_main = big.copy(QRect(QPoint((big.width() - size.width()) / 2, (big.height() - size.height()) / 2), size));
}

QImage WallpaperProvider::requestImage(const QString &id, QSize *size, const QSize &)
{
    const auto parts = id.split(u'/');
    const auto wh = parts.value(1).split(u'x');
    const QSize full(std::max(1, wh.value(0).toInt()), std::max(1, wh.value(1).toInt()));
    const double ratio = std::max(0.1, parts.value(2, QStringLiteral("1")).toDouble());
    const QString file = QString::fromUtf8(QByteArray::fromBase64(parts.value(3).toLatin1(), QByteArray::Base64UrlEncoding));
    QImage out = main(file, full);
    if (const QString kind = parts.value(0); kind != QLatin1String("main")) {
        // A quarter of the logical size.
        const QSize small = (QSizeF(full) / ratio / 4).toSize().expandedTo({1, 1});
        const double sigma = QStringView(kind).mid(4).toInt(); // "blur24"
        out = out.scaled(small, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        if (kind.startsWith(QLatin1String("fade"))) {
            // There is nothing beyond the edges, so the picture fades out there.
            const int m = static_cast<int>(std::ceil(sigma / 4 * 3));
            out = out.convertToFormat(QImage::Format_RGBA8888_Premultiplied).copy(out.rect().adjusted(-m, -m, m, m));
            out = blurred(out, sigma / 4).copy(QRect(QPoint(m, m), small));
        } else if (sigma > 0) {
            out = blurred(out, sigma / 4);
        }
    }
    if (size) *size = out.size();
    return out;
}

} // namespace nexit
