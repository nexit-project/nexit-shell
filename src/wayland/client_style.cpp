#include "client_style.h"

#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
const auto kMark = "/* Written by Klara for the time it runs; removed at log out. */"_ba;
#ifdef Q_OS_FREEBSD
constexpr auto kXdgConfig = "/usr/local/etc/xdg"_L1;
#else
constexpr auto kXdgConfig = "/etc/xdg"_L1;
#endif
} // namespace

ClientStyle::ClientStyle(QString dir, QString plugins) : m_dir(QDir(dir).absolutePath()), m_env(QProcessEnvironment::systemEnvironment())
{
    const auto value = [&](const QString &name, const QString &fallback) {
        const QString v = m_env.value(name);
        return v.isEmpty() ? fallback : v;
    };
    const auto first = [&](const QString &name, const QString &path, const QString &fallback) {
        const QString rest = value(name, fallback);
        m_env.insert(name, rest.isEmpty() ? path : path + u':' + rest);
    };
    first(u"XDG_DATA_DIRS"_s, m_dir + "/data"_L1, u"/usr/local/share:/usr/share"_s);
    first(u"XDG_CONFIG_DIRS"_s, m_dir + "/xdg"_L1, kXdgConfig);
    useDconf();
    useLibadwaita();

    // Only where the plugin was built; Qt would complain otherwise.
    if (!QDir(plugins + "/styles"_L1).entryList({u"*klarastyle*"_s}, QDir::Files).isEmpty()) {
        first(u"QT_PLUGIN_PATH"_s, QDir(plugins).absolutePath(), {});
        m_env.insert(u"QT_STYLE_OVERRIDE"_s, u"klara"_s);
    }
    // Open and Save panels of the desktop, and its dark mode while they run.
    // Without xdg-desktop-portal the programs fall back to their own.
    m_env.insert(u"GTK_USE_PORTAL"_s, u"1"_s);
    m_env.insert(u"QT_QPA_PLATFORMTHEME"_s, value(u"QT_QPA_PLATFORMTHEME"_s, u"xdgdesktopportal"_s));
    // Wayland first. What the shell itself runs on is not for programs.
    m_env.insert(u"QT_QPA_PLATFORM"_s, u"wayland;xcb"_s);
    m_env.insert(u"MOZ_ENABLE_WAYLAND"_s, u"1"_s);
    // Firefox and its relatives give their menus to the Pane only when asked.
    // These are defaults: about:config still wins.
    if (QFile prefs(m_dir + "/firefox.js"_L1); !m_env.contains(u"MOZ_DEFAULT_PREFS"_s) && prefs.open(QIODevice::ReadOnly))
        m_env.insert(u"MOZ_DEFAULT_PREFS"_s, QString::fromUtf8(prefs.readAll()));
}

ClientStyle::~ClientStyle()
{
    if (!m_css.isEmpty() && cssIsOurs()) QFile::remove(m_css);
}

/// GTK takes theme and title bar buttons from dconf. Ours lie beneath the
/// person's own settings, but those two are locked: they cannot be changed in
/// Klara, and what was chosen for another desktop does not show here.
void ClientStyle::useDconf()
{
    const QString runtime = m_env.value(u"XDG_RUNTIME_DIR"_s);
    if (!m_env.value(u"DCONF_PROFILE"_s).isEmpty() || runtime.isEmpty()) return;
    const QString dir = runtime + "/klara"_L1, profile = dir + "/dconf-profile"_L1;
    QFile out(profile);
    if (!QDir().mkpath(dir) || !out.open(QIODevice::WriteOnly)) return;
    out.write("user-db:user\nfile-db:" + QFile::encodeName(m_dir) + "/dconf/klara.db\n");
    if (QFile own(u"/etc/dconf/profile/user"_s); own.open(QIODevice::ReadOnly)) {
        for (const auto &line : own.readAll().split('\n'))
            if (!line.isEmpty() && !line.startsWith("user-db:")) out.write(line + '\n');
    }
    m_env.insert(u"DCONF_PROFILE"_s, profile);
}

/// Programs using libadwaita read nothing but this file.
void ClientStyle::useLibadwaita()
{
    QString config = m_env.value(u"XDG_CONFIG_HOME"_s);
    if (config.isEmpty()) config = QDir::homePath() + "/.config"_L1;
    m_css = config + "/gtk-4.0/gtk.css"_L1;
    if (QFileInfo::exists(m_css) && !cssIsOurs()) {
        qInfo().noquote() << "klara:" << m_css << "is yours; libadwaita programs keep their own look";
        return;
    }
    QFile out(m_css);
    if (!QDir().mkpath(QFileInfo(m_css).path()) || !out.open(QIODevice::WriteOnly)) return;
    out.write(kMark + "\n@import url(\"file://" + QFile::encodeName(m_dir) + "/libadwaita.css\");\n");
}

bool ClientStyle::cssIsOurs() const
{
    QFile f(m_css);
    return f.open(QIODevice::ReadOnly) && f.readLine().trimmed() == kMark;
}

} // namespace nexit
