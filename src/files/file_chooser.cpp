#include "file_chooser.h"

#include "files_service.h"

#include <algorithm>

namespace nexit {

using namespace Qt::StringLiterals;

bool FileFilter::matches(const QString &fileName) const
{
    return std::ranges::any_of(globs, [&](const QString &glob) {
        const auto e = QRegularExpression::fromWildcard(glob, Qt::CaseInsensitive, QRegularExpression::NonPathWildcardConversion);
        return e.isValid() ? e.match(fileName).hasMatch() : glob.compare(fileName, Qt::CaseInsensitive) == 0;
    });
}

// ── one question ────────────────────────────────────────────────────────────

ChooserSession::ChooserSession(FilesService &service, ChooserRequest request, const QString &folder, const FilesWindow::Look &look)
    : m_service(service), m_request(std::move(request)), m_files(service.places(), folder, look), m_name(m_request.name),
      m_filter(m_request.filters.isEmpty() ? -1 : std::clamp<int>(m_request.filter, 0, static_cast<int>(m_request.filters.size()) - 1))
{
    QQmlEngine::setObjectOwnership(&m_files, QQmlEngine::CppOwnership);
    for (const auto &c : m_request.choices) m_values[c.id] = c.value;
    m_files.choose([this](const FileEntry &e) { return shows(e); }, m_request.multiple && !saving() && m_request.kind != ChooserRequest::SaveFiles);
    connect(&m_files, &FilesWindow::changed, this, &ChooserSession::changed);
    connect(&m_files, &FilesWindow::clicked, this, [this](const QString &path) {
        if (!saving() || FileOps::isFolder(path) || QFileInfo(path).isDir()) return;
        m_name = FileOps::nameOf(path);
        emit changed();
    });
}

QString ChooserSession::title() const
{
    if (!m_request.title.isEmpty()) return m_request.title;
    return m_request.kind == ChooserRequest::OpenFile ? u"Open"_s : m_request.kind == ChooserRequest::OpenFolder ? u"Choose a Folder"_s : u"Save"_s;
}

int ChooserSession::stemLength() const { return static_cast<int>(FileOps::splitExtension(m_request.name).first.size()); }

QString ChooserSession::acceptLabel() const
{
    // Programs mark the letter for the keyboard with `_`.
    static const QRegularExpression mark(u"_(.?)"_s);
    if (!m_request.accept.isEmpty()) return QString(m_request.accept).replace(mark, u"\\1"_s);
    return m_request.kind == ChooserRequest::OpenFile ? u"Open"_s : m_request.kind == ChooserRequest::OpenFolder ? u"Choose"_s : u"Save"_s;
}

bool ChooserSession::canAccept() const
{
    if (m_request.kind == ChooserRequest::OpenFile) return !m_files.selected().isEmpty();
    return !saving() || !m_name.trimmed().isEmpty();
}

QStringList ChooserSession::filters() const
{
    QStringList out;
    for (const auto &f : m_request.filters) out << f.name;
    return out;
}

bool ChooserSession::shows(const FileEntry &e)
{
    if (e.isDir) return true;
    if (wantsFolder()) return false;
    if (m_filter < 0) return true;
    if (const auto known = m_fits.constFind(e.name); known != m_fits.cend()) return *known;
    const auto &f = m_request.filters[m_filter];
    bool fits = f.matches(e.name);
    if (!fits && !f.types.isEmpty()) {
        const auto type = m_types.mimeTypeForFile(e.name, QMimeDatabase::MatchExtension);
        fits = std::ranges::any_of(f.types, [&](const QString &t) { return t.endsWith("/*"_L1) ? type.name().startsWith(t.chopped(1)) : type.inherits(t); });
    }
    return m_fits[e.name] = fits;
}

void ChooserSession::setFilter(int i)
{
    if (i == m_filter || i < 0 || i >= m_request.filters.size()) return;
    m_filter = i;
    m_fits.clear();
    m_files.refilter();
}

QVariantList ChooserSession::choices() const
{
    QVariantList out;
    for (const auto &c : m_request.choices) {
        QVariantList options;
        for (const auto &[id, label] : c.options) options << QVariantMap{{u"id"_s, id}, {u"label"_s, label}};
        out << QVariantMap{{u"id"_s, c.id}, {u"label"_s, c.label}, {u"options"_s, options}, {u"value"_s, m_values.value(c.id)}};
    }
    return out;
}

QVariantList ChooserSession::ways() const
{
    QVariantList out;
    for (const auto &c : m_files.crumbs()) out.prepend(c);
    return out;
}

void ChooserSession::setChoice(const QString &id, const QString &value)
{
    m_values[id] = value;
    emit changed();
}

void ChooserSession::open(const FileEntry &e)
{
    if (e.isDir) m_files.go(e.path);
    else accept();
}

void ChooserSession::enter()
{
    const auto items = m_files.selected();
    if (!wantsFolder() && items.size() == 1 && items.first().isDir && m_files.view() != FilesWindow::Columns) m_files.go(items.first().path);
    else accept();
}

void ChooserSession::accept()
{
    if (m_asking || m_finished || !canAccept()) return;
    const auto items = m_files.selected();
    QStringList files, folders;
    for (const auto &e : items) (e.isDir ? folders : files) << e.path;
    switch (m_request.kind) {
    case ChooserRequest::OpenFile:
        if (files.isEmpty()) m_files.go(folders.first());
        else finish(files);
        break;
    case ChooserRequest::OpenFolder:
        finish(folders.isEmpty() ? QStringList{m_files.folder()} : m_request.multiple ? folders : folders.first(1));
        break;
    case ChooserRequest::SaveFiles: {
        const QString dir = folders.isEmpty() ? m_files.folder() : folders.first();
        QStringList out;
        for (const auto &name : m_request.names) {
            // Two of one name in the request must not meet in one file.
            const auto [stem, extension] = FileOps::splitExtension(name);
            QString path = FileOps::join(dir, FileOps::uniqueName(dir, name));
            for (int n = 2; out.contains(path); ++n) path = FileOps::join(dir, FileOps::uniqueName(dir, u"%1 %2%3"_s.arg(stem).arg(n).arg(extension)));
            out << path;
        }
        finish(out);
        break;
    }
    case ChooserRequest::SaveFile: save().detach(); break;
    }
}

Task<> ChooserSession::save()
{
    const QString file = m_name.trimmed(), path = FileOps::join(m_files.folder(), file);
    if (const QString wrong = FileOps::nameProblem(file); !wrong.isEmpty()) {
        m_service.alert(u"This name can’t be used."_s, wrong);
        co_return;
    }
    if (QFileInfo(path).isDir()) {
        m_files.go(path);
        co_return;
    }
    if (FileOps::exists(path)) {
        const QPointer<ChooserSession> self(this);
        m_asking = true;
        const auto [button, all] = co_await m_service.ask({
            .title = u"“%1” already exists. Do you want to replace it?"_s.arg(file),
            .message = u"Replacing it will overwrite its current contents."_s,
            .buttons = {u"Cancel"_s, u"Replace"_s},
        });
        if (!self) co_return; // the program took it back
        m_asking = false;
        if (button != 1) co_return;
    }
    finish(QStringList{path});
}

void ChooserSession::newFolder()
{
    try {
        const QString path = m_service.ops().newFolder(m_files.folder());
        m_files.reload();
        m_files.select({path}, true);
    } catch (const FileError &e) {
        m_service.alert(u"The operation can’t be completed."_s, e.message);
    }
}

void ChooserSession::finish(const QStringList &paths) { finish(ChooserResult{paths, m_filter, m_values}); }

void ChooserSession::finish(std::optional<ChooserResult> result)
{
    if (std::exchange(m_finished, true)) return;
    const auto answer = m_answer;
    emit finished(); // the next one is in front now
    answer.give(std::move(result));
}

bool ChooserSession::handleKey(const QKeyEvent &event)
{
    if (event.type() != QEvent::KeyPress) return false;
    if (FilesService::typing()) return false; // the fields have keys of their own
    const int key = event.key();
    const auto mods = event.modifiers();
    const bool down = !event.isAutoRepeat(), shift = mods & Qt::ShiftModifier, alt = mods & Qt::AltModifier;
    const int dx = key == Qt::Key_Right ? 1 : key == Qt::Key_Left ? -1 : 0, dy = key == Qt::Key_Down ? 1 : key == Qt::Key_Up ? -1 : 0;
    if (mods & (Qt::ControlModifier | Qt::MetaModifier)) {
        if (!down) return true;
        switch (key) {
        case Qt::Key_N: if (shift && makesFolders()) newFolder(); break;
        case Qt::Key_Period:
        case Qt::Key_Greater:
        case Qt::Key_Colon: if (shift) m_files.toggleHidden(); break;
        case Qt::Key_A: if (m_files.manyAtOnce()) m_files.selectAll(); break;
        case Qt::Key_1: m_files.setView(FilesWindow::Icons); break;
        case Qt::Key_2: m_files.setView(FilesWindow::List); break;
        case Qt::Key_3: m_files.setView(FilesWindow::Columns); break;
        case Qt::Key_BracketLeft: m_files.goBack(); break;
        case Qt::Key_BracketRight: m_files.goForward(); break;
        case Qt::Key_Up: m_files.goUp(); break;
        case Qt::Key_Down: enter(); break;
        default: break;
        }
    } else if (alt) {
        if (down && dy < 0) m_files.goUp();
        else if (down && dx < 0) m_files.goBack();
        else if (down && dx > 0) m_files.goForward();
    } else if (key == Qt::Key_Escape) {
        if (down) cancel();
    } else if (key == Qt::Key_Return || key == Qt::Key_Enter) {
        if (down) enter();
    } else if (key == Qt::Key_Tab && saving()) {
        return false; // to the name
    } else if (dx || dy) {
        m_files.arrow(dx, dy);
    } else if (const QString text = event.text(); !text.trimmed().isEmpty()) {
        const auto &list = m_files.entries()->entries();
        const auto e = std::ranges::find_if(list, [&](const FileEntry &e) { return e.displayName().startsWith(text, Qt::CaseInsensitive); });
        if (e != list.end()) m_files.select({e->path});
    }
    return true; // the windows below get nothing
}

// ── all of them ─────────────────────────────────────────────────────────────

FileChooser::~FileChooser()
{
    while (auto *s = current()) s->cancel();
}

ChooserSession *FileChooser::choose(const ChooserRequest &request, const FilesWindow::Look &look)
{
    QString folder = m_service.places().pathOf(request.kind == ChooserRequest::OpenFile ? Place::Home : Place::Documents);
    for (const auto &d : {m_last.value(request.appId), request.folder})
        if (d.startsWith(u'/') && QFileInfo(d).isDir()) folder = d;
    auto *session = m_queue.emplace_back(std::make_unique<ChooserSession>(m_service, request, folder, look)).get();
    QQmlEngine::setObjectOwnership(session, QQmlEngine::CppOwnership);
    connect(session, &ChooserSession::finished, this, [this, session] { end(session); });
    if (m_queue.size() == 1) emit currentChanged();
    return session;
}

void FileChooser::end(ChooserSession *session)
{
    const auto it = std::ranges::find(m_queue, session, &std::unique_ptr<ChooserSession>::get);
    if (it == m_queue.end()) return;
    if (!session->request().appId.isEmpty()) m_last[session->request().appId] = session->files()->folder();
    const bool first = it == m_queue.begin();
    it->release()->deleteLater(); // the panel still uses it
    m_queue.erase(it);
    if (first) emit currentChanged();
}

} // namespace nexit
