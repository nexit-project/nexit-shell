#pragma once

#include <QQuickItem>

namespace nexit {

/// Lies on what is painted over the wallpaper (a window). Glass above it
/// blurs what is really there.
class GlassCover : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(double margin MEMBER m_margin NOTIFY marginChanged) ///< Room for a shadow.

public:
    explicit GlassCover(QQuickItem *parent = nullptr);
    ~GlassCover() override;
    [[nodiscard]] double margin() const { return m_margin; }

signals:
    void marginChanged();

private:
    double m_margin = 0;
};

/// Inside a pane of glass: says each frame where it is, and whether only the
/// wallpaper is behind it. Then nothing has to be blurred again.
class GlassProbe : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool bare READ bare NOTIFY bareChanged)
    Q_PROPERTY(QRectF sceneRect READ sceneRect NOTIFY sceneRectChanged)

public:
    explicit GlassProbe(QQuickItem *parent = nullptr);
    ~GlassProbe() override;

    [[nodiscard]] bool bare() const { return m_bare; }
    [[nodiscard]] QRectF sceneRect() const { return m_rect; }

signals:
    void bareChanged();
    void sceneRectChanged();

protected:
    void itemChange(ItemChange change, const ItemChangeData &data) override;

private:
    void look();

    bool m_bare = false;
    QRectF m_rect;
    QMetaObject::Connection m_frame;
};

} // namespace nexit
