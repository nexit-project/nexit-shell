import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:klara_core/klara_core.dart';

/// Remembers which apps are kept in the Dock, and their order.
class DockPins {
  DockPins({Directory? stateDir}) : _file = File('${(stateDir ?? _defaultDir()).path}/dock.json');

  final File _file;
  ShellController? _shell;
  List<String> _saved = const [];
  Timer? _timer;

  static Directory _defaultDir() {
    final env = Platform.environment;
    final state = env['XDG_STATE_HOME'] ?? '';
    return Directory('${state.isNotEmpty ? state : '${env['HOME']}/.local/state'}/klara');
  }

  /// Null if the person never changed the Dock (or the file is damaged).
  List<String>? load() {
    try {
      final j = jsonDecode(_file.readAsStringSync());
      final pins = j is Map ? j['pinned'] : null;
      if (pins is! List) return null;
      final ids = pins.whereType<String>().map((id) => id == oldFilesAppId ? filesAppId : id).toSet();
      return [if (!ids.contains(filesAppId)) filesAppId, ...ids];
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// Saves every change from now on.
  void follow(ShellController shell) {
    _shell = shell;
    _saved = shell.pinnedAppIds;
    shell.addListener(_changed);
  }

  void _changed() {
    if (listEquals(_shell!.pinnedAppIds, _saved)) return;
    // A drag moves an icon many times.
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), _save);
  }

  void _save() {
    _timer?.cancel();
    final pins = _shell?.pinnedAppIds;
    if (pins == null || listEquals(pins, _saved)) return;
    try {
      _file.parent.createSync(recursive: true);
      File('${_file.path}.new')
        ..writeAsStringSync(jsonEncode({'pinned': pins}))
        ..renameSync(_file.path);
      _saved = pins;
    } on FileSystemException catch (e) {
      debugPrint('[Dock] $e');
    }
  }

  void dispose() {
    _save();
    _shell?.removeListener(_changed);
  }
}
