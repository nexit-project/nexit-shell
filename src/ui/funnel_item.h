#pragma once

#include <QPointer>
#include <QQuickItem>
#include <QRectF>

namespace nexit {

/// Draws a picture of a window being sucked into its Dock tile: a mesh whose
/// rows slide down and narrow like a funnel.
class FunnelItem : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    /// Any texture provider, e.g. a ShaderEffectSource.
    Q_PROPERTY(QQuickItem *source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QRectF from MEMBER m_from WRITE setFrom NOTIFY changed)
    Q_PROPERTY(QRectF to MEMBER m_to WRITE setTo NOTIFY changed)
    Q_PROPERTY(double progress MEMBER m_progress WRITE setProgress NOTIFY changed)

public:
    explicit FunnelItem(QQuickItem *parent = nullptr);

    [[nodiscard]] QQuickItem *source() const { return m_source; }
    void setSource(QQuickItem *s);
    void setFrom(const QRectF &r) { set(m_from, r); }
    void setTo(const QRectF &r) { set(m_to, r); }
    void setProgress(double p) { set(m_progress, p); }

signals:
    void sourceChanged();
    void changed();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;

private:
    template<class T> void set(T &field, const T &v)
    {
        if (field == v) return;
        field = v;
        emit changed();
        update();
    }

    QPointer<QQuickItem> m_source;
    QRectF m_from, m_to;
    double m_progress = 0;
};

} // namespace nexit
