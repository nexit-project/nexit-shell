import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'bus_object.dart';

const _patience = Duration(seconds: 5);

/// An entry of a program's menu (`com.canonical.dbusmenu`).
@immutable
class MenuNode {
  const MenuNode({required this.id, this.label = '', this.enabled = true, this.separator = false, this.checked, this.submenu = false, this.shortcut, this.children = const []});

  final int id;
  final String label;
  final bool enabled;
  final bool separator;

  /// Null: not something that can be on or off.
  final bool? checked;
  final bool submenu;

  /// As the Pane shows it, e.g. `Ctrl+Shift+S`.
  final String? shortcut;

  /// Only the visible ones.
  final List<MenuNode> children;

  /// Reads `(ia{sv}av)`; null for hidden entries and for nonsense.
  static MenuNode? parse(DBusValue v, [int depth = 0]) {
    if (v is DBusVariant) return parse(v.value, depth);
    if (v is! DBusStruct || v.signature.value != '(ia{sv}av)' || depth > 8) return null;
    final p = v.children[1].asStringVariantDict();
    if (p['visible'].boolean == false) return null;
    final toggle = p['toggle-type'].string ?? '';
    final keys = switch (p['shortcut']) { final DBusArray a when a.signature.value == 'aas' && a.children.isNotEmpty => a.children.first.asStringArray().toList(), _ => const <String>[] };
    return MenuNode(
      id: v.children[0].asInt32(),
      label: plainLabel(p['label'].string ?? ''),
      enabled: p['enabled'].boolean ?? true,
      separator: p['type'].string == 'separator',
      checked: toggle.isEmpty ? null : p['toggle-state'].integer == 1,
      submenu: p['children-display'].string == 'submenu',
      shortcut: keys.isEmpty ? null : shortcutText(keys.sublist(0, keys.length - 1), keys.last),
      children: [for (final c in v.children[2].asArray()) ?parse(c, depth + 1)],
    );
  }

  /// Without the marks of access keys: `_File` → `File`, `__` → `_`.
  static String plainLabel(String s) => s.replaceAllMapped(RegExp('_(_?)'), (m) => m[1]!);
}

/// A shortcut in the words that the menus of Klara use.
String shortcutText(Iterable<String> modifiers, String key) {
  final m = {for (final x in modifiers) x.toLowerCase()};
  bool any(List<String> names) => names.any(m.contains);
  const keys = {
    'return': 'Enter', 'kp_enter': 'Enter', 'escape': 'Esc', 'kp_delete': 'Delete', 'space': 'Space', //
    'page_up': 'PgUp', 'page_down': 'PgDn', 'prior': 'PgUp', 'next': 'PgDn', //
    'plus': '+', 'minus': '-', 'equal': '=', 'comma': ',', 'period': '.', 'slash': '/', 'backslash': r'\', 'semicolon': ';', 'question': '?', //
    'bracketleft': '[', 'bracketright': ']', 'kp_add': '+', 'kp_subtract': '-', 'asterisk': '*', 'underscore': '_', 'grave': '`', 'apostrophe': "'",
  };
  return [
    if (any(['control', 'ctrl', 'primary', 'ctl'])) 'Ctrl',
    if (any(['alt', 'mod1'])) 'Alt',
    if (any(['shift', 'shft'])) 'Shift',
    if (any(['super', 'meta', 'mod4'])) 'Super',
    keys[key.toLowerCase()] ?? (key.length < 2 ? key.toUpperCase() : '${key[0].toUpperCase()}${key.substring(1)}'),
  ].join('+');
}

/// A menu in another program (`com.canonical.dbusmenu`).
class DbusMenu extends ChangeNotifier {
  DbusMenu(this._client, this.owner, this.path);

  static const interface = 'com.canonical.dbusmenu';

  final DBusClient _client;
  final String owner;
  final DBusObjectPath path;
  StreamSubscription<DBusSignal>? _signals;
  Timer? _soon;
  MenuNode? _root;
  bool _disposed = false;

  /// As last read; null before.
  MenuNode? get root => _root;

  /// Reads it now and after each change, until [unwatch].
  Future<void> watch() {
    _signals ??= DBusSignalStream(_client, sender: owner, path: path, interface: interface).listen((_) {
      // They come in bunches.
      _soon ??= Timer(const Duration(milliseconds: 20), () {
        _soon = null;
        read();
      });
    }, onError: (Object _) {});
    return read();
  }

  void unwatch() {
    _soon?.cancel();
    _soon = null;
    endSignals(_signals);
    _signals = null;
  }

  Future<void> read() => _quietly('GetLayout', [const DBusInt32(0), const DBusInt32(-1), DBusArray.string(const [])], then: (r) {
        _root = MenuNode.parse(r[1]);
        notifyListeners();
      });

  /// Programs fill some menus only when they are about to show.
  Future<void> aboutToShow(int id) async {
    await _quietly('AboutToShow', [DBusInt32(id)]); // optional
    await read();
  }

  Future<void> event(int id, String what) =>
      _quietly('Event', [DBusInt32(id), DBusString(what), const DBusVariant(DBusInt32(0)), DBusUint32(DateTime.now().millisecondsSinceEpoch ~/ 1000)],
          reply: false); // some never answer

  Future<void> click(int id) => event(id, 'clicked');

  Future<void> _quietly(String method, List<DBusValue> args, {void Function(List<DBusValue> result)? then, bool reply = true}) async {
    if (_disposed) return;
    try {
      final r = await _client.callMethod(destination: owner, path: path, interface: interface, name: method, values: args, noReplyExpected: !reply).timeout(_patience);
      if (!_disposed) then?.call(r.returnValues);
    } catch (e) {
      debugPrint('[Menu] $owner $method: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unwatch();
    super.dispose();
  }
}
