#pragma once

#include "places.h"
#include "task.h"

#include <QObject>

#include <memory>

namespace nexit {

/// USB sticks, cards, external disks: those that come and go.
class DiskSource : public QObject {
    Q_OBJECT

public:
    struct Result {
        QString path;  ///< Where it is mounted.
        QString error; ///< In words for a person; empty: it worked.
    };

    /// `device` is that of its `Volume`.
    [[nodiscard]] virtual QList<Volume> volumes() const = 0;
    virtual Answer<Result> mount(const QString &device) = 0;
    /// Writes everything out, so that the disk can be unplugged. With it go
    /// the other volumes on the same disk.
    virtual Answer<Result> eject(const QString &device) = 0;

    /// Those of this system; null if there is no service for them. Then only
    /// the folders in which disks are mounted tell of them.
    static std::unique_ptr<DiskSource> ofSystem();

signals:
    void changed();
};

} // namespace nexit
