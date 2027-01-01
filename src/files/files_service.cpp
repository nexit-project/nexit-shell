#include "files_service.h"

#include <QClipboard>
#include <QImageReader>
#include <QGuiApplication>
#include <QMimeData>

#include <algorithm>
#include <array>
#include <filesystem>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace {

FilesService *s_instance = nullptr;
constexpr int kMostUndo = 50;

QStringList pathsOf(const FileList &list)
{
    QStringList out;
    for (const auto &e : list) out << e.path;
    return out;
}

QStringList targetsOf(const QList<Transfer> &list)
{
    QStringList out;
    for (const auto &t : list) out << t.to;
    return out;
}

QStringList sourcesOf(const QList<Transfer> &list)
{
    QStringList out;
    for (const auto &t : list) out << t.from;
    return out;
}

/// rwxr-xr-x
QString permissionText(QFile::Permissions p)
{
    static constexpr std::array bits{QFile::ReadOwner, QFile::WriteOwner, QFile::ExeOwner, QFile::ReadGroup, QFile::WriteGroup,
                                     QFile::ExeGroup, QFile::ReadOther, QFile::WriteOther, QFile::ExeOther};
    QString out;
    for (std::size_t i = 0; i < bits.size(); ++i) out += p.testFlag(bits[i]) ? QChar::fromLatin1("rwx"[i % 3]) : u'-';
    return out;
}

/// Bytes and number of items of a file, or of all there is in a folder.
std::pair<qint64, qint64> measure(const QString &path, const std::atomic_bool &stop)
{
    namespace fs = std::filesystem;
    const fs::path root = QFile::encodeName(path).toStdString();
    std::error_code e;
    if (!fs::is_directory(fs::symlink_status(root, e))) return {QFileInfo(path).size(), -1};
    std::pair<qint64, qint64> out{0, 0};
    for (fs::recursive_directory_iterator it(root, fs::directory_options::skip_permission_denied, e), end; !e && it != end && !stop; it.increment(e)) {
        ++out.second;
        std::error_code ignored;
        if (it->is_regular_file(ignored) && !it->is_symlink(ignored))
            if (const auto size = it->file_size(ignored); !ignored) out.first += static_cast<qint64>(size);
    }
    return out;
}

} // namespace

FilesService::FilesService(ShellController *shell, const FilesSetup &setup, QObject *parent)
    : QObject(parent), m_shell(shell), m_ops(setup.trash), m_places(m_ops.trashFiles(), setup.home, setup.config), m_disks(setup.disks),
      m_openWith(setup.config, setup.data, [shell](const QStringList &argv, const QString &dir) { return shell->run(argv, dir); }),
      m_look(FilesWindow::Look::read(setup.config + "/klara/files.json"_L1))
{
    s_instance = this;
    m_places.ensure();
    m_desktop = std::make_unique<DesktopModel>(m_places.pathOf(Place::Desktop));
    QQmlEngine::setObjectOwnership(m_desktop.get(), QQmlEngine::CppOwnership);
    connect(&m_chooser, &FileChooser::currentChanged, this, [this] {
        m_shell->setModal(&m_chooser, m_chooser.current());
        emit chooserChanged();
    });
    shell->registerMenuHandler(kFilesAppId, [this](const QString &id) { return handleMenu(id); });
    shell->registerMenuState(kFilesAppId, [this](const QString &id) { return menuState(id); });
    connect(shell, &ShellController::changed, this, &FilesService::onShell);
    onShell();

    QDir().mkpath(m_ops.trashFiles());
    m_watcher.addPath(m_ops.trashFiles());
    for (const auto &dir : m_places.mountFolders())
        if (QDir(dir).exists()) m_watcher.addPath(dir);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this](const QString &dir) {
        if (dir == m_ops.trashFiles()) checkTrash();
        else findVolumes().detach();
    });
    m_trashFull = !m_ops.trashIsEmpty();
    if (m_disks) connect(m_disks, &DiskSource::changed, this, &FilesService::setVolumes);
    setVolumes();
    findVolumes().detach();
}

FilesService::~FilesService()
{
    closeInfo();
    m_shell->unregisterMenuHandler(kFilesAppId);
    m_shell->unregisterMenuState(kFilesAppId);
    m_shell->setModal(this, false);
    m_shell->setModal(&m_chooser, false);
    m_chooser.disconnect(this);
    if (s_instance == this) s_instance = nullptr;
}

FilesService *FilesService::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    return s_instance;
}

// ── places ──────────────────────────────────────────────────────────────────

QVariantList FilesService::rows(std::initializer_list<Place> places) const
{
    QVariantList out;
    for (const auto p : places)
        out << QVariantMap{{u"title"_s, Places::label(p)}, {u"path"_s, m_places.pathOf(p)},
                           {u"icon"_s, p == Place::Trash && m_trashFull ? u"user-trash-full"_s : Places::icon(p)}};
    return out;
}

QVariantList FilesService::locations(bool own) const
{
    QVariantList out = rows({Place::Computer});
    for (const auto &v : m_places.volumes)
        if (own || !v.path.isEmpty())
            out << QVariantMap{{u"title"_s, v.name}, {u"path"_s, v.path}, {u"icon"_s, u"drive-harddisk"_s}, {u"device"_s, v.device}, {u"ejects"_s, v.ejects}};
    return own ? out + rows({Place::Trash}) : out;
}

QVariantList FilesService::sidebar() const
{
    return {
        QVariantMap{{u"title"_s, u"Favourites"_s}, {u"items"_s, rows({Place::Applications, Place::Desktop, Place::Documents, Place::Downloads, Place::Home})}},
        QVariantMap{{u"title"_s, u"Media"_s}, {u"items"_s, rows({Place::Pictures, Place::Music, Place::Videos})}},
        QVariantMap{{u"title"_s, u"Locations"_s}, {u"items"_s, locations(true)}},
    };
}

QVariantList FilesService::chooserSidebar() const
{
    return {
        QVariantMap{{u"title"_s, u"Favourites"_s}, {u"items"_s, rows({Place::Home, Place::Desktop, Place::Documents, Place::Downloads})}},
        QVariantMap{{u"title"_s, u"Media"_s}, {u"items"_s, rows({Place::Pictures, Place::Music, Place::Videos})}},
        QVariantMap{{u"title"_s, u"Locations"_s}, {u"items"_s, locations(false)}},
    };
}

Task<> FilesService::findVolumes()
{
    m_found = co_await Background(this, [folders = m_places.mountFolders()] { return Places::findVolumes(folders); });
    setVolumes();
}

void FilesService::setVolumes()
{
    QList<Volume> now = m_disks ? m_disks->volumes() : QList<Volume>();
    for (const auto &v : std::as_const(m_found))
        if (!std::ranges::contains(now, v.path, &Volume::path)) now << v;
    if (now == m_places.volumes) return;
    const auto before = std::exchange(m_places.volumes, now);
    for (const auto &v : before)
        if (!v.path.isEmpty() && !std::ranges::contains(now, v.path, &Volume::path)) leave(v.path);
    emit sidebarChanged();
}

void FilesService::leave(const QString &folder)
{
    const auto within = [&](const QString &p) { return p == folder || p.startsWith(folder + u'/'); };
    if (std::ranges::any_of(m_preview, within, &FileEntry::path)) closePreview();
    if (m_info && within(m_info->entry.path)) closeInfo();
    for (auto *w : allWindows())
        if (within(w->folder())) w->leave(m_places.pathOf(Place::Home));
}

void FilesService::openVolume(const QString &device, FilesWindow *window)
{
    const auto v = std::ranges::find(m_places.volumes, device, &Volume::device);
    if (m_disks && !device.isEmpty() && v != m_places.volumes.end()) mountAndOpen(*v, window).detach();
}

Task<> FilesService::mountAndOpen(Volume v, QPointer<FilesWindow> window)
{
    const QPointer<FilesService> self(this);
    const bool inWindow = window;
    if (v.path.isEmpty()) {
        const auto [path, error] = co_await m_disks->mount(v.device);
        if (!self) co_return;
        if (!error.isEmpty()) {
            alert(u"“%1” could not be opened."_s.arg(v.name), error);
            co_return;
        }
        v.path = path;
    }
    if (window) window->go(v.path);
    else if (!inWindow) openFolder(v.path);
}

void FilesService::eject(const QString &device)
{
    const auto v = std::ranges::find(m_places.volumes, device, &Volume::device);
    if (m_disks && !device.isEmpty() && v != m_places.volumes.end()) unmount(*v).detach();
}

Task<> FilesService::unmount(Volume v)
{
    // Our own windows would keep it busy.
    for (const auto &other : QList(m_places.volumes))
        if (!other.path.isEmpty() && (other.device == v.device || (!v.disk.isEmpty() && other.disk == v.disk))) leave(other.path);
    const QPointer<FilesService> self(this);
    const auto result = co_await m_disks->eject(v.device);
    if (self && !result.error.isEmpty()) alert(u"“%1” could not be ejected."_s.arg(v.name), result.error);
}

void FilesService::checkTrash()
{
    if (std::exchange(m_trashFull, !m_ops.trashIsEmpty()) == m_trashFull) return;
    emit trashChanged();
    emit sidebarChanged();
}

// ── windows ─────────────────────────────────────────────────────────────────

void FilesService::onShell()
{
    for (const auto &w : m_shell->windows()) {
        if (w.appId != kFilesAppId || m_windows.contains(w.id)) continue;
        const int id = w.id;
        auto state = std::make_unique<FilesWindow>(m_places, m_opening.isEmpty() ? m_places.pathOf(Place::Home) : m_opening, m_look);
        QQmlEngine::setObjectOwnership(state.get(), QQmlEngine::CppOwnership);
        const auto name = [this, id, s = state.get()] { m_shell->setWindowTitle(id, s->title()); };
        connect(state.get(), &FilesWindow::changed, this, name);
        connect(state.get(), &FilesWindow::pathChanged, this, name);
        m_windows[id] = std::move(state);
        QMetaObject::invokeMethod(m_windows[id].get(), name, Qt::QueuedConnection);
        break; // naming it may have changed the list
    }
    const auto *focused = m_shell->focusedWindow();
    const int now = focused ? focused->id : -1;
    const bool other = std::exchange(m_focusedWindow, now) != now && now >= 0;
    if (m_desktopActive && (other || m_shell->focusedAppId() != kFilesAppId)) {
        m_desktopActive = false;
        emit desktopActiveChanged();
    }
}

FilesWindow *FilesService::windowFor(int windowId) const
{
    const auto it = m_windows.find(windowId);
    return it == m_windows.end() ? nullptr : it->second.get();
}

void FilesService::release(int windowId)
{
    if (const auto it = m_windows.find(windowId); it != m_windows.end() && !m_shell->windowById(windowId)) {
        it->second.release()->deleteLater();
        m_windows.erase(it);
    }
}

int FilesService::openFolder(const QString &path, const QStringList &select)
{
    m_opening = path;
    const int id = m_shell->openWindow(kFilesAppId, m_places.titleOf(path));
    m_opening.clear();
    if (auto *w = windowFor(id); w && !select.isEmpty()) w->select(select);
    return id;
}

void FilesService::openPlace(const QString &name)
{
    for (const auto p : {Place::Downloads, Place::Trash, Place::Applications})
        if (Places::label(p) == name) openPlace(p);
}

void FilesService::activateDesktop()
{
    m_shell->focusDesktop();
    if (m_desktopActive) return;
    m_desktopActive = true;
    emit desktopActiveChanged();
}

void FilesService::activateWindow(int windowId)
{
    m_shell->focusWindow(windowId);
    if (!std::exchange(m_desktopActive, false)) return;
    emit desktopActiveChanged();
}

FilesWindow *FilesService::activeWindow() const
{
    if (m_shell->focusedAppId() != kFilesAppId || m_desktopActive) return nullptr;
    const auto *w = m_shell->focusedWindow();
    return w ? windowFor(w->id) : nullptr;
}

FilesService::Target FilesService::target() const
{
    auto *w = activeWindow();
    return {w, w ? w->selected() : m_desktop->selected(), w ? w->path() : m_desktop->path()};
}

QList<FilesWindow *> FilesService::allWindows() const
{
    QList<FilesWindow *> out;
    for (const auto &[id, w] : m_windows) out << w.get();
    if (auto *s = chooser()) out << s->files();
    return out;
}

void FilesService::refresh()
{
    m_desktop->reload();
    for (auto *w : allWindows()) w->reload();
    checkTrash();
}

void FilesService::select(const QString &dir, const QStringList &paths, bool rename)
{
    // Only one of them can have the name field.
    auto *active = activeWindow();
    if (dir == m_desktop->path()) m_desktop->select(paths, rename && !active);
    for (auto *w : allWindows())
        if (w->path() == dir && !w->isSearching()) w->select(paths, rename && w == active);
}

// ── dialogs ─────────────────────────────────────────────────────────────────

Answer<std::pair<int, bool>> FilesService::ask(Dialog d)
{
    d.number = ++m_asked;
    const auto answer = d.answer;
    m_dialogs.push_back(std::move(d));
    m_shell->setModal(this, true);
    emit dialogChanged();
    return answer;
}

void FilesService::answer(int button)
{
    if (m_dialogs.empty()) return;
    const auto d = std::move(m_dialogs.front());
    m_dialogs.pop_front();
    const bool all = std::exchange(m_applyToAll, false);
    m_shell->setModal(this, asking());
    emit dialogChanged();
    d.answer.give({button, all});
}

QVariantMap FilesService::dialog() const
{
    if (m_dialogs.empty()) return {};
    const auto &d = m_dialogs.front();
    return {{u"number"_s, d.number}, {u"title"_s, d.title}, {u"message"_s, d.message}, {u"icon"_s, d.icon}, {u"buttons"_s, d.buttons}, {u"main"_s, d.main}, {u"all"_s, d.all}};
}

void FilesService::alert(const QString &title, const QString &message) { ask({.title = title, .message = message}); }

FileOps::OnConflict FilesService::conflict(bool moving)
{
    return [this, moving](const QString &name, bool) -> Task<ConflictAnswer> {
        const auto [button, all] = co_await ask({
            .title = u"An item named “%1” already exists in this location."_s.arg(name),
            .message = u"Do you want to replace it with the one you’re %1?"_s.arg(moving ? u"moving"_s : u"copying"_s),
            .buttons = {u"Stop"_s, u"Keep Both"_s, u"Replace"_s},
            .main = 1,
            .all = true,
        });
        co_return ConflictAnswer{button == 1 ? Conflict::KeepBoth : button == 2 ? Conflict::Replace : Conflict::Stop, all};
    };
}

// ── running and undoing ─────────────────────────────────────────────────────

Task<> FilesService::run(QString label, int total, std::function<Task<>()> body)
{
    const auto p = std::make_shared<Progress>(Progress{label, 0, total});
    QTimer::singleShot(400ms, this, [this, weak = std::weak_ptr(p)] {
        if ((m_progress = weak.lock())) emit progressChanged();
    });
    QString error;
    try {
        co_await body();
    } catch (const FileError &e) {
        error = e.message;
    }
    if (m_progress == p) {
        m_progress.reset();
        emit progressChanged();
    }
    if (!error.isEmpty()) alert(u"The operation can’t be completed."_s, error);
    refresh();
}

QVariantMap FilesService::progress() const
{
    if (!m_progress) return {};
    return {{u"label"_s, m_progress->label}, {u"done"_s, m_progress->done}, {u"total"_s, m_progress->total}};
}

void FilesService::push(Step s)
{
    m_undo << std::move(s);
    if (m_undo.size() > kMostUndo) m_undo.removeFirst();
    m_redo.clear();
}

Task<> FilesService::stepBack(bool redo)
{
    auto &from = redo ? m_redo : m_undo;
    if (from.isEmpty()) co_return;
    const Step s = from.takeLast();
    co_await run((redo ? u"Redo "_s : u"Undo "_s) + s.label, 1, redo ? s.redo : s.undo);
    (redo ? m_undo : m_redo) << s;
}

QString FilesService::counted(const QStringList &paths) const
{
    return paths.size() == 1 ? u"“%1”"_s.arg(FileOps::nameOf(paths.first())) : u"%1 items"_s.arg(paths.size());
}

// ── opening ─────────────────────────────────────────────────────────────────

void FilesService::open(const QString &path, FilesWindow *window)
{
    const auto e = entryAt(path);
    if (!e) return;
    if (auto *s = chooser(); s && window == s->files()) return s->open(*e);
    openEntry(*e, window, window ? window->entries()->entries() : m_desktop->entries()).detach();
}

QVariantList FilesService::selection(FilesWindow *window) const
{
    QVariantList out;
    for (const auto &e : window ? window->selected() : m_desktop->selected()) out << QVariant::fromValue(e);
    return out;
}

Task<> FilesService::openEntry(FileEntry e, QPointer<FilesWindow> from, FileList siblings)
{
    if (e.isDir) {
        if (from) from->go(e.path);
        else openFolder(e.path);
        co_return;
    }
    if (m_ops.inTrash(e.path)) {
        alert(u"“%1” is in the Trash."_s.arg(e.displayName()), u"To use this item, first drag it out of the Trash."_s);
        co_return;
    }
    if (e.name.endsWith(".desktop"_L1)) {
        OpeningApp app;
        app.entry = DesktopEntry::read(e.path);
        app.name = e.displayName();
        if (!app.entry.commands().isEmpty()) {
            launch(app, {});
            co_return;
        }
    }
    if (FileOps::isArchive(e.name)) {
        co_await run(u"Expanding “%1”"_s.arg(e.name), 1, [this, path = e.path]() -> Task<> {
            const QString out = co_await m_ops.extract(path);
            select(FileOps::parentOf(path), {out});
        });
        co_return;
    }
    if (const auto apps = m_openWith.appsFor(m_openWith.typeOf(e.path)); !apps.isEmpty()) {
        launch(apps.first(), {e});
        co_return;
    }
    if (e.executable || e.kind() == FileKind::AppImage) {
        const auto [button, all] = co_await ask({
            .title = u"“%1” is a program."_s.arg(e.displayName()),
            .message = u"Do you want to run it? Only run programs you trust."_s,
            .buttons = {u"Cancel"_s, u"Run"_s},
            .main = 1,
        });
        if (button == 1 && !m_shell->run({e.path}, FileOps::parentOf(e.path)))
            alert(u"The application can’t be opened."_s, e.executable ? QString() : u"“%1” is not allowed to run as a program."_s.arg(e.name));
        co_return;
    }
    // Nothing opens it: show what we can.
    const auto i = siblings.indexOf(e);
    if (i < 0) showPreview({e});
    else showPreview(siblings, i);
}

void FilesService::openAll(const Target &t)
{
    if (t.items.size() == 1) return open(t.items.first().path, t.window);
    for (const auto &e : t.items) openEntry(e, nullptr, {e}).detach();
}

void FilesService::launch(const OpeningApp &app, const FileList &items)
{
    if (!m_openWith.open(app, pathsOf(items))) alert(u"The application can’t be opened."_s, u"“%1” could not be started."_s.arg(app.name));
}

QList<OpeningApp> FilesService::appsForAll(const FileList &items)
{
    QList<OpeningApp> out;
    QStringList types;
    for (const auto &e : items) types << m_openWith.typeOf(e.path, e.isDir);
    types.removeDuplicates();
    for (const auto &type : std::as_const(types)) {
        const auto apps = m_openWith.appsFor(type);
        if (type == types.first()) out = apps;
        else out.removeIf([&](const OpeningApp &a) { return !apps.contains(a); });
    }
    return out;
}

void FilesService::openTerminal(const QString &dir)
{
    if (m_shell->openTerminal) return m_shell->openTerminal(dir);
    const QStringList terminal = terminalProgram();
    if (terminal.isEmpty() || !m_shell->run(terminal, dir)) alert(u"The application can’t be opened."_s, u"No terminal is installed."_s);
}

// ── Preview ─────────────────────────────────────────────────────────────────

void FilesService::showPreview(const FileList &items, qsizetype index)
{
    if (items.isEmpty()) return;
    m_preview = items;
    m_previewIndex = std::clamp<qsizetype>(index, 0, items.size() - 1);
    emit previewChanged();
}

void FilesService::closePreview()
{
    if (m_preview.isEmpty()) return;
    m_preview.clear();
    emit previewChanged();
}

QSize FilesService::pictureSize(const QString &path) const
{
    const QImageReader reader(path);
    const QSize size = reader.size();
    return reader.transformation() & QImageIOHandler::TransformationRotate90 ? size.transposed() : size;
}

void FilesService::stepPreview(int by)
{
    if (m_preview.size() < 2) return;
    m_previewIndex = (m_previewIndex + by + m_preview.size()) % m_preview.size();
    emit previewChanged();
    followPreview();
}

QVariantMap FilesService::preview() const
{
    if (m_preview.isEmpty()) return {};
    return {{u"entry"_s, QVariant::fromValue(m_preview[m_previewIndex])}, {u"index"_s, m_previewIndex}, {u"count"_s, m_preview.size()}};
}

void FilesService::previewSelection(const Target &t)
{
    if (t.items.size() != 1 || (t.window && t.window->view() == FilesWindow::Columns)) return showPreview(t.items);
    const auto &all = t.window ? t.window->entries()->entries() : m_desktop->entries();
    const auto i = all.indexOf(t.items.first());
    if (i < 0) showPreview(t.items);
    else showPreview(all, i);
}

/// The selection goes along with the preview.
void FilesService::followPreview()
{
    const QString path = m_preview[m_previewIndex].path;
    if (auto *w = activeWindow()) {
        if (w->view() != FilesWindow::Columns && w->entries()->has(path)) w->click(path, -1);
    } else if (m_desktop->has(path)) {
        m_desktop->click(path);
    }
}

// ── Properties ──────────────────────────────────────────────────────────────

Task<> FilesService::showInfo(QString path)
{
    const auto e = entryAt(path);
    if (!e) co_return;
    closeInfo();
    const QFileInfo file(path);
    auto &info = m_info.emplace(Info{}); // not emplace(): clang 18 refuses that here
    info.entry = *e;
    info.permissions = permissionText(file.permissions());
    info.opened = file.lastRead();
    if (e->isLink) info.target = file.readSymLink();
    if (!e->isDir) {
        info.type = m_openWith.typeOf(path);
        info.apps = m_openWith.appsFor(info.type);
    }
    const auto stop = info.stop;
    emit infoChanged();
    const auto [size, items] = co_await Background(this, [path, stop] { return measure(path, *stop); });
    if (*stop || !m_info) co_return;
    m_info->size = size;
    m_info->items = items;
    emit infoChanged();
}

void FilesService::closeInfo()
{
    if (!m_info) return;
    m_info->stop->store(true);
    m_info.reset();
    emit infoChanged();
}

QVariantMap FilesService::info() const
{
    if (!m_info) return {};
    const auto &i = *m_info;
    QVariantList rows, apps;
    const auto row = [&](const QString &label, const QString &value) {
        if (!value.isEmpty()) rows << QVariantMap{{u"label"_s, label}, {u"value"_s, value}};
    };
    QString size = u"Calculating…"_s;
    if (i.size >= 0) {
        size = formatSize(i.size);
        if (i.size >= 1000) size += u" (%1 bytes)"_s.arg(QLocale(QLocale::English).toString(i.size));
        if (i.items >= 0) size += u" for %1 items"_s.arg(i.items);
    }
    row(u"Kind:"_s, i.entry.kindText());
    row(u"Size:"_s, size);
    row(u"Where:"_s, FileOps::parentOf(i.entry.path));
    row(u"Original:"_s, i.target);
    row(u"Modified:"_s, i.entry.dateText());
    if (i.opened.isValid()) row(u"Opened:"_s, formatDate(i.opened));
    row(u"Type:"_s, i.type);
    row(u"Permissions:"_s, i.permissions);
    for (const auto &a : i.apps.first(std::min<qsizetype>(14, i.apps.size()))) apps << QVariantMap{{u"name"_s, a.name}, {u"icon"_s, a.icon}};
    return {{u"entry"_s, QVariant::fromValue(i.entry)}, {u"sizeText"_s, i.size < 0 ? QString() : formatSize(i.size)}, {u"rows"_s, rows}, {u"apps"_s, apps}};
}

void FilesService::setDefaultApp(int index)
{
    if (!m_info || index < 0 || index >= m_info->apps.size()) return;
    m_openWith.setDefault(m_info->type, m_info->apps[index].id);
    m_info->apps = m_openWith.appsFor(m_info->type);
    emit infoChanged();
}

// ── changing files ──────────────────────────────────────────────────────────

void FilesService::newItem(const QString &dir, bool folder)
{
    if (m_ops.inTrash(dir)) return;
    try {
        const auto path = std::make_shared<QString>(folder ? m_ops.newFolder(dir) : m_ops.newFile(dir));
        select(dir, {*path}, true);
        push({folder ? u"New Folder"_s : u"New Document"_s,
              [path, folder]() -> Task<> {
                  // Only while there is nothing in it.
                  if (folder) QDir().rmdir(*path);
                  else if (QFileInfo(*path).size() == 0) QFile::remove(*path);
                  co_return;
              },
              [this, path, folder, dir]() -> Task<> {
                  const QString name = FileOps::nameOf(*path);
                  *path = folder ? m_ops.newFolder(dir, name) : m_ops.newFile(dir, name);
                  co_return;
              }});
    } catch (const FileError &e) {
        alert(u"The operation can’t be completed."_s, e.message);
    }
    refresh();
}

bool FilesService::rename(const QString &path, const QString &text)
{
    const QString name = text.trimmed(), before = FileOps::nameOf(path);
    if (name == before || name.isEmpty()) return true;
    try {
        const QString to = m_ops.rename(path, name);
        select(FileOps::parentOf(path), {to});
        push({u"Rename"_s,
              [this, to, before]() -> Task<> {
                  m_ops.rename(to, before);
                  co_return;
              },
              [this, path, name]() -> Task<> {
                  m_ops.rename(path, name);
                  co_return;
              }});
    } catch (const FileError &e) {
        alert(e.message);
        return false;
    }
    refresh();
    return true;
}

void FilesService::moveToTrash(const QStringList &all)
{
    QStringList paths = all;
    paths.removeIf([this](const QString &p) { return m_ops.inTrash(p); });
    if (paths.isEmpty()) return;
    run(u"Moving %1 to the Trash"_s.arg(counted(paths)), static_cast<int>(paths.size()), [this, paths]() -> Task<> {
        const auto records = std::make_shared<QList<TrashRecord>>(co_await m_ops.trash(paths));
        if (records->isEmpty()) co_return;
        push({u"Move to Trash"_s,
              [this, records]() -> Task<> {
                  const auto back = co_await m_ops.putBack(*records);
                  if (!back.isEmpty()) select(FileOps::parentOf(back.first().to), targetsOf(back));
              },
              [this, records]() -> Task<> {
                  QStringList originals;
                  for (const auto &r : std::as_const(*records)) originals << r.original;
                  *records = co_await m_ops.trash(originals);
              }});
    }).detach();
}

void FilesService::putBack(const FileList &items)
{
    if (items.isEmpty()) return;
    run(u"Putting back %1"_s.arg(counted(pathsOf(items))), 1, [this, items]() -> Task<> {
        QList<TrashRecord> records;
        for (const auto &e : items)
            if (const auto r = m_ops.recordOf(e.path)) records << *r;
        if (records.size() < items.size()) alert(u"Some items can’t be restored."_s, u"Their original location isn’t known."_s);
        const auto moved = std::make_shared<QList<Transfer>>(co_await m_ops.putBack(records));
        if (moved->isEmpty()) co_return;
        const auto trashed = std::make_shared<QList<TrashRecord>>();
        push({u"Restore"_s,
              [this, moved, trashed]() -> Task<> { *trashed = co_await m_ops.trash(targetsOf(*moved)); },
              [this, moved, trashed]() -> Task<> { *moved = co_await m_ops.putBack(*trashed); }});
    }).detach();
}

Task<> FilesService::deleteForever(FileList items)
{
    if (items.isEmpty()) co_return;
    const bool one = items.size() == 1;
    const auto [button, all] = co_await ask({
        .title = u"Are you sure you want to delete %1?"_s.arg(one ? u"“%1”"_s.arg(items.first().displayName()) : u"these %1 items"_s.arg(items.size())),
        .message = (one ? u"This item"_s : u"These items"_s) + u" will be deleted immediately. You can’t undo this action."_s,
        .buttons = {u"Cancel"_s, u"Delete"_s},
        .main = 1,
        .icon = u"user-trash-full"_s,
    });
    if (button != 1) co_return;
    const QStringList paths = pathsOf(items);
    co_await run(u"Deleting %1"_s.arg(counted(paths)), 1, [this, paths]() -> Task<> { co_await m_ops.deleteForever(paths); });
}

void FilesService::emptyTrash() { askAndEmptyTrash().detach(); }

Task<> FilesService::askAndEmptyTrash()
{
    if (m_ops.trashIsEmpty()) co_return;
    const auto [button, all] = co_await ask({
        .title = u"Are you sure you want to permanently erase the items in the Trash?"_s,
        .message = u"You can’t undo this action."_s,
        .buttons = {u"Cancel"_s, u"Empty Trash"_s},
        .main = 1,
        .icon = u"user-trash-full"_s,
    });
    if (button == 1) co_await run(u"Emptying the Trash"_s, 1, [this]() -> Task<> { co_await m_ops.emptyTrash(); });
}

void FilesService::duplicate(const QStringList &paths)
{
    if (paths.isEmpty() || std::ranges::any_of(paths, [this](const QString &p) { return m_ops.inTrash(p); })) return;
    run(u"Duplicating %1"_s.arg(counted(paths)), 1, [this, paths]() -> Task<> {
        const auto made = std::make_shared<QList<Transfer>>(co_await m_ops.duplicate(paths));
        select(FileOps::parentOf(paths.first()), targetsOf(*made));
        push({u"Duplicate"_s,
              [this, made]() -> Task<> { co_await m_ops.trash(targetsOf(*made)); },
              [this, made]() -> Task<> { *made = co_await m_ops.duplicate(sourcesOf(*made)); }});
    }).detach();
}

void FilesService::createLink(const FileList &items)
{
    QList<Transfer> made;
    try {
        for (const auto &e : items) {
            const QString dir = FileOps::parentOf(e.path);
            made << Transfer{e.path, m_ops.link(e.path, FileOps::join(dir, FileOps::uniqueName(dir, e.name + u" link"_s, e.isDir)))};
        }
    } catch (const FileError &e) {
        alert(u"The operation can’t be completed."_s, e.message);
    }
    if (made.isEmpty()) return;
    select(FileOps::parentOf(made.first().to), targetsOf(made));
    push({u"Create Link"_s,
          [made]() -> Task<> {
              for (const auto &t : made)
                  if (QFileInfo(t.to).isSymLink()) QFile::remove(t.to);
              co_return;
          },
          [this, made]() -> Task<> {
              for (const auto &t : made) m_ops.link(t.from, t.to);
              co_return;
          }});
    refresh();
}

void FilesService::compress(const QStringList &paths)
{
    if (paths.isEmpty()) return;
    run(u"Compressing %1"_s.arg(counted(paths)), 1, [this, paths]() -> Task<> {
        const auto zip = std::make_shared<QString>(co_await m_ops.compress(paths));
        select(FileOps::parentOf(*zip), {*zip});
        push({u"Compress"_s,
              [this, zip]() -> Task<> { co_await m_ops.trash({*zip}); },
              [this, zip, paths]() -> Task<> { *zip = co_await m_ops.compress(paths); }});
    }).detach();
}

bool FilesService::accepts(const QStringList &paths, const QString &dir) const
{
    if (dir.isEmpty() || paths.isEmpty() || (m_ops.inTrash(dir) && dir != m_ops.trashFiles())) return false;
    // Not onto itself, or into what is in it.
    return std::ranges::none_of(paths, [&](const QString &p) { return dir == p || dir.startsWith(p + u'/'); });
}

void FilesService::drop(const QStringList &paths, const QString &dir, bool copy)
{
    if (dir == m_ops.trashFiles()) return moveToTrash(paths);
    QStringList sources = paths;
    if (!copy) sources.removeIf([&](const QString &p) { return FileOps::parentOf(p) == dir; });
    if (sources.isEmpty()) return;
    copy ? copyTo(sources, dir) : moveTo(sources, dir);
}

void FilesService::dropOnDesktop(const QStringList &paths, const QString &dragged, QPointF at, bool copy)
{
    const QString dir = m_desktop->path();
    if (!copy && !dragged.isEmpty() && FileOps::parentOf(dragged) == dir) return m_desktop->moveIcons(paths, dragged, at);
    QStringList names;
    for (const auto &p : paths) names << FileOps::nameOf(p);
    if (!copy) m_desktop->expect(names, at);
    drop(paths, dir, copy);
}

void FilesService::copyTo(const QStringList &paths, const QString &dir)
{
    run(u"Copying %1 to “%2”"_s.arg(counted(paths), m_places.titleOf(dir)), static_cast<int>(paths.size()), [this, paths, dir]() -> Task<> {
        // In the folder they are in already: "name copy", without a question.
        QStringList same, other;
        for (const auto &p : paths) (FileOps::parentOf(p) == dir ? same : other) << p;
        auto made = co_await m_ops.duplicate(same);
        made << co_await m_ops.copy(other, dir, conflict(false), [this](int done) {
            if (m_progress) m_progress->done = done, emit progressChanged();
        });
        if (made.isEmpty()) co_return;
        select(dir, targetsOf(made));
        const auto now = std::make_shared<QList<Transfer>>(made);
        push({u"Copy"_s,
              [this, now]() -> Task<> { co_await m_ops.trash(targetsOf(*now)); },
              [this, now, dir]() -> Task<> { *now = co_await m_ops.copy(sourcesOf(*now), dir); }});
    }).detach();
}

void FilesService::moveTo(const QStringList &paths, const QString &dir)
{
    run(u"Moving %1 to “%2”"_s.arg(counted(paths), m_places.titleOf(dir)), static_cast<int>(paths.size()), [this, paths, dir]() -> Task<> {
        const auto moved = std::make_shared<QList<Transfer>>(co_await m_ops.move(paths, dir, conflict(true), [this](int done) {
            if (m_progress) m_progress->done = done, emit progressChanged();
        }));
        if (moved->isEmpty()) co_return;
        select(dir, targetsOf(*moved));
        push({u"Move"_s,
              [this, moved]() -> Task<> {
                  for (const auto &t : std::as_const(*moved)) {
                      const auto back = co_await m_ops.move({t.to}, FileOps::parentOf(t.from));
                      // It may have got another name there.
                      if (!back.isEmpty() && back.first().to != t.from && !FileOps::exists(t.from)) m_ops.rename(back.first().to, FileOps::nameOf(t.from));
                  }
              },
              [this, moved, dir]() -> Task<> { *moved = co_await m_ops.move(sourcesOf(*moved), dir); }});
    }).detach();
}

// ── clipboard ───────────────────────────────────────────────────────────────

/// KDE's mark for files that were cut; others read it too.
static const QString kCutMark = u"application/x-kde-cutselection"_s;

void FilesService::copyItems(const FileList &items, bool cut)
{
    if (items.isEmpty()) return;
    auto *data = new QMimeData;
    QList<QUrl> urls;
    for (const auto &e : items) urls << QUrl::fromLocalFile(e.path);
    data->setUrls(urls);
    data->setText(pathsOf(items).join(u'\n'));
    if (cut) data->setData(kCutMark, "1");
    QGuiApplication::clipboard()->setMimeData(data);
}

void FilesService::copyPaths(const FileList &items)
{
    if (!items.isEmpty()) QGuiApplication::clipboard()->setText(pathsOf(items).join(u'\n'));
}

QStringList FilesService::clipboard() const
{
    const auto *data = QGuiApplication::clipboard()->mimeData();
    if (!data) return {};
    QStringList out;
    if (data->hasUrls()) {
        for (const auto &url : data->urls())
            if (url.isLocalFile()) out << url.toLocalFile();
    } else if (data->hasText()) {
        for (const auto &raw : data->text().split(u'\n')) {
            const QString line = raw.trimmed();
            if (line.startsWith("file://"_L1)) out << QUrl(line).toLocalFile();
            else if (line.startsWith(u'/')) out << line;
        }
    }
    out.removeIf([](const QString &p) { return !FileOps::exists(p); });
    return out;
}

void FilesService::paste(const QString &dir, bool move)
{
    const auto items = clipboard();
    if (items.isEmpty() || m_ops.inTrash(dir)) return;
    const auto *data = QGuiApplication::clipboard()->mimeData();
    if (!move && !(data && data->data(kCutMark) == "1")) return copyTo(items, dir);
    QGuiApplication::clipboard()->clear();
    drop(items, dir, false);
}

// ── menus ───────────────────────────────────────────────────────────────────

QVariantList FilesService::contextMenu(FilesWindow *window, bool background)
{
    m_menu = {window, background ? FileList() : window ? window->selected() : m_desktop->selected(), window ? window->path() : m_desktop->path()};
    const auto &items = m_menu.items;
    std::vector<MenuEntry> out;
    const auto add = [&](const QString &id, const QString &label, const QString &keys = {}, bool enabled = true) { out.emplace_back(MenuAction{id, label, keys, enabled}); };
    const auto line = [&] { out.emplace_back(MenuDivider{}); };
    if (items.isEmpty()) {
        const bool trash = m_menu.dir == m_ops.trashFiles();
        if (trash) {
            add(u"empty_trash"_s, u"Empty Trash"_s, {}, m_trashFull);
        } else {
            add(u"new_folder"_s, u"New Folder"_s);
            add(u"new_document"_s, u"New Document"_s);
        }
        line();
        add(u"properties"_s, u"Properties"_s);
        if (!trash) {
            const auto n = clipboard().size();
            line();
            add(u"paste"_s, pasteLabel(n), {}, n > 0);
        }
        line();
        if (window) {
            out.emplace_back(MenuAction{u"show_hidden"_s, u"Show Hidden Files"_s, u"Ctrl+Shift+."_s, true, window->showsHidden()});
        } else {
            add(u"show_desktop"_s, u"Show Desktop in Klara Files"_s);
            add(u"arrange_icons"_s, u"Arrange Icons"_s);
            add(u"change_wallpaper"_s, u"Change Wallpaper…"_s);
        }
        add(u"open_terminal"_s, u"Open in Terminal"_s);
        return toVariant(out);
    }
    const bool one = items.size() == 1;
    if (std::ranges::all_of(items, [this](const FileEntry &e) { return m_ops.inTrash(e.path); })) {
        add(u"restore_from_trash"_s, u"Restore"_s);
        add(u"delete_immediately"_s, u"Delete Immediately…"_s);
        line();
        add(u"properties"_s, u"Properties"_s);
        add(u"preview"_s, u"Preview"_s);
        line();
        add(u"copy"_s, u"Copy"_s);
        return toVariant(out);
    }
    add(u"open"_s, u"Open"_s);
    if (!appsForAll(items).isEmpty()) add(u"open_with"_s, u"Open With…"_s);
    line();
    add(u"move_to_trash"_s, u"Move to Trash"_s, u"Delete"_s);
    line();
    add(u"properties"_s, u"Properties"_s, u"Ctrl+I"_s);
    add(u"rename"_s, u"Rename"_s, {}, one);
    add(u"compress"_s, u"Compress "_s + (one ? u"“%1”"_s.arg(items.first().displayName()) : u"%1 Items"_s.arg(items.size())));
    add(u"duplicate"_s, u"Duplicate"_s, u"Ctrl+D"_s);
    add(u"create_link"_s, u"Create Link"_s);
    add(u"preview"_s, u"Preview"_s, u"Ctrl+Y"_s);
    line();
    add(u"copy"_s, one ? u"Copy"_s : u"Copy %1 Items"_s.arg(items.size()), u"Ctrl+C"_s);
    add(u"cut"_s, u"Cut"_s, u"Ctrl+X"_s);
    add(u"copy_path"_s, u"Copy Path"_s, u"Ctrl+Alt+C"_s);
    if (one && items.first().isDir) {
        line();
        add(u"open_terminal_here"_s, u"New Terminal at Folder"_s);
    }
    return toVariant(out);
}

QVariantList FilesService::openWithMenu()
{
    std::vector<MenuEntry> out;
    for (const auto &a : appsForAll(m_menu.items)) {
        if (out.size() == 12) break;
        out.emplace_back(MenuAction{u"app:"_s + a.id, out.empty() ? a.name + u" (default)"_s : a.name});
    }
    return toVariant(out);
}

void FilesService::contextAction(const QString &id)
{
    const Target t = m_menu;
    if (!id.startsWith("app:"_L1)) {
        perform(id, t);
        return;
    }
    for (const auto &a : appsForAll(t.items))
        if (a.id == id.sliced(4)) return launch(a, t.items);
}

bool FilesService::handleMenu(const QString &id) { return perform(id, target()); }

QString FilesService::pasteLabel(qsizetype n)
{
    return n > 1 ? u"Paste %1 Items"_s.arg(n) : n == 1 ? u"Paste Item"_s : u"Paste"_s;
}

std::optional<MenuItemState> FilesService::menuState(const QString &id) const
{
    static const QHash<QString, int> views{{u"view_icons"_s, FilesWindow::Icons}, {u"view_list"_s, FilesWindow::List},
                                           {u"view_columns"_s, FilesWindow::Columns}, {u"view_gallery"_s, FilesWindow::Gallery}};
    static const QHash<QString, int> sorts{{u"sort_name"_s, FilesWindow::Name}, {u"sort_kind"_s, FilesWindow::Kind},
                                           {u"sort_modified"_s, FilesWindow::Modified}, {u"sort_size"_s, FilesWindow::Size}};
    const auto when = [](bool enabled, const QString &label = {}) { return MenuItemState{enabled, false, label}; };
    const Target t = target();
    const auto *w = t.window.get();
    if (const auto v = views.constFind(id); v != views.cend()) return MenuItemState{w != nullptr, w && w->view() == *v, {}};
    if (const auto s = sorts.constFind(id); s != sorts.cend()) return MenuItemState{w != nullptr, w && w->sort() == *s, {}};
    if (id == "show_hidden"_L1) return MenuItemState{w != nullptr, w && w->showsHidden(), {}};
    if (id == "toggle_sidebar"_L1) return when(w, !w || w->showsSidebar() ? u"Hide Sidebar"_s : u"Show Sidebar"_s);
    if (id == "find"_L1) return when(w);
    if (id == "arrange_icons"_L1) return when(!w);
    if (id == "go_back"_L1) return when(w && w->canGoBack());
    if (id == "go_forward"_L1) return when(w && w->canGoForward());
    if (id == "go_parent"_L1) return when(w && w->path() != "/"_L1);

    if (id == "undo"_L1) return m_undo.isEmpty() ? when(false) : when(true, u"Undo "_s + m_undo.last().label);
    if (id == "redo"_L1) return m_redo.isEmpty() ? when(false) : when(true, u"Redo "_s + m_redo.last().label);

    const bool trashed = m_ops.inTrash(t.dir) || (!t.items.isEmpty() && std::ranges::all_of(t.items, [this](const FileEntry &e) { return m_ops.inTrash(e.path); }));
    if (id == "new_folder"_L1 || id == "new_document"_L1) return when(!trashed && QFileInfo(t.dir).isWritable());
    if (id == "paste"_L1 || id == "move_here"_L1) {
        const auto n = clipboard().size();
        return when(n > 0 && !trashed, id == "paste"_L1 ? pasteLabel(n) : n > 1 ? u"Move %1 Items Here"_s.arg(n) : u"Move Item Here"_s);
    }
    if (id == "empty_trash"_L1) return when(m_trashFull);
    if (id == "rename"_L1) return when(t.items.size() == 1 && !trashed);
    if (id == "restore_from_trash"_L1) return when(!t.items.isEmpty() && trashed);
    if (id == "preview"_L1 || id == "copy"_L1 || id == "copy_path"_L1) return when(!t.items.isEmpty());
    static const QSet<QString> onFiles{u"open"_s, u"compress"_s, u"duplicate"_s, u"create_link"_s, u"move_to_trash"_s, u"cut"_s};
    if (onFiles.contains(id)) return when(!t.items.isEmpty() && !trashed);
    return std::nullopt;
}

bool FilesService::perform(const QString &id, const Target &t)
{
    using Do = void (*)(FilesService &, const Target &);
    static const QHash<QString, Do> table{
        {u"new_window"_s, [](auto &f, auto &) { f.openPlace(Place::Home); }},
        {u"new_folder"_s, [](auto &f, auto &t) { f.newItem(t.dir, true); }},
        {u"new_document"_s, [](auto &f, auto &t) { f.newItem(t.dir, false); }},
        {u"open"_s, [](auto &f, auto &t) { f.openAll(t); }},
        {u"preview"_s, [](auto &f, auto &t) { f.previewSelection(t); }},
        {u"properties"_s, [](auto &f, auto &t) { f.showInfo(t.items.isEmpty() ? t.dir : t.items.first().path).detach(); }},
        {u"rename"_s, [](auto &f, auto &t) {
             if (t.items.size() != 1) return;
             if (t.window) t.window->startRename(t.items.first().path);
             else f.m_desktop->startRename(t.items.first().path);
         }},
        {u"duplicate"_s, [](auto &f, auto &t) { f.duplicate(pathsOf(t.items)); }},
        {u"create_link"_s, [](auto &f, auto &t) { f.createLink(t.items); }},
        {u"compress"_s, [](auto &f, auto &t) { f.compress(pathsOf(t.items)); }},
        {u"move_to_trash"_s, [](auto &f, auto &t) { f.moveToTrash(pathsOf(t.items)); }},
        {u"restore_from_trash"_s, [](auto &f, auto &t) { f.putBack(t.items); }},
        {u"delete_immediately"_s, [](auto &f, auto &t) { f.deleteForever(t.items).detach(); }},
        {u"empty_trash"_s, [](auto &f, auto &) { f.emptyTrash(); }},
        {u"find"_s, [](auto &f, auto &t) { if (t.window) emit f.findRequested(t.window); }},
        {u"undo"_s, [](auto &f, auto &) { f.stepBack(false).detach(); }},
        {u"redo"_s, [](auto &f, auto &) { f.stepBack(true).detach(); }},
        {u"cut"_s, [](auto &f, auto &t) { f.copyItems(t.items, true); }},
        {u"copy"_s, [](auto &f, auto &t) { f.copyItems(t.items, false); }},
        {u"paste"_s, [](auto &f, auto &t) { f.paste(t.dir); }},
        {u"move_here"_s, [](auto &f, auto &t) { f.paste(t.dir, true); }},
        {u"copy_path"_s, [](auto &f, auto &t) { f.copyPaths(t.items); }},
        {u"select_all"_s, [](auto &f, auto &t) { t.window ? t.window->selectAll() : f.m_desktop->selectAll(); }},
        {u"show_hidden"_s, [](auto &, auto &t) { if (t.window) t.window->toggleHidden(); }},
        {u"toggle_sidebar"_s, [](auto &, auto &t) { if (t.window) t.window->toggleSidebar(); }},
        {u"go_back"_s, [](auto &, auto &t) { if (t.window) t.window->goBack(); }},
        {u"go_forward"_s, [](auto &, auto &t) { if (t.window) t.window->goForward(); }},
        {u"go_parent"_s, [](auto &, auto &t) { if (t.window) t.window->goUp(); }},
        {u"show_desktop"_s, [](auto &f, auto &) { f.openPlace(Place::Desktop); }},
        {u"arrange_icons"_s, [](auto &f, auto &t) { if (!t.window) f.m_desktop->arrange(); }},
        {u"change_wallpaper"_s, [](auto &f, auto &) { emit f.wallpaperWanted(); }},
        {u"open_terminal"_s, [](auto &f, auto &t) { f.openTerminal(t.dir); }},
        {u"open_terminal_here"_s, [](auto &f, auto &t) { f.openTerminal(t.items.first().path); }},
    };
    static const QHash<QString, Place> places{
        {u"go_recents"_s, Place::Home}, {u"go_home"_s, Place::Home}, {u"go_documents"_s, Place::Documents}, {u"go_desktop"_s, Place::Desktop},
        {u"go_downloads"_s, Place::Downloads}, {u"go_applications"_s, Place::Applications}, {u"go_computer"_s, Place::Computer}, {u"go_trash"_s, Place::Trash}};
    static const QHash<QString, FilesWindow::View> views{
        {u"view_icons"_s, FilesWindow::Icons}, {u"view_list"_s, FilesWindow::List}, {u"view_columns"_s, FilesWindow::Columns}, {u"view_gallery"_s, FilesWindow::Gallery}};
    static const QHash<QString, FilesWindow::Sort> sorts{
        {u"sort_name"_s, FilesWindow::Name}, {u"sort_kind"_s, FilesWindow::Kind}, {u"sort_modified"_s, FilesWindow::Modified}, {u"sort_size"_s, FilesWindow::Size}};

    if (const auto it = table.constFind(id); it != table.cend()) {
        (*it)(*this, t);
    } else if (const auto p = places.constFind(id); p != places.cend()) {
        if (t.window) t.window->go(m_places.pathOf(*p));
        else openPlace(*p);
    } else if (const auto v = views.constFind(id); v != views.cend()) {
        if (t.window) t.window->setView(*v);
    } else if (const auto s = sorts.constFind(id); s != sorts.cend()) {
        if (t.window) t.window->sortBy(*s);
    } else {
        return false; // close_window, minimize, zoom…: the shell
    }
    return true;
}

// ── keys ────────────────────────────────────────────────────────────────────

bool FilesService::typing()
{
    const auto *focus = QGuiApplication::focusObject();
    return focus && (focus->inherits("QQuickTextInput") || focus->inherits("QQuickTextEdit"));
}

bool FilesService::handleKey(const QKeyEvent &event)
{
    if (event.type() != QEvent::KeyPress) return false;
    const int key = event.key();
    const auto mods = event.modifiers();
    const bool down = !event.isAutoRepeat(), enter = key == Qt::Key_Return || key == Qt::Key_Enter;
    if (asking()) {
        const auto &d = m_dialogs.front();
        if (down && key == Qt::Key_Escape) answer(d.cancel);
        else if (down && enter) answer(d.main);
        return true; // nothing else until it is answered
    }
    if (auto *s = chooser()) return s->handleKey(event);
    if (typing()) return false;
    const bool super = mods & Qt::MetaModifier, cmd = super || mods & Qt::ControlModifier;
    const bool shift = mods & Qt::ShiftModifier, alt = mods & Qt::AltModifier;

    if (m_info && (key == Qt::Key_Escape || (cmd && key == Qt::Key_W))) {
        closeInfo();
        return true;
    }
    const int dx = key == Qt::Key_Right ? 1 : key == Qt::Key_Left ? -1 : 0, dy = key == Qt::Key_Down ? 1 : key == Qt::Key_Up ? -1 : 0;
    if (!m_preview.isEmpty()) {
        if (key == Qt::Key_Space || key == Qt::Key_Escape) {
            if (down) closePreview();
            return true;
        }
        if (dx || dy) {
            stepPreview(dx + dy);
            return true;
        }
    }
    if (m_shell->focusedAppId() != kFilesAppId || m_shell->spreadActive()) return false;

    auto *w = activeWindow();
    const auto menu = [&](const char *id) {
        if (down) handleMenu(QLatin1String(id));
        return true;
    };
    if (key == Qt::Key_Space && !cmd) return menu("preview");
    const bool backspace = key == Qt::Key_Backspace, del = key == Qt::Key_Delete;
    if (cmd && shift && backspace) return menu("empty_trash");
    if ((cmd && alt && backspace) || (del && shift)) return menu("delete_immediately");
    if ((cmd && backspace) || del) {
        const auto items = target().items;
        const bool gone = !items.isEmpty() && std::ranges::all_of(items, [this](const FileEntry &e) { return m_ops.inTrash(e.path); });
        return menu(gone ? "delete_immediately" : "move_to_trash");
    }
    if (key == Qt::Key_F2) return menu("rename");
    // Ctrl and the arrows are for Workspaces and Overview.
    if (alt || super) {
        if (key == Qt::Key_Up && w) return menu("go_parent");
        if (key == Qt::Key_Down) return menu("open");
        if (key == Qt::Key_Left) return menu("go_back");
        if (key == Qt::Key_Right) return menu("go_forward");
    }
    if (cmd) {
        static const QHash<int, const char *> plain{
            {Qt::Key_BracketLeft, "go_back"}, {Qt::Key_BracketRight, "go_forward"}, {Qt::Key_1, "view_icons"}, {Qt::Key_2, "view_list"},
            {Qt::Key_3, "view_columns"}, {Qt::Key_4, "view_gallery"}, {Qt::Key_N, "new_window"}, {Qt::Key_O, "open"}, {Qt::Key_Y, "preview"},
            {Qt::Key_I, "properties"}, {Qt::Key_D, "duplicate"}, {Qt::Key_A, "select_all"}, {Qt::Key_C, "copy"}, {Qt::Key_X, "cut"},
            {Qt::Key_V, "paste"}, {Qt::Key_Z, "undo"}, {Qt::Key_F, "find"}};
        static const QHash<int, const char *> shifted{
            {Qt::Key_N, "new_folder"}, {Qt::Key_Z, "redo"}, {Qt::Key_Period, "show_hidden"}, {Qt::Key_Greater, "show_hidden"}, {Qt::Key_Colon, "show_hidden"},
            {Qt::Key_H, "go_home"}, {Qt::Key_O, "go_documents"}, {Qt::Key_A, "go_applications"}, {Qt::Key_C, "go_computer"}, {Qt::Key_L, "go_downloads"},
            {Qt::Key_D, "go_desktop"}, {Qt::Key_F, "go_recents"}};
        static const QHash<int, const char *> withAlt{{Qt::Key_C, "copy_path"}, {Qt::Key_V, "move_here"}};
        if (!shift && !alt && key == Qt::Key_W && w) {
            if (down) m_shell->closeWindow(m_shell->focusedWindow()->id);
            return true;
        }
        const auto *id = (shift ? shifted : alt ? withAlt : plain).value(key, nullptr);
        return id && menu(id);
    }
    if (enter) return menu("rename");
    if (dx || dy) {
        if (w) return w->arrow(dx, dy);
        m_desktop->step(dx + dy);
        return true;
    }
    if (key == Qt::Key_Escape && w) {
        if (w->isSearching()) return w->search({}), true;
        if (!w->selection().paths.isEmpty()) return w->clearSelection(), true;
    }
    const QString text = event.text();
    if (!alt && text.size() == 1 && (text.front().isLetterOrNumber() || text == "_"_L1)) return typeSelect(w, text), true;
    return false;
}

/// Goes to the first entry that begins with what is typed in a row.
void FilesService::typeSelect(FilesWindow *window, const QString &letter)
{
    m_typed = m_typedAt.isValid() && m_typedAt.elapsed() < 900 ? m_typed + letter : letter;
    m_typedAt.start();
    const auto &list = window ? window->entries()->entries() : m_desktop->entries();
    const auto e = std::ranges::find_if(list, [this](const FileEntry &e) { return e.displayName().startsWith(m_typed, Qt::CaseInsensitive); });
    if (e == list.end()) return;
    if (window) window->select({e->path});
    else m_desktop->select({e->path});
}

} // namespace nexit
