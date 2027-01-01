#pragma once

#include "core/layout.h"

#include <QAbstractAnimation>
#include <QtQmlIntegration/qqmlintegration.h>

namespace nexit {

/// A number that springs to its target. Interrupted, it keeps its velocity
/// instead of starting again.
class Spring : public QAbstractAnimation {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(double value READ value WRITE setValue NOTIFY valueChanged)
    Q_PROPERTY(double stiffness MEMBER m_stiffness)
    Q_PROPERTY(double damping MEMBER m_damping)
    Q_PROPERTY(bool running READ isRunning NOTIFY runningChanged)

public:
    explicit Spring(QObject *parent = nullptr);

    [[nodiscard]] double value() const { return m_value; }
    /// Stops and jumps there.
    void setValue(double v);
    Q_INVOKABLE void to(double target);
    [[nodiscard]] bool isRunning() const { return state() == Running; }
    [[nodiscard]] int duration() const override { return -1; }

signals:
    void valueChanged();
    void runningChanged();
    /// It has arrived.
    void settled();

protected:
    void updateCurrentTime(int ms) override;

private:
    void show(double v);

    double m_stiffness = 320, m_damping = 0.86; // windows opening, zooming
    double m_value = 0, m_velocity = 0, m_target = 0;
    SpringSolution m_solution{320, 0.86, 0, 0, 0};
};

} // namespace nexit
