#include "funnel_item.h"

#include "core/layout.h"

#include <QSGGeometryNode>
#include <QSGTextureMaterial>
#include <QSGTextureProvider>

namespace nexit {

namespace {
/// Lets the picture bring itself up to date before it is drawn.
class PictureMesh : public QSGGeometryNode {
public:
    PictureMesh() { setFlags(OwnsGeometry | OwnsMaterial | UsePreprocess); }
    void preprocess() override
    {
        auto *texture = static_cast<QSGTextureMaterial *>(material())->texture();
        if (auto *live = qobject_cast<QSGDynamicTexture *>(texture); live && live->updateTexture()) markDirty(DirtyMaterial);
    }
};
} // namespace

FunnelItem::FunnelItem(QQuickItem *parent) : QQuickItem(parent) { setFlag(ItemHasContents); }

void FunnelItem::setSource(QQuickItem *s)
{
    if (s == m_source) return;
    m_source = s;
    emit sourceChanged();
    update();
}

QSGNode *FunnelItem::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *provider = m_source && m_source->isTextureProvider() ? m_source->textureProvider() : nullptr;
    auto *texture = provider ? provider->texture() : nullptr;
    if (!texture) {
        delete old;
        return nullptr;
    }

    constexpr int stride = kFunnelCols + 1;
    auto *fade = static_cast<QSGOpacityNode *>(old);
    if (!fade) {
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), (kFunnelRows + 1) * stride, kFunnelRows * kFunnelCols * 6);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        auto *ix = geometry->indexDataAsUShort();
        for (int i = 0; i < kFunnelRows; ++i) {
            for (int j = 0; j < kFunnelCols; ++j) {
                const auto a = static_cast<quint16>(i * stride + j);
                for (const int k : {0, 1, stride, 1, stride + 1, stride}) *ix++ = static_cast<quint16>(a + k);
            }
        }
        auto *material = new QSGTextureMaterial;
        material->setFlag(QSGMaterial::Blending);
        auto *mesh = new PictureMesh;
        mesh->setGeometry(geometry);
        mesh->setMaterial(material);
        fade = new QSGOpacityNode;
        fade->appendChildNode(mesh);
    }

    auto *mesh = static_cast<QSGGeometryNode *>(fade->firstChild());
    auto *material = static_cast<QSGTextureMaterial *>(mesh->material());
    material->setTexture(texture);
    material->setFiltering(QSGTexture::Linear);
    material->setMipmapFiltering(texture->hasMipmaps() ? QSGTexture::Linear : QSGTexture::None);

    const QRectF uv = texture->normalizedTextureSubRect();
    const auto edges = funnelMesh(m_from, m_to, m_progress);
    auto *v = mesh->geometry()->vertexDataAsTexturedPoint2D();
    for (int i = 0; i <= kFunnelRows; ++i) {
        const QPointF l = edges[i * 2], r = edges[i * 2 + 1];
        for (int j = 0; j <= kFunnelCols; ++j, ++v) {
            const double u = static_cast<double>(j) / kFunnelCols;
            v->set(static_cast<float>(l.x() + (r.x() - l.x()) * u), static_cast<float>(l.y()),
                   static_cast<float>(uv.x() + uv.width() * u), static_cast<float>(uv.y() + uv.height() * i / kFunnelRows));
        }
    }
    mesh->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);
    fade->setOpacity(1 - 0.25 * kEaseIn.at(m_progress));
    return fade;
}

} // namespace nexit
