#include "file_entry.h"

#include "core/desktop_entry.h"
#include "file_ops.h"

#include <QDirIterator>
#include <QHash>

#include <algorithm>
#include <array>
#include <numeric>
#include <utility>
#include <vector>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

const QHash<QString, FileKind> &kinds()
{
    static const auto table = [] {
        QHash<QString, FileKind> t;
        const auto add = [&](FileKind kind, const char *names) {
            for (const auto &n : QString::fromLatin1(names).split(u' ')) t.insert(n, kind);
        };
        add(FileKind::Image, "png jpg jpeg gif webp bmp ico svg");
        add(FileKind::Text, "txt md log csv ini cfg conf yaml yml toml rtf");
        add(FileKind::Code, "dart py js ts c h cpp hpp cc rs go java kt swift sh bash ps1 bat cmd rb lua cs php sql cmake gradle qml "
                            "html htm xml css json jsonc lock");
        add(FileKind::Pdf, "pdf");
        add(FileKind::Audio, "mp3 wav flac ogg m4a aac opus");
        add(FileKind::Video, "mp4 mkv webm mov avi");
        add(FileKind::Archive, "zip tar gz xz bz2 7z rar deb rpm zst");
        add(FileKind::Document, "doc docx odt");
        add(FileKind::Spreadsheet, "xls xlsx ods");
        add(FileKind::Presentation, "ppt pptx odp");
        add(FileKind::Executable, "exe msi bin run");
        add(FileKind::AppImage, "appimage");
        return t;
    }();
    return table;
}

} // namespace

QString FileEntry::extension() const
{
    const auto dot = name.lastIndexOf(u'.');
    return dot <= 0 ? QString() : name.sliced(dot + 1).toLower();
}

FileKind FileEntry::kind() const { return isDir ? FileKind::Folder : kinds().value(extension(), FileKind::Other); }

QString FileEntry::iconName() const
{
    if (!icon.isEmpty()) return icon;
    if (isDir) {
        static const QHash<QString, QString> places{
            {u"desktop"_s, u"user-desktop"_s}, {u"documents"_s, u"folder-documents"_s}, {u"downloads"_s, u"folder-download"_s},
            {u"pictures"_s, u"folder-pictures"_s}, {u"music"_s, u"folder-music"_s}, {u"videos"_s, u"folder-videos"_s}};
        return places.value(name.toLower(), u"folder"_s);
    }
    const QString ext = extension();
    if (ext == "html"_L1 || ext == "htm"_L1 || ext == "xml"_L1 || ext == "css"_L1) return u"text-html"_s;
    if (ext == "json"_L1 || ext == "jsonc"_L1 || ext == "lock"_L1) return u"application-json"_s;
    switch (kind()) {
    case FileKind::Folder: return u"folder"_s;
    case FileKind::Image: return u"image-x-generic"_s;
    case FileKind::Text: return u"text-x-generic"_s;
    case FileKind::Code: return u"text-x-script"_s;
    case FileKind::Pdf: return u"application-pdf"_s;
    case FileKind::Audio: return u"audio-x-generic"_s;
    case FileKind::Video: return u"video-x-generic"_s;
    case FileKind::Archive: return u"package-x-generic"_s;
    case FileKind::Document: return u"x-office-document"_s;
    case FileKind::Spreadsheet: return u"x-office-spreadsheet"_s;
    case FileKind::Presentation: return u"x-office-presentation"_s;
    case FileKind::Executable:
    case FileKind::AppImage: return u"application-x-executable"_s;
    case FileKind::Other: break;
    }
    return u"unknown"_s;
}

QString FileEntry::kindText() const
{
    if (!label.isEmpty() && name.endsWith(".desktop"_L1)) return u"Application"_s;
    switch (kind()) {
    case FileKind::Folder: return u"Folder"_s;
    case FileKind::Image: return extension().toUpper() + u" image"_s;
    case FileKind::Text: return u"Plain text"_s;
    case FileKind::Code: return extension().toUpper() + u" source"_s;
    case FileKind::Pdf: return u"PDF document"_s;
    case FileKind::Audio: return u"Audio"_s;
    case FileKind::Video: return u"Video"_s;
    case FileKind::Archive: return u"Archive"_s;
    case FileKind::Document: return u"Document"_s;
    case FileKind::Spreadsheet: return u"Spreadsheet"_s;
    case FileKind::Presentation: return u"Presentation"_s;
    case FileKind::Executable: return u"Program"_s;
    case FileKind::AppImage: return u"Application (not installed)"_s;
    case FileKind::Other: break;
    }
    return extension().isEmpty() ? u"Document"_s : extension().toUpper() + u" file"_s;
}

QString FileEntry::sizeText() const { return isDir ? u"--"_s : formatSize(size); }
QString FileEntry::dateText() const { return formatDate(modified); }
QString FileEntry::stem() const { return FileOps::splitExtension(name, isDir).first; }

QUrl FileEntry::picture() const
{
    QUrl url = QUrl::fromLocalFile(path);
    url.setQuery(QString::number(modified.toMSecsSinceEpoch()));
    return url;
}

int naturalCompare(const QString &a, const QString &b)
{
    qsizetype i = 0, j = 0;
    const auto part = [](const QString &s, qsizetype &at) {
        const auto start = at;
        const auto digit = [](QChar c) { return c >= u'0' && c <= u'9'; };
        const bool number = digit(s[at]);
        while (at < s.size() && digit(s[at]) == number) ++at;
        return std::pair(QStringView(s).sliced(start, at - start), number);
    };
    while (i < a.size() && j < b.size()) {
        const auto [x, xNumber] = part(a, i);
        const auto [y, yNumber] = part(b, j);
        int c;
        if (xNumber && yNumber) {
            const auto bare = [](QStringView v) {
                while (v.size() > 1 && v.front() == u'0') v = v.sliced(1);
                return v;
            };
            const auto m = bare(x), n = bare(y);
            c = m.size() != n.size() ? (m.size() < n.size() ? -1 : 1) : m.compare(n);
        } else {
            c = x.compare(y, Qt::CaseInsensitive);
        }
        if (c != 0) return c;
    }
    return (i < a.size()) - (j < b.size());
}

FileList sorted(const FileList &list, FileSort by, bool ascending)
{
    std::vector<QString> kindOf;
    if (by == FileSort::Kind)
        for (const auto &e : list) kindOf.push_back(e.kindText());
    const auto compare = [&](int a, int b) {
        const auto &x = list[a], &y = list[b];
        int c = 0;
        switch (by) {
        case FileSort::Name: break;
        case FileSort::Modified: c = x.modified < y.modified ? -1 : y.modified < x.modified; break;
        case FileSort::Size: c = x.size < y.size ? -1 : y.size < x.size; break;
        case FileSort::Kind: c = kindOf[a].compare(kindOf[b]); break;
        }
        return c != 0 ? c : naturalCompare(x.name, y.name);
    };
    std::vector<int> order(list.size());
    std::iota(order.begin(), order.end(), 0);
    std::ranges::stable_sort(order, [&](int a, int b) { return ascending ? compare(a, b) < 0 : compare(a, b) > 0; });
    FileList out;
    out.reserve(list.size());
    for (const int i : order) out << list[i];
    return out;
}

namespace {

FileEntry entryOf(const QFileInfo &info)
{
    FileEntry e;
    e.path = info.filePath();
    e.name = FileOps::nameOf(e.path);
    e.isDir = info.isDir();
    e.size = e.isDir ? 0 : info.size();
    e.modified = info.lastModified();
    e.isLink = info.isSymLink();
    e.executable = !e.isDir && info.permissions().testAnyFlags(QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther);
    if (!e.isDir && e.name.endsWith(".desktop"_L1)) {
        const auto app = DesktopEntry::read(e.path);
        e.label = app.text(u"Name"_s);
        e.icon = app.value(u"Icon"_s);
    }
    return e;
}

} // namespace

FileList listFolder(const QString &path, bool hidden)
{
    static constexpr int kMost = 5000;
    FileList out;
    QDirIterator it(path, QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot);
    while (it.hasNext() && out.size() < kMost) {
        it.next();
        const QString name = it.fileName();
        if (!hidden && (name.startsWith(u'.') || name.endsWith(u'~'))) continue;
        out << entryOf(it.fileInfo());
    }
    return out;
}

std::optional<FileEntry> entryAt(const QString &path)
{
    if (!FileOps::exists(path)) return std::nullopt;
    return entryOf(QFileInfo(path));
}

QString formatSize(qint64 bytes)
{
    if (bytes < 1000) return QString::number(bytes) + u" bytes"_s;
    static constexpr std::array units{"KB", "MB", "GB", "TB"};
    double v = static_cast<double>(bytes) / 1000;
    std::size_t u = 0;
    for (; v >= 1000 && u + 1 < units.size(); ++u) v /= 1000;
    return QString::number(v, 'f', v < 10 ? 1 : 0) + u' ' + QLatin1String(units[u]);
}

QString formatDate(const QDateTime &d, const QDateTime &now)
{
    if (!d.isValid()) return u"--"_s;
    const QString time = d.toString(u"HH:mm"_s);
    if (d.date() == now.date()) return u"Today at "_s + time;
    if (d.date() == now.date().addDays(-1)) return u"Yesterday at "_s + time;
    return QLocale::c().toString(d, u"d MMM yyyy"_s) + u" at "_s + time;
}

} // namespace nexit
