import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_pod/klara_pod.dart';

import 'app_grid.dart';
import 'session/settings_view.dart';

/// What [matchRank] says when there is no match.
const noMatch = 9;

const _separators = {0x20, 0x09, 0x2D, 0x5F, 0x2E}; // space, tab, - _ .

/// How well [name] matches [query], both in lower case: 0 it starts with it,
/// 1 one of its words does, 2 it is somewhere inside, or all its words are.
int matchRank(String name, String query) {
  final first = name.indexOf(query);
  if (first == 0) return 0;
  for (var i = first; i > 0; i = name.indexOf(query, i + 1)) {
    if (_separators.contains(name.codeUnitAt(i - 1))) return 1;
  }
  if (first > 0) return 2;
  if (!query.contains(' ')) return noMatch;
  return query.split(' ').every(name.contains) ? 2 : noMatch;
}

/// The best [limit] of [items], those of equal rank in the order given.
List<T> _best<T>(Iterable<T> items, int limit, int Function(T) rank) {
  final by = List.generate(noMatch, (_) => <T>[]);
  for (final i in items) {
    final r = rank(i);
    if (r < noMatch && by[r].length < limit) by[r].add(i);
  }
  return by.expand((l) => l).take(limit).toList();
}

/// A page of Klara Settings, or something on it.
@immutable
class FoundSetting {
  const FoundSetting(this.page, this.label, [this.keywords = '']);

  final String page;
  final String label;
  final String keywords;

  String get pageName => page == 'account' ? 'My Account' : settingsPages[page] ?? AppletSettings.pages[page] ?? '';
}

/// What is on the pages. The pages themselves are added by their names.
const _onPages = [
  FoundSetting('account', 'My Account', 'user profile'),
  FoundSetting('account', 'Change password'),
  FoundSetting('account', 'Account picture', 'avatar photo'),
  FoundSetting('people', 'Add account', 'new user'),
  FoundSetting('lock', 'Lock the screen when inactive', 'timeout idle'),
  FoundSetting('lock', 'Reopen windows when logging back in', 'session restore'),
  FoundSetting('startup', 'Programs that start when you log in', 'autostart'),
  FoundSetting('wallpaper', 'Desktop background', 'picture image'),
  FoundSetting('files', 'Show hidden files'),
  FoundSetting('files', 'View of new windows', 'icons list columns gallery'),
  FoundSetting('wifi', 'Network', 'internet wireless wifi'),
  FoundSetting('vpn', 'Add a VPN', 'wireguard openvpn tunnel private network company'),
  FoundSetting('bluetooth', 'Bluetooth devices', 'headphones pair'),
  FoundSetting('sound', 'Volume', 'audio speakers'),
  FoundSetting('sound', 'Microphone', 'audio input'),
  FoundSetting('displays', 'Resolution', 'screen monitor'),
  FoundSetting('displays', 'Scale', 'screen monitor dpi zoom size'),
  FoundSetting('displays', 'Refresh rate', 'screen monitor hz'),
  FoundSetting('displays', 'Rotation', 'screen monitor'),
  FoundSetting('displays', 'Mirror displays', 'screen monitor'),
  FoundSetting('displays', 'Main display', 'screen monitor primary'),
  FoundSetting('displays', 'Night Light', 'warm blue colour temperature evening screen'),
  FoundSetting('keyboard', 'Input sources', 'language layout'),
  FoundSetting('keyboard', 'Key repeat', 'rate delay'),
  FoundSetting('keyboard', 'Caps Lock key'),
  FoundSetting('keyboard', 'Swap Alt and Super'),
  FoundSetting('pointer', 'Pointer speed', 'mouse cursor'),
  FoundSetting('datetime', 'Time zone', 'clock'),
  FoundSetting('datetime', 'First day of the week', 'calendar clock'),
  FoundSetting('datetime', 'Language of dates', 'calendar clock'),
  FoundSetting('datetime', 'Week numbers in the calendar', 'clock'),
  FoundSetting('menubar', 'Dark mode', 'appearance theme light'),
  FoundSetting('menubar', 'Reduce transparency', 'appearance glass'),
  FoundSetting('menubar', 'Battery percentage', 'power'),
];

final List<FoundSetting> searchSettings = [
  for (final e in {...settingsPages, ...AppletSettings.pages}.entries) FoundSetting(e.key, e.value),
  ..._onPages,
];

/// A file or folder known by its name.
@immutable
class FoundFile {
  FoundFile(this.path, this.name, {required this.isDir}) : _lower = name.toLowerCase();

  final String path;
  final String name;
  final bool isDir;
  final String _lower;
}

/// The names of the files below a folder, read in another isolate so that the
/// desktop keeps drawing.
class FileIndex extends ChangeNotifier {
  FileIndex(this.root, {this.crawl = _crawlAside, this.maxAge = const Duration(minutes: 1)});

  final String root;
  final Future<List<FoundFile>> Function(String root) crawl;
  final Duration maxAge;

  static const maxFiles = 100000;
  static const _skipped = {'node_modules', '__pycache__'};

  List<FoundFile>? _files;
  DateTime? _at;
  bool _reading = false;
  bool _gone = false;

  /// Nothing is known yet.
  bool get loading => _reading && _files == null;

  /// Reads the names anew if they are old; until then the old ones serve.
  Future<void> refresh() async {
    final at = _at;
    if (_reading || (at != null && DateTime.now().difference(at) < maxAge)) return;
    _reading = true;
    try {
      _files = await crawl(root);
    } catch (e) {
      debugPrint('[Search] $root: $e');
    }
    _reading = false;
    _at = DateTime.now();
    if (!_gone) notifyListeners();
  }

  List<FoundFile> search(String query, {int limit = 12}) => _best(_files ?? const [], limit, (f) => matchRank(f._lower, query));

  /// Static: the closure may not take the index along.
  static Future<List<FoundFile>> _crawlAside(String root) => Isolate.run(() => read(root));

  /// Folder by folder from the top, so what is near comes first and the limit
  /// cuts off what is deep. Links are not followed.
  static List<FoundFile> read(String root, {int limit = maxFiles}) {
    final out = <FoundFile>[];
    var level = [root];
    while (level.isNotEmpty) {
      final next = <String>[];
      for (final dir in level) {
        final List<FileSystemEntity> list;
        try {
          list = Directory(dir).listSync(followLinks: false);
        } on FileSystemException {
          continue; // not ours to read
        }
        final here = [
          for (final e in list) FoundFile(e.path, e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1), isDir: e is Directory),
        ]..sort((a, b) => a._lower.compareTo(b._lower));
        for (final f in here) {
          if (f.name.startsWith('.') || f.name.endsWith('~') || _skipped.contains(f.name)) continue;
          if (out.length >= limit) return out;
          out.add(f);
          if (f.isDir) next.add(f.path);
        }
      }
      level = next;
    }
    return out;
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

typedef SearchResults = ({List<AppGridItem> apps, List<FoundSetting> settings, List<FoundFile> files});

/// Finds apps, settings and files, and opens them.
class Search extends ChangeNotifier {
  Search({required this.shell, required this.pods, required this.files, required this.onSetting, required this.onFile}) {
    files.addListener(notifyListeners);
  }

  final ShellController shell;
  final PodService pods;
  final FileIndex files;
  final ValueChanged<String> onSetting;

  /// Opens a file, or shows it in its folder.
  final void Function(FoundFile file, bool reveal) onFile;

  bool _open = false;
  bool get isOpen => _open;

  void open() {
    if (_open) return;
    _open = true;
    shell
      ..setAppGrid(false)
      ..dismissSpread()
      ..setModal(this, true);
    unawaited(files.refresh());
    notifyListeners();
  }

  void close() {
    if (!_open) return;
    _open = false;
    shell.setModal(this, false);
    notifyListeners();
  }

  SearchResults find(String query) {
    final q = query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return (apps: const [], settings: const [], files: const []);
    return (
      apps: appGridSearch(appGridIndex(shell, pods), q).where((i) => i.installing == null).take(5).toList(),
      settings: _best(searchSettings, 4, (s) {
        final r = matchRank(s.label.toLowerCase(), q);
        return r < noMatch ? r : (matchRank('${s.label} ${s.pageName} ${s.keywords}'.toLowerCase(), q) < noMatch ? 3 : noMatch);
      }),
      files: files.search(q),
    );
  }

  /// [item] is one of what [find] gave.
  void choose(Object item, {bool reveal = false}) {
    close();
    switch (item) {
      case AppGridItem():
        launchAppGridItem(shell, pods, item);
      case FoundSetting():
        onSetting(item.page);
      case FoundFile():
        onFile(item, reveal);
    }
  }

  @override
  void dispose() {
    files
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}
