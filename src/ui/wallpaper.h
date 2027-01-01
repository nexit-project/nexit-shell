#pragma once

#include <QImage>
#include <QMargins>
#include <QQuickImageProvider>

namespace nexit {

/// "Klara Dunes": soft, layered silk ribbons in warm sand fading to slate.
/// `ratio`: pixels of the picture for a logical one. `margin`: that much more on
/// each side, where only ribbons and glows reach.
QImage paintDunes(QSize size, double ratio = 1, int margin = 0);

/// Gaussian blur; the edge pixels go on outside.
QImage blurred(const QImage &image, double sigma);

/// image://wallpaper/<kind>/<width>x<height>/<ratio>, the size in device
/// pixels. Kinds: `main`, or `blur<sigma>` (0: sharp), a picture a quarter
/// as large, or `fade<sigma>`: the same, fading out at the edges. A photo is set with KLARA_WALLPAPER.
class WallpaperProvider : public QQuickImageProvider {
public:
    WallpaperProvider() : QQuickImageProvider(Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;

private:
    const QImage &main(QSize size, double ratio);
    QImage m_main;
    bool m_photo = false;
};

} // namespace nexit
