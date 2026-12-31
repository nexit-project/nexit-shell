import 'dart:io';

import 'package:flutter/foundation.dart';

import 'desktop_apps.dart';

/// Something that starts at login.
@immutable
class AutostartEntry {
  const AutostartEntry(this.app, {required this.enabled, required this.added});

  final DesktopApp app;
  final bool enabled;

  /// By this person, who may remove it; else it comes with the system and can
  /// only be switched off.
  final bool added;
}

/// The programs that start at login, by the freedesktop.org rules: `.desktop`
/// files in `~/.config/autostart` and `/etc/xdg/autostart`. A file of the
/// person hides that of the system with the same name.
class Autostart extends ChangeNotifier {
  Autostart(this.apps) {
    reload();
  }

  final DesktopApps apps;
  List<AutostartEntry> _entries = const [];

  /// Those for this desktop, by name.
  List<AutostartEntry> get entries => _entries;

  String? _env(String k) => (apps.environment[k] ?? '').isEmpty ? null : apps.environment[k];

  String get _mine => '${_env('XDG_CONFIG_HOME') ?? '${_env('HOME') ?? ''}/.config'}/autostart';
  List<String> get _systems => [for (final d in (_env('XDG_CONFIG_DIRS') ?? '/etc/xdg').split(':')) if (d.isNotEmpty) '$d/autostart'];

  static final _off = RegExp(r'^\s*(Hidden\s*=\s*true|X-GNOME-Autostart-enabled\s*=\s*false)\s*$', multiLine: true);
  static final _switch = RegExp(r'^\s*(Hidden|X-GNOME-Autostart-enabled)\s*=.*(\n|$)', multiLine: true);

  void reload() {
    final texts = <String, List<(String path, String text)>>{}; // file name → person's first
    for (final dir in [_mine, ..._systems]) {
      try {
        for (final f in Directory(dir).listSync().whereType<File>()) {
          final name = f.uri.pathSegments.last;
          if (name.endsWith('.desktop')) (texts[name] ??= []).add((f.path, f.readAsStringSync()));
        }
      } on FileSystemException {
        // there is none
      }
    }
    _entries = [
      for (final MapEntry(key: name, value: files) in texts.entries)
        // One that only says "Hidden" has its name in the one it hides.
        if (files.map((f) => parseDesktopEntry(name, f.$1, f.$2.replaceAll(_switch, ''), locales: apps.locales)).nonNulls.firstOrNull case final app? when apps.runsHere(app))
          AutostartEntry(app, enabled: !_off.hasMatch(files.first.$2), added: files.length == 1 && files.first.$1.startsWith('$_mine/')),
    ]..sort((a, b) => a.app.name.toLowerCase().compareTo(b.app.name.toLowerCase()));
    notifyListeners();
  }

  void add(DesktopApp app) => _write(app.id, File(app.path).readAsStringSync(), on: true);

  void remove(AutostartEntry e) {
    final f = File('$_mine/${e.app.id}');
    if (f.existsSync()) f.deleteSync();
    reload();
  }

  void setEnabled(AutostartEntry e, bool on) => _write(e.app.id, File(e.app.path).readAsStringSync(), on: on);

  void _write(String name, String text, {required bool on}) {
    var out = text.replaceAll(_switch, '');
    if (!on) out = out.replaceFirst('[Desktop Entry]', '[Desktop Entry]\nHidden=true');
    File('$_mine/$name')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(out);
    reload();
  }

  /// Starts them. [terminal] is the argv prefix for those that need one.
  Future<void> start({List<String> terminal = const []}) async {
    for (final e in _entries.where((e) => e.enabled)) {
      final argv = expandExec(e.app, const []).first;
      if (argv.isEmpty) continue;
      final exec = e.app.terminal ? [...terminal, ...argv] : argv;
      final dir = [e.app.workingDir, _env('HOME')].nonNulls.where((d) => d.isNotEmpty && Directory(d).existsSync()).firstOrNull;
      try {
        await Process.start(exec.first, exec.sublist(1), mode: ProcessStartMode.inheritStdio, workingDirectory: dir);
      } on ProcessException catch (x) {
        debugPrint('[Autostart] ${e.app.name}: ${x.message}');
      }
    }
  }
}
