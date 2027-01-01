#pragma once

#include <QImage>
#include <QQuickImageProvider>

namespace nexit {

/// Gaussian blur; the edge pixels go on outside.
QImage blurred(const QImage &image, double sigma);

/// image://wallpaper/<kind>/<width>x<height>/<ratio>/<file>, the size in device
/// pixels and the path in base64url. Kinds: `main`, or `blur<sigma>` (0: sharp),
/// a picture a quarter as large, or `fade<sigma>`: the same, fading out at the
/// edges.
class WallpaperProvider : public QQuickImageProvider {
public:
    WallpaperProvider() : QQuickImageProvider(Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;

private:
    const QImage &main(const QString &file, QSize size);
    QImage m_main;
    QString m_file;
};

} // namespace nexit
