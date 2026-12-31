import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';

import 'files_service.dart';
import 'files_state.dart';

/// Asks the person for files on behalf of programs, one question at a time.
class FileChooser extends ChangeNotifier {
  FileChooser(this.fileManager);

  final FilesService fileManager;
  final List<ChooserSession> _queue = [];

  /// Where each program was last; it lives as long as the shell.
  final Map<String, String> _last = {};
  bool _disposed = false;

  ChooserSession? get current => _queue.firstOrNull;

  /// Null when the person cancels, or [cancelled] comes first.
  Future<ChooserResult?> choose(ChooserRequest request, {Future<void>? cancelled}) async {
    if (_disposed) return null;
    final folder = [request.folder, _last[request.appId]].nonNulls.where((d) => d.startsWith('/') && Directory(d).existsSync()).firstOrNull;
    final s = ChooserSession(this, request, folder ?? fileManager.pathOf(request.kind == ChooserKind.openFile ? Place.home : Place.documents));
    _queue.add(s);
    fileManager.shell.setModal(this, true);
    notifyListeners();
    unawaited(cancelled?.then((_) => s.cancel()));
    final result = await s._done.future;
    if (result != null && request.appId.isNotEmpty) _last[request.appId] = s.folder;
    _queue.remove(s);
    if (!_disposed) {
      fileManager.shell.setModal(this, _queue.isNotEmpty);
      notifyListeners();
    }
    // The panel on the screen still uses it in this frame.
    Timer.run(s.dispose);
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _queue.toList()) {
      s.cancel();
    }
    super.dispose();
  }
}

/// One question: the folder shown, and what is chosen so far.
class ChooserSession extends ChangeNotifier {
  ChooserSession(this._chooser, this.request, String folder) : name = TextEditingController(text: request.name) {
    filter = request.filters.isEmpty ? null : request.filter.clamp(0, request.filters.length - 1);
    state = FilesWindowState(_Shown(this), folder, mode: FilesViewMode.list);
    state.addListener(notifyListeners);
    name
      ..selection = TextSelection(baseOffset: 0, extentOffset: FileOps.splitExt(request.name).$1.length)
      ..addListener(notifyListeners);
  }

  final FileChooser _chooser;
  final ChooserRequest request;

  /// Of the file to save.
  final TextEditingController name;
  late final FilesWindowState state;
  int? filter;
  late final Map<String, String> choices = {for (final c in request.choices) c.id: c.value};
  final Completer<ChooserResult?> _done = Completer();
  bool _asking = false;

  FilesService get fileManager => _chooser.fileManager;
  bool get wantsFolder => request.kind == ChooserKind.openFolder || request.kind == ChooserKind.saveFiles;
  bool get saving => request.kind == ChooserKind.saveFile;
  bool get multiple => request.multiple && !saving && request.kind != ChooserKind.saveFiles;

  /// The folder in front of the person.
  String get folder => state.mode == FilesViewMode.columns ? state.columns.last : state.path;

  String get title => request.title.isNotEmpty
      ? request.title
      : switch (request.kind) {
          ChooserKind.openFile => 'Open',
          ChooserKind.openFolder => 'Choose a Folder',
          ChooserKind.saveFile || ChooserKind.saveFiles => 'Save',
        };

  /// Programs mark the letter for the keyboard with `_`.
  String get acceptLabel => request.accept.isNotEmpty
      ? request.accept.replaceAllMapped(RegExp('_(.?)'), (m) => m[1]!)
      : switch (request.kind) {
          ChooserKind.openFile => 'Open',
          ChooserKind.openFolder => 'Choose',
          ChooserKind.saveFile || ChooserKind.saveFiles => 'Save',
        };

  bool get canAccept => switch (request.kind) {
        ChooserKind.openFile => state.selectedEntries.isNotEmpty,
        ChooserKind.saveFile => name.text.trim().isNotEmpty,
        _ => true,
      };

  bool _shows(FileEntry e) {
    if (e.isDir) return true;
    if (wantsFolder) return false;
    final f = filter;
    return f == null || request.filters[f].matches(e.name, (mime) => fileManager.apps.isOfType(e.path, mime));
  }

  void setFilter(int i) {
    filter = i;
    state.relist();
  }

  void setChoice(String id, String value) {
    choices[id] = value;
    notifyListeners();
  }

  void pick(FileEntry e, {int? column, bool toggle = false, bool range = false}) {
    column != null ? state.columnSelect(column, e) : state.click(e, toggle: multiple && toggle, range: multiple && range);
    if (saving && !e.isDir) name.text = e.name;
  }

  /// Double click, or Return on a selected folder.
  void open(FileEntry e) {
    if (e.isDir) {
      state.go(e.path);
    } else {
      accept();
    }
  }

  /// Return: into a folder first, unless a folder is what is wanted.
  void enter() {
    final sel = state.selectedEntries;
    if (!wantsFolder && sel.length == 1 && sel.single.isDir && state.mode != FilesViewMode.columns) {
      state.go(sel.single.path);
    } else if (canAccept) {
      accept();
    }
  }

  Future<void> accept() async {
    if (_asking || _done.isCompleted || !canAccept) return;
    final sel = state.selectedEntries;
    switch (request.kind) {
      case ChooserKind.openFile:
        final files = [for (final e in sel) if (!e.isDir) e.path];
        files.isEmpty ? state.go(sel.first.path) : _finish(files);
      case ChooserKind.openFolder:
        final dirs = [for (final e in sel) if (e.isDir) e.path];
        _finish(dirs.isEmpty ? [folder] : dirs);
      case ChooserKind.saveFiles:
        final dir = sel.where((e) => e.isDir).firstOrNull?.path ?? folder;
        final taken = <String>{};
        _finish([
          for (final n in request.names)
            // Two of one name in the request must not meet in one file.
            _free(dir, n, taken),
        ]);
      case ChooserKind.saveFile:
        await _save();
    }
  }

  static String _free(String dir, String name, Set<String> taken) {
    final (stem, ext) = FileOps.splitExt(name);
    var free = FileOps.uniqueName(dir, name);
    for (var n = 2; !taken.add(free); n++) {
      free = FileOps.uniqueName(dir, '$stem $n$ext');
    }
    return FileOps.join(dir, free);
  }

  Future<void> _save() async {
    final file = name.text.trim();
    _asking = true;
    try {
      if (FileOps.validateName(file) case final wrong?) return await fileManager.alert('This name can’t be used.', wrong);
      final path = FileOps.join(folder, file);
      switch (FileSystemEntity.typeSync(path)) {
        case FileSystemEntityType.notFound:
          break;
        case FileSystemEntityType.directory:
          return state.go(path);
        default:
          final (b, _) = await fileManager.ask(FilesDialog(
            title: '“$file” already exists. Do you want to replace it?',
            message: 'Replacing it will overwrite its current contents.',
            buttons: const ['Cancel', 'Replace'],
            cancelButton: 0,
            defaultButton: 0,
          ));
          if (b != 1) return;
      }
      _finish([path]);
    } finally {
      _asking = false;
    }
  }

  Future<void> newFolder() async {
    try {
      final path = await fileManager.ops.newFolder(folder);
      await state.reload();
      if (!_done.isCompleted) state.selectPaths([path], rename: true);
    } on FileOpException catch (e) {
      await fileManager.alert('The operation can’t be completed.', e.message);
    }
  }

  Future<bool> rename(FileEntry e, String to) async {
    final ok = await fileManager.rename(e, to);
    if (ok && !_done.isCompleted) {
      state.endRename();
      await state.reload();
      if (!_done.isCompleted) state.selectPaths([FileOps.join(FileOps.dirOf(e.path), to.trim().isEmpty ? e.name : to.trim())]);
    }
    return ok;
  }

  void _finish(List<String> paths) {
    if (!_done.isCompleted) _done.complete(ChooserResult(paths, filter: filter, choices: {...choices}));
  }

  void cancel() {
    if (!_done.isCompleted) _done.complete(null);
  }

  @override
  void dispose() {
    state.dispose();
    name.dispose();
    super.dispose();
  }
}

/// The files of the computer, without those the program does not want.
class _Shown extends FileProvider {
  _Shown(this._session);

  final ChooserSession _session;
  FileProvider get _all => _session.fileManager.files;

  @override
  Future<List<FileEntry>> list(String path, {bool hidden = false}) async => [...(await _all.list(path, hidden: hidden)).where(_session._shows)];
  @override
  String pathOf(Place place) => _all.pathOf(place);
  @override
  List<Volume> volumes() => _all.volumes();
  @override
  Future<FileEntry?> stat(String path) => _all.stat(path);
  @override
  String parentOf(String path) => _all.parentOf(path);
  @override
  String nameOf(String path) => _all.nameOf(path);
  @override
  Stream<void> watch(String path) => _all.watch(path);
}
