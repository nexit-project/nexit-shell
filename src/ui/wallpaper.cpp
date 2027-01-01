#include "wallpaper.h"

#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <QRadialGradient>

#include <algorithm>
#include <array>
#include <cmath>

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

/// A stroke of `path`, blurred.
void blurredStroke(QPainter &p, const QPainterPath &path, double width, const QColor &color, double sigma, double ratio)
{
    // Blurred strokes have no detail, so half the size is enough.
    constexpr double small = 0.5;
    const QSize size = (QSizeF(p.device()->width(), p.device()->height()) * small).toSize();
    QImage layer(size, QImage::Format_ARGB32_Premultiplied);
    layer.fill(Qt::transparent);
    QPainter q(&layer);
    q.setRenderHint(QPainter::Antialiasing);
    q.setTransform(p.transform() * QTransform::fromScale(small, small));
    q.strokePath(path, QPen(color, width * ratio, Qt::SolidLine, Qt::FlatCap));
    q.end();
    p.save();
    p.resetTransform();
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    p.drawImage(QRectF(0, 0, p.device()->width(), p.device()->height()), blurred(layer, sigma * ratio * small));
    p.restore();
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

QImage paintDunes(QSize size, double ratio, int margin)
{
    const double w = size.width(), h = size.height();
    const QRectF rect(0, 0, w, h);
    QImage image(size.grownBy({margin, margin, margin, margin}), QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QPainter p(&image);
    p.translate(margin, margin);
    p.setRenderHint(QPainter::Antialiasing);

    QLinearGradient ground(rect.topLeft(), rect.bottomRight());
    ground.setColorAt(0, QColor(0x6B, 0x4E, 0x38));
    ground.setColorAt(0.35, QColor(0x9C, 0x7F, 0x66));
    ground.setColorAt(0.7, QColor(0x5E, 0x50, 0x68));
    ground.setColorAt(1, QColor(0x3E, 0x46, 0x60));
    p.fillRect(rect, ground);

    const auto glow = [&](double x, double y, double r, QColor color) {
        QRadialGradient g(QPointF(x, y), r);
        g.setInterpolationMode(QGradient::ComponentInterpolation);
        g.setColorAt(0, color);
        color.setAlpha(0);
        g.setColorAt(1, color);
        p.setPen(Qt::NoPen);
        p.setBrush(g);
        p.drawEllipse(QPointF(x, y), r, r);
    };
    glow(w * 0.12, h * 0.42, w * 0.55, QColor(0xE2, 0xB7, 0x7E, 0xAA));
    glow(w * 0.55, h * 0.18, w * 0.35, QColor(0xF3, 0xE3, 0xCC, 0x66));
    glow(w * 0.85, h * 0.85, w * 0.45, QColor(0x90, 0xA4, 0xC8, 0x77));

    struct Ribbon {
        std::array<QPointF, 4> points;
        QColor light, dark;
    };
    // Back to front.
    const std::array ribbons{
        Ribbon{{{{-0.1, 0.95}, {0.30, 0.15}, {0.55, -0.05}, {1.1, 0.10}}}, {0xF0, 0xE1, 0xCB, 140}, {0xB8, 0x9A, 0x7C, 0}},
        Ribbon{{{{-0.1, 1.05}, {0.35, 0.55}, {0.65, 0.20}, {1.1, 0.35}}}, {0xE7, 0xD3, 0xBC, 140}, {0x84, 0x6A, 0x70, 0}},
        Ribbon{{{{0.15, 1.1}, {0.45, 0.70}, {0.80, 0.30}, {1.1, 0.45}}}, {0xB7, 0xB2, 0xC4, 140}, {0x4E, 0x56, 0x77, 0}},
        Ribbon{{{{0.55, 1.1}, {0.75, 0.80}, {0.95, 0.55}, {1.1, 0.50}}}, {0xD9, 0xDC, 0xE4, 140}, {0x61, 0x6B, 0x85, 0}},
    };
    for (const auto &[points, light, dark] : ribbons) {
        const auto at = [&](int i) { return QPointF(points[i].x() * w, points[i].y() * h); };
        QPainterPath edge(at(0));
        edge.cubicTo(at(1), at(2), at(3));
        QPainterPath body = edge;
        body.lineTo(w * 1.2, h * 1.2);
        body.lineTo(-w * 0.2, h * 1.2);
        body.closeSubpath();
        // Soft shadow cast by the ribbon's lip.
        blurredStroke(p, edge.translated(0, 14 * ratio), 28, QColor(0, 0, 0, 0x33), 22, ratio);
        const QRectF bounds = body.controlPointRect();
        QLinearGradient silk(bounds.topLeft(), bounds.bottomLeft());
        silk.setInterpolationMode(QGradient::ComponentInterpolation);
        silk.setColorAt(0, light);
        silk.setColorAt(1, dark);
        p.fillPath(body, silk);
        // Glossy rim.
        blurredStroke(p, edge, 6, QColor(255, 255, 255, 0x40), 4, ratio);
        p.strokePath(edge, QPen(QColor(255, 255, 255, 0xB3), 1.4 * ratio, Qt::SolidLine, Qt::FlatCap));
    }
    return image;
}

const QImage &WallpaperProvider::main(QSize size, double ratio)
{
    if (m_main.size() == size) return m_main;
    const QImage photo(qEnvironmentVariable("KLARA_WALLPAPER"));
    m_photo = !photo.isNull();
    if (!m_photo) return m_main = paintDunes(size, ratio);
    const QImage big = photo.scaled(size, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    return m_main = big.copy(QRect(QPoint((big.width() - size.width()) / 2, (big.height() - size.height()) / 2), size));
}

QImage WallpaperProvider::requestImage(const QString &id, QSize *size, const QSize &)
{
    const auto parts = id.split(u'/');
    const auto wh = parts.value(1).split(u'x');
    const QSize full(std::max(1, wh.value(0).toInt()), std::max(1, wh.value(1).toInt()));
    const double ratio = std::max(0.1, parts.value(2, QStringLiteral("1")).toDouble());
    const QImage &picture = main(full, ratio);
    QImage out = picture;
    if (const QString kind = parts.value(0); kind != QLatin1String("main")) {
        // A quarter of the logical size.
        const QSize small = (QSizeF(full) / ratio / 4).toSize().expandedTo({1, 1});
        const double sigma = QStringView(kind).mid(4).toInt(); // "blur24"
        out = picture.scaled(small, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        if (kind.startsWith(QLatin1String("fade"))) {
            // Nothing but the ends of the ribbons lies beyond the edges, so the
            // picture fades out there.
            const int m = static_cast<int>(std::ceil(sigma / 4 * 3));
            const QRect around = out.rect().adjusted(-m, -m, m, m);
            out = m_photo ? out.convertToFormat(QImage::Format_RGBA8888_Premultiplied).copy(around)
                          : paintDunes(full, ratio, static_cast<int>(std::lround(m * 4 * ratio))).scaled(around.size(), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
            out = blurred(out, sigma / 4).copy(QRect(QPoint(m, m), small));
            if (size) *size = out.size();
            return out;
        }
        if (sigma > 0) out = blurred(out, sigma / 4);
    }
    if (size) *size = out.size();
    return out;
}

} // namespace nexit
