#include "file_ops.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QUrl>

#include <array>
#include <cerrno>
#include <cstring>
#include <filesystem>

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

QString reason(int error)
{
    switch (error) {
    case EPERM:
    case EACCES: return u"you don’t have permission."_s;
    case ENOENT: return u"it no longer exists."_s;
    case EEXIST: return u"an item with that name already exists."_s;
    case ENOSPC: return u"there isn’t enough free space."_s;
    case EROFS: return u"the disk is read-only."_s;
    case ENOTEMPTY: return u"the folder isn’t empty."_s;
    default: return QString::fromLocal8Bit(std::strerror(error));
    }
}

[[noreturn]] void fail(const QString &what, const QString &why) { throw FileError{what + u": "_s + why}; }
QString quoted(const QString &path) { return u"“"_s + FileOps::nameOf(path) + u"”"_s; }

/// Runs a tool to its end; what it complained about, empty if it went well.
/// Exit codes up to `harmless` are mere warnings.
QString tool(const QString &program, const QStringList &args, const QString &dir = {}, int harmless = 0)
{
    QProcess p;
    p.setWorkingDirectory(dir);
    p.start(program, args);
    if (!p.waitForStarted()) return u"“%1” isn’t installed."_s.arg(program);
    p.waitForFinished(-1);
    if (p.exitStatus() == QProcess::NormalExit && p.exitCode() <= harmless) return {};
    const QString said = QString::fromLocal8Bit(p.readAllStandardError()).trimmed();
    if (said.contains("Permission denied"_L1)) return reason(EACCES);
    if (said.contains("No space left"_L1)) return reason(ENOSPC);
    return said.isEmpty() ? u"error %1"_s.arg(p.exitCode()) : said;
}

// The following run on other threads.

void copyItem(const QString &from, const QString &to)
{
    // Keeps permissions, times and links.
    QStringList args{u"-a"_s};
#ifdef Q_OS_LINUX
    args << u"--reflink=auto"_s;
#endif
    if (const QString why = tool(u"cp"_s, args << u"--"_s << from << to); !why.isEmpty()) fail(quoted(from) + u" couldn’t be copied"_s, why);
}

void removeItem(const QString &path)
{
    std::error_code error;
    std::filesystem::remove_all(QFile::encodeName(path).toStdString(), error); // not through links
    if (error && error.value() != ENOENT) fail(quoted(path) + u" couldn’t be deleted"_s, reason(error.value()));
}

void moveItem(const QString &from, const QString &to)
{
    if (::rename(QFile::encodeName(from).constData(), QFile::encodeName(to).constData()) == 0) return;
    if (errno != EXDEV) fail(quoted(from) + u" couldn’t be moved"_s, reason(errno));
    // Another file system.
    copyItem(from, to);
    removeItem(from);
}

TrashRecord trashItem(const QString &path, const QString &files, const QString &infos)
{
    const auto [stem, ext] = FileOps::splitExtension(FileOps::nameOf(path), FileOps::isFolder(path));
    TrashRecord r{path, {}, {}};
    // The info file is made first, and only if there is none: that claims the name.
    int fd = -1;
    for (int n = 1; fd < 0; ++n) {
        const QString name = n == 1 ? stem + ext : stem + u' ' + QString::number(n) + ext;
        r.trashed = files + u'/' + name;
        r.info = infos + u'/' + name + u".trashinfo"_s;
        if (FileOps::exists(r.trashed)) continue;
        fd = ::open(QFile::encodeName(r.info).constData(), O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0600);
        if (fd < 0 && errno != EEXIST) fail(quoted(path) + u" couldn’t be moved to the Trash"_s, reason(errno));
    }
    QFile info;
    const QByteArray text = "[Trash Info]\nPath=" + QUrl::toPercentEncoding(path, "/") + "\nDeletionDate=" + QDateTime::currentDateTime().toString(u"yyyy-MM-ddTHH:mm:ss"_s).toLatin1() + '\n';
    const bool written = info.open(fd, QIODevice::WriteOnly, QFileDevice::AutoCloseHandle) && info.write(text) == text.size() && info.flush();
    info.close();
    try {
        if (!written) fail(quoted(path) + u" couldn’t be moved to the Trash"_s, reason(ENOSPC));
        moveItem(path, r.trashed);
    } catch (...) {
        QFile::remove(r.info);
        throw;
    }
    return r;
}

bool isInside(const QString &path, const QString &dir) { return path == dir || path.startsWith(dir.endsWith(u'/') ? dir : dir + u'/'); }

constexpr std::array kArchives{".tar.gz"_L1, ".tar.xz"_L1, ".tar.bz2"_L1, ".tar.zst"_L1, ".tgz"_L1, ".txz"_L1, ".tbz2"_L1, ".zip"_L1, ".tar"_L1};

} // namespace

FileOps::FileOps(QString trashDir, QObject *parent) : QObject(parent), m_trash(std::move(trashDir)) {}

QString FileOps::defaultTrash()
{
    const QString data = qEnvironmentVariable("XDG_DATA_HOME");
    return (data.isEmpty() ? QDir::homePath() + u"/.local/share"_s : data) + u"/Trash"_s;
}

bool FileOps::trashIsEmpty() const { return QDir(trashFiles()).isEmpty(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot); }

// ── names ───────────────────────────────────────────────────────────────────

QString FileOps::nameOf(const QString &path)
{
    QStringView p = path;
    while (p.size() > 1 && p.endsWith(u'/')) p.chop(1);
    return p == u'/' ? u"/"_s : p.sliced(p.lastIndexOf(u'/') + 1).toString();
}

QString FileOps::parentOf(const QString &path)
{
    const auto i = path.lastIndexOf(u'/');
    return i <= 0 ? u"/"_s : path.left(i);
}

QString FileOps::join(const QString &dir, const QString &name) { return dir.endsWith(u'/') ? dir + name : dir + u'/' + name; }

std::pair<QString, QString> FileOps::splitExtension(const QString &name, bool isDir)
{
    const auto dot = isDir ? -1 : name.lastIndexOf(u'.');
    return dot <= 0 ? std::pair(name, QString()) : std::pair(name.left(dot), name.sliced(dot));
}

bool FileOps::exists(const QString &path)
{
    struct stat s;
    return ::lstat(QFile::encodeName(path).constData(), &s) == 0;
}

bool FileOps::isFolder(const QString &path)
{
    struct stat s;
    return ::lstat(QFile::encodeName(path).constData(), &s) == 0 && S_ISDIR(s.st_mode);
}

QString FileOps::uniqueName(const QString &dir, const QString &name, bool isDir, bool copy)
{
    if (!copy && !exists(join(dir, name))) return name;
    const auto [stem, ext] = splitExtension(name, isDir);
    const QString base = copy ? stem + u" copy"_s : stem;
    if (copy && !exists(join(dir, base + ext))) return base + ext;
    for (int n = 2;; ++n)
        if (const QString free = base + u' ' + QString::number(n) + ext; !exists(join(dir, free))) return free;
}

QString FileOps::nameProblem(const QString &name)
{
    if (name.trimmed().isEmpty()) return u"Please enter a name."_s;
    if (name.contains(u'/')) return u"The name “%1” contains a “/”, which can’t be used in a file name."_s.arg(name);
    if (name == "."_L1 || name == ".."_L1) return u"The name “%1” is reserved by the system."_s.arg(name);
    if (QFile::encodeName(name).size() > 255) return u"The name is too long."_s;
    return {};
}

// ── making and renaming ─────────────────────────────────────────────────────

QString FileOps::newFolder(const QString &dir, const QString &name)
{
    const QString path = join(dir, uniqueName(dir, name, true));
    if (::mkdir(QFile::encodeName(path).constData(), 0777) != 0) fail(u"The folder couldn’t be created"_s, reason(errno));
    return path;
}

QString FileOps::newFile(const QString &dir, const QString &name)
{
    const QString path = join(dir, uniqueName(dir, name));
    const int fd = ::open(QFile::encodeName(path).constData(), O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0666);
    if (fd < 0) fail(u"The document couldn’t be created"_s, reason(errno));
    ::close(fd);
    return path;
}

QString FileOps::rename(const QString &path, const QString &name)
{
    if (const QString problem = nameProblem(name); !problem.isEmpty()) throw FileError{problem};
    if (name == nameOf(path)) return path;
    const QString to = join(parentOf(path), name);
    // Only another case: where case does not count, that is the same file.
    if (exists(to) && to.compare(path, Qt::CaseInsensitive) != 0) throw FileError{u"The name “%1” is already taken. Please choose a different name."_s.arg(name)};
    if (::rename(QFile::encodeName(path).constData(), QFile::encodeName(to).constData()) != 0) fail(quoted(path) + u" couldn’t be renamed"_s, reason(errno));
    return to;
}

QString FileOps::link(const QString &target, const QString &at)
{
    if (::symlink(QFile::encodeName(target).constData(), QFile::encodeName(at).constData()) != 0) fail(u"The link couldn’t be created"_s, reason(errno));
    return at;
}

// ── copying and moving ──────────────────────────────────────────────────────

Task<QList<Transfer>> FileOps::copy(QStringList sources, QString dir, OnConflict ask, OnProgress progress)
{
    return transfer(std::move(sources), std::move(dir), false, std::move(ask), std::move(progress));
}

Task<QList<Transfer>> FileOps::move(QStringList sources, QString dir, OnConflict ask, OnProgress progress)
{
    return transfer(std::move(sources), std::move(dir), true, std::move(ask), std::move(progress));
}

Task<QList<Transfer>> FileOps::transfer(QStringList sources, QString dir, bool move, OnConflict ask, OnProgress progress)
{
    if (!QFileInfo(dir).isDir()) throw FileError{u"The destination folder doesn’t exist."_s};
    QList<Transfer> out;
    std::optional<Conflict> remembered;
    int done = -1;
    for (const auto &from : sources) {
        ++done;
        if (progress) progress(done);
        if (!exists(from)) continue;
        const QString name = nameOf(from);
        const bool isDir = isFolder(from);
        if (isDir && isInside(dir, from)) throw FileError{u"The folder “%1” can’t be %2 into itself."_s.arg(name, move ? u"moved"_s : u"copied"_s)};
        QString to = join(dir, name);
        if (move && to == from) continue; // dropped where it already is
        if (exists(to)) {
            Conflict choice = remembered.value_or(Conflict::KeepBoth);
            if (!remembered && ask) {
                const auto answer = co_await ask(name, isDir);
                choice = answer.choice;
                if (answer.applyToAll) remembered = choice;
            }
            if (choice == Conflict::Stop) co_return out;
            if (choice == Conflict::Skip || (choice == Conflict::Replace && to == from)) continue;
            if (choice == Conflict::KeepBoth) {
                to = join(dir, uniqueName(dir, name, isDir));
            } else {
                // The old one goes only after the new one is there.
                const QString aside = join(dir, uniqueName(dir, u".klara-replaced"_s, true));
                co_await Background(this, [=] {
                    moveItem(to, aside);
                    try {
                        move ? moveItem(from, to) : copyItem(from, to);
                    } catch (...) {
                        try {
                            if (exists(to)) removeItem(to);
                            moveItem(aside, to);
                        } catch (const FileError &) {
                            // The first error says more.
                        }
                        throw;
                    }
                    removeItem(aside);
                });
                out << Transfer{from, to};
                continue;
            }
        }
        co_await Background(this, [=] { move ? moveItem(from, to) : copyItem(from, to); });
        out << Transfer{from, to};
    }
    if (progress) progress(static_cast<int>(sources.size()));
    co_return out;
}

Task<QList<Transfer>> FileOps::duplicate(QStringList sources)
{
    QList<Transfer> out;
    for (const auto &from : sources) {
        const QString dir = parentOf(from), to = join(dir, uniqueName(dir, nameOf(from), isFolder(from), true));
        co_await Background(this, [from, to] { copyItem(from, to); });
        out << Transfer{from, to};
    }
    co_return out;
}

// ── Trash ───────────────────────────────────────────────────────────────────

Task<QList<TrashRecord>> FileOps::trash(QStringList paths)
{
    const QString files = trashFiles(), infos = trashInfo();
    if (!QDir().mkpath(files) || !QDir().mkpath(infos)) fail(u"The Trash can’t be used"_s, reason(EACCES));
    QList<TrashRecord> out;
    for (const auto &path : paths) {
        if (!exists(path) || inTrash(path)) continue;
        out << co_await Background(this, [=] { return trashItem(path, files, infos); });
    }
    co_return out;
}

std::optional<TrashRecord> FileOps::recordOf(const QString &trashed) const
{
    QFile info(trashInfo() + u'/' + nameOf(trashed) + u".trashinfo"_s);
    if (!info.open(QIODevice::ReadOnly)) return std::nullopt;
    for (const auto &line : info.readAll().split('\n'))
        if (line.startsWith("Path=")) return TrashRecord{QUrl::fromPercentEncoding(line.sliced(5).trimmed()), trashed, info.fileName()};
    return std::nullopt;
}

Task<QList<Transfer>> FileOps::putBack(QList<TrashRecord> records)
{
    QList<Transfer> out;
    for (const auto &r : records) {
        if (!exists(r.trashed)) continue;
        const QString dir = parentOf(r.original);
        if (!QDir().mkpath(dir)) fail(quoted(r.original) + u" couldn’t be restored"_s, reason(EACCES));
        const QString to = join(dir, uniqueName(dir, nameOf(r.original), isFolder(r.trashed)));
        co_await Background(this, [=] {
            moveItem(r.trashed, to);
            QFile::remove(r.info);
        });
        out << Transfer{r.trashed, to};
    }
    co_return out;
}

Task<> FileOps::deleteForever(QStringList paths)
{
    for (const auto &path : paths) {
        const QString info = parentOf(path) == trashFiles() ? trashInfo() + u'/' + nameOf(path) + u".trashinfo"_s : QString();
        co_await Background(this, [=] {
            removeItem(path);
            if (!info.isEmpty()) QFile::remove(info);
        });
    }
}

Task<> FileOps::emptyTrash()
{
    const QString trash = m_trash;
    co_await Background(this, [=] {
        for (const auto &part : {u"/files"_s, u"/info"_s, u"/expunged"_s}) {
            const QDir dir(trash + part);
            for (const auto &name : dir.entryList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot)) removeItem(join(dir.path(), name));
        }
    });
}

// ── archives ────────────────────────────────────────────────────────────────

bool FileOps::isArchive(const QString &name)
{
    return std::ranges::any_of(kArchives, [&](QLatin1String end) { return name.endsWith(end, Qt::CaseInsensitive); });
}

Task<QString> FileOps::compress(QStringList paths)
{
    if (paths.isEmpty()) throw FileError{u"Nothing to compress."_s};
    const QString dir = parentOf(paths.first());
    const QString to = join(dir, uniqueName(dir, paths.size() == 1 ? nameOf(paths.first()) + u".zip"_s : u"Archive.zip"_s));
    QStringList args{u"-r"_s, u"-y"_s, u"-q"_s, to, u"--"_s};
    for (const auto &p : std::as_const(paths)) args << nameOf(p);
    co_await Background(this, [=] {
        if (const QString why = tool(u"zip"_s, args, dir); !why.isEmpty()) fail(u"The archive couldn’t be created"_s, why);
    });
    co_return to;
}

Task<QString> FileOps::extract(QString archive)
{
    co_return co_await Background(this, [=] {
        const QString dir = parentOf(archive);
        QString stem = nameOf(archive);
        for (const auto end : kArchives)
            if (stem.endsWith(end, Qt::CaseInsensitive)) {
                stem.chop(end.size());
                break;
            }
        const QString to = join(dir, uniqueName(dir, stem.isEmpty() ? u"Archive"_s : stem, true));
        if (!QDir().mkdir(to)) fail(quoted(archive) + u" couldn’t be expanded"_s, reason(EACCES));
        const QString why = archive.endsWith(".zip"_L1, Qt::CaseInsensitive) ? tool(u"unzip"_s, {u"-q"_s, archive, u"-d"_s, to}, {}, 1)
                                                                            : tool(u"tar"_s, {u"-xf"_s, archive, u"-C"_s, to});
        if (!why.isEmpty()) {
            removeItem(to);
            fail(quoted(archive) + u" couldn’t be expanded"_s, why);
        }
        // Only one folder in it: that one is enough.
        const auto inside = QDir(to).entryList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot);
        if (inside.size() != 1 || !isFolder(join(to, inside.first()))) return to;
        // Aside first, as it may be called like the folder around it.
        const QString only = join(dir, uniqueName(dir, u".klara-expanded"_s, true));
        moveItem(join(to, inside.first()), only);
        removeItem(to);
        const QString target = join(dir, uniqueName(dir, inside.first(), true));
        moveItem(only, target);
        return target;
    });
}

} // namespace nexit
