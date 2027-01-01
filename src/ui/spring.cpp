#include "spring.h"

namespace nexit {

Spring::Spring(QObject *parent) : QAbstractAnimation(parent)
{
    connect(this, &QAbstractAnimation::stateChanged, this, &Spring::runningChanged);
}

void Spring::show(double v)
{
    if (v == m_value) return;
    m_value = v;
    emit valueChanged();
}

void Spring::setValue(double v)
{
    stop();
    m_velocity = 0;
    show(v);
}

void Spring::to(double target)
{
    const double velocity = m_velocity;
    stop();
    m_target = target;
    m_solution = SpringSolution(m_stiffness, m_damping, m_value, target, velocity);
    start();
}

void Spring::updateCurrentTime(int ms)
{
    if (state() != Running) return;
    const double t = ms / 1000.0;
    if (!m_solution.done(t)) {
        m_velocity = m_solution.dx(t);
        show(m_solution.x(t));
        return;
    }
    m_velocity = 0;
    stop();
    show(m_target);
    emit settled();
}

} // namespace nexit
