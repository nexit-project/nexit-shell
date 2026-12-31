import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'files_state.dart';

/// How new Klara Files windows look (`~/.config/klara/files.json`).
class FilesPrefs extends ChangeNotifier {
  /// Without a [file] nothing is remembered.
  FilesPrefs([this._file]) {
    final f = _file;
    if (f == null) return;
    try {
      final m = jsonDecode(f.readAsStringSync()) as Map;
      _view = FilesViewMode.values.asNameMap()[m['view']] ?? _view;
      _sort = FileSort.values.asNameMap()[m['sort']] ?? _sort;
      _showHidden = m['show_hidden'] == true;
    } catch (_) {
      // None yet, or damaged: the defaults.
    }
  }

  static File defaultFile() {
    final env = Platform.environment;
    final config = env['XDG_CONFIG_HOME'] ?? '';
    return File('${config.isNotEmpty ? config : '${env['HOME']}/.config'}/klara/files.json');
  }

  final File? _file;
  FilesViewMode _view = FilesViewMode.icons;
  FileSort _sort = FileSort.name;
  bool _showHidden = false;

  FilesViewMode get view => _view;
  FileSort get sort => _sort;
  bool get showHidden => _showHidden;

  void set({FilesViewMode? view, FileSort? sort, bool? showHidden}) {
    _view = view ?? _view;
    _sort = sort ?? _sort;
    _showHidden = showHidden ?? _showHidden;
    notifyListeners();
    final f = _file;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      File('${f.path}.new')
        ..writeAsStringSync(jsonEncode({'view': _view.name, 'sort': _sort.name, 'show_hidden': _showHidden}))
        ..renameSync(f.path);
    } on FileSystemException catch (e) {
      debugPrint('[Files] ${e.message}');
    }
  }
}
