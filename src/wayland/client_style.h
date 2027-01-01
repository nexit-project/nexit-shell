#pragma once

#include <QProcessEnvironment>
#include <QString>

namespace nexit {

/// The Klara look for GTK and Qt programs that run in Klara. Only programs
/// started with `environment` see it; other desktops of the same person, and
/// the settings they chose there, stay as they are.
class ClientStyle {
public:
    /// `dir` is the folder "style"; `plugins` has styles/klarastyle6.
    ClientStyle(QString dir, QString plugins);
    /// Takes back what lies in the person's own folders.
    ~ClientStyle();
    ClientStyle(const ClientStyle &) = delete;
    ClientStyle &operator=(const ClientStyle &) = delete;

    [[nodiscard]] QProcessEnvironment environment() const { return m_env; }

private:
    void useDconf();
    void useLibadwaita();
    [[nodiscard]] bool cssIsOurs() const;

    QString m_dir, m_css;
    QProcessEnvironment m_env;
};

} // namespace nexit
