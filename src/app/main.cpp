#include "core/json_file.h"
#include "core/simulated_shell.h"
#include "dev_driver.h"
#include "session/greeter.h"
#include "sora.h"
#include "ui/icons.h"
#include "ui/wallpaper.h"
#ifdef KLARA_WAYLAND
#include "wayland/desktop_apps.h"
#include "wayland/wayland_shell.h"
#endif

#include <QDir>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QScopeGuard>
#include <QSocketNotifier>
#include <QThreadPool>

#include <csignal>
#include <memory>
#include <unistd.h>

namespace {

int s_signal[2];

/// Ending a session by signal tidies up like leaving it does.
void quitOnSignals(QObject *parent)
{
    if (::pipe(s_signal) != 0) return;
    auto *notifier = new QSocketNotifier(s_signal[0], QSocketNotifier::Read, parent);
    QObject::connect(notifier, &QSocketNotifier::activated, parent, [] { QCoreApplication::quit(); });
    for (const int s : {SIGINT, SIGTERM, SIGHUP}) std::signal(s, [](int) { [[maybe_unused]] const auto n = ::write(s_signal[1], "q", 1); });
}

/// The first of these folders that is there: in the build, installed, or the
/// one in the sources.
QString folder(const QStringList &places)
{
    for (const auto &p : places)
        if (const QString dir = QDir::cleanPath(QCoreApplication::applicationDirPath() + u'/' + p); QDir(dir).exists()) return dir;
    return places.last();
}

/// With --wayland (or KLARA_COMPOSITOR=1) programs run in the windows, else
/// they are only simulated.
std::unique_ptr<nexit::SimulatedShell> makeShell()
{
#ifdef KLARA_WAYLAND
    if (QCoreApplication::arguments().contains(QStringLiteral("--wayland")) || qEnvironmentVariableIntValue("KLARA_COMPOSITOR") == 1) {
        auto catalog = nexit::klaraCatalog();
        const auto pinned = nexit::klaraPinned(catalog);
        const QString style = folder({QStringLiteral("../share/klara/style"), QStringLiteral(KLARA_SOURCE_STYLE)});
        const QString plugins = folder({QStringLiteral("../plugins"), QStringLiteral("../lib/klara/plugins")});
        return std::make_unique<nexit::WaylandShell>(std::move(catalog), pinned, style, plugins);
    }
#endif
    return std::make_unique<nexit::SimulatedShell>(nexit::demoCatalog(), nexit::demoPinned());
}

/// The first picture is on the screen: what was there before it can go.
void started(QGuiApplication &app, const QQmlApplicationEngine &engine, nexit::LoginLink *link)
{
    if (engine.rootObjects().isEmpty()) return;
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (link) QObject::connect(window, &QQuickWindow::frameSwapped, link, [link] { link->ask({QStringLiteral("ready")}); }, Qt::SingleShotConnection);
    if (const QString script = qEnvironmentVariable("KLARA_SCRIPT"); !script.isEmpty()) new nexit::DevDriver(window, script, &app);
}

/// `klara --login`: no desktop, only the question who it is.
int loginWindow(QGuiApplication &app, nexit::Sora &sora, nexit::LoginLink *link)
{
    sora.setLoginWindow();
    nexit::Greeter greeter(link);
    const auto wait = qScopeGuard([] { QThreadPool::globalInstance()->waitForDone(); });
    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("wallpaper"), new nexit::WallpaperProvider);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule("Klara", "Login");
    started(app, engine, link);
    return QGuiApplication::exec();
}

} // namespace

int main(int argc, char *argv[])
{
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("klara"));

    quitOnSignals(&app);
    const auto link = nexit::LoginLink::fromEnvironment();
    const bool login = QCoreApplication::arguments().contains(QStringLiteral("--login"));
    const auto shell = login ? std::make_unique<nexit::SimulatedShell>(std::vector<nexit::AppEntry>(), QStringList()) : makeShell();
    QStringList wallpapers = qEnvironmentVariable("KLARA_WALLPAPERS").split(u':', Qt::SkipEmptyParts);
    if (wallpapers.isEmpty()) wallpapers << folder({QStringLiteral("../share/klara/wallpapers"), QStringLiteral(KLARA_SOURCE_WALLPAPERS)});
    nexit::Sora sora(shell.get(), wallpapers);
    if (login) return loginWindow(app, sora, link.get());
    nexit::Search search(shell.get());
    sora.setSearch(&search);
    nexit::ClipboardHistory history(shell.get(), nexit::configDir() + QStringLiteral("/klara/clipboard.json"));
    sora.setClipboard(&history);
    nexit::Session session(shell.get());
    session.setLink(link.get());
    sora.setSession(&session);
    // It was locked when it ended by accident.
    if (qEnvironmentVariableIntValue("NEXIT_LOCKED") == 1) session.lock();
    // What still runs on other threads ends before the program does.
    const auto wait = qScopeGuard([] { QThreadPool::globalInstance()->waitForDone(); });

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("icon"), new nexit::IconProvider);
    engine.addImageProvider(QStringLiteral("wallpaper"), new nexit::WallpaperProvider);
    engine.addImageProvider(QStringLiteral("copied"), new nexit::CopiedPictures(&history));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule("Klara", "Main");
#ifdef KLARA_WAYLAND
    if (auto *wayland = qobject_cast<nexit::WaylandShell *>(shell.get()); wayland && !engine.rootObjects().isEmpty()) {
        wayland->setWindow(qobject_cast<QQuickWindow *>(engine.rootObjects().first()));
        const auto look = [wayland, &sora] { wayland->setLook(sora.property("dark").toBool(), sora.property("reduceTransparency").toBool()); };
        QObject::connect(&sora, &nexit::Sora::lookChanged, wayland, look);
        look();
        sora.surfaces = [wayland](int id) { return wayland->clientOf(id); };
    }
#endif
    session.restore().detach();
#ifdef KLARA_WAYLAND
    if (auto *wayland = qobject_cast<nexit::WaylandShell *>(shell.get())) wayland->startFiles();
#endif
    started(app, engine, link.get());
    return QGuiApplication::exec();
}
