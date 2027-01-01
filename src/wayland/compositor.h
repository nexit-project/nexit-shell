#pragma once

#include <QMimeData>
#include <QWaylandQuickCompositor>

namespace nexit {

/// The compositor for programs. What they copy the shell can paste, and the
/// other way round.
class Compositor : public QWaylandQuickCompositor {
public:
    Compositor();

protected:
    void retainedSelectionReceived(QMimeData *data) override;

private:
    void offer();
    /// What is on the clipboard of both already.
    const QMimeData *m_shared = nullptr;
    bool m_offering = false;
};

} // namespace nexit
