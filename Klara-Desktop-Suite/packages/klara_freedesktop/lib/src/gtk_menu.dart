import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:klara_core/klara_core.dart';

import 'bus_object.dart';
import 'dbus_menu.dart';

const _patience = Duration(seconds: 5);

typedef _Item = Map<String, DBusValue>;

/// The actions of one object (`org.gtk.Actions`): what menu entries do, and
/// whether they can and are on.
class _Actions {
  _Actions(this.path);
  final DBusObjectPath path;

  /// `(bgav)`: enabled, type of the parameter, state if it has one.
  final Map<String, (bool, DBusValue?)> all = {};

  void describe(String name, DBusValue v) {
    if (v is! DBusStruct || v.signature.value != '(bgav)') return;
    final state = v.children[2].asArray().firstOrNull;
    all[name] = (v.children[0].asBoolean(), state is DBusVariant ? state.value : state);
  }
}

/// The menu bar of a GTK program: `org.gtk.Menus` is a list of lists that
/// refer to each other by (group, menu), and the entries name actions.
class GtkMenu extends ChangeNotifier implements ProgramMenus {
  GtkMenu(this._client, {required this.owner, required this.menubar, String? window, String? app}) {
    for (final (prefix, path) in [('win', window), ('app', app), ('unity', window)]) {
      if (path != null && path.isNotEmpty) _actions[prefix] = _Actions(DBusObjectPath(path));
    }
  }

  static const menusInterface = 'org.gtk.Menus', actionsInterface = 'org.gtk.Actions';

  final DBusClient _client;
  final String owner;
  final DBusObjectPath menubar;
  final Map<String, _Actions> _actions = {};

  /// (group, menu) → entries.
  final Map<(int, int), List<_Item>> _lists = {};
  final Set<int> _groups = {};
  final List<StreamSubscription<DBusSignal>> _signals = [];
  List<MenuBarMenu>? _built;
  final Map<String, (String action, DBusValue? target)> _choices = {};
  final Map<String, String> _submenuActions = {};
  Timer? _soon;
  bool _disposed = false;

  Future<void> start() async {
    void listen(DBusObjectPath path, String interface, void Function(DBusSignal) on) =>
        _signals.add(DBusSignalStream(_client, sender: owner, path: path, interface: interface, name: 'Changed').listen(on, onError: (Object _) {}));
    listen(menubar, menusInterface, _onMenus);
    for (final path in {for (final a in _actions.values) a.path}) {
      final here = [for (final a in _actions.values) if (a.path == path) a];
      listen(path, actionsInterface, (s) => _onActions(here, s));
      _call(path, actionsInterface, 'DescribeAll', const [], (r) {
        for (final MapEntry(:key, :value) in r.single.asDict().entries) {
          for (final a in here) {
            a.describe(key.asString(), value);
          }
        }
        _changed();
      });
    }
    await _subscribe({0});
  }

  Future<void> _call(DBusObjectPath path, String interface, String method, List<DBusValue> args, [void Function(List<DBusValue>)? then]) async {
    if (_disposed) return;
    try {
      final r = await _client.callMethod(destination: owner, path: path, interface: interface, name: method, values: args).timeout(_patience);
      if (!_disposed) then?.call(r.returnValues);
    } catch (e) {
      debugPrint('[Menu] $owner $method: $e');
    }
  }

  // ── what the program has ─────────────────────────────────────────────────

  Future<void> _subscribe(Set<int> groups) async {
    final fresh = groups.difference(_groups);
    if (fresh.isEmpty || _groups.length > 2000) return;
    _groups.addAll(fresh);
    await _call(menubar, menusInterface, 'Start', [DBusArray.uint32(fresh)], (r) {
      for (final m in r.single.asArray()) {
        final s = m.asStruct();
        _lists[(s[0].asUint32(), s[1].asUint32())] = [for (final i in s[2].asArray()) i.asStringVariantDict()];
      }
      _changed();
    });
    if (!_disposed) await _subscribe(_referred());
  }

  static (int, int)? _link(DBusValue? v) => v is DBusStruct && v.signature.value == '(uu)' ? (v.children[0].asUint32(), v.children[1].asUint32()) : null;

  Set<int> _referred() => {
        for (final items in _lists.values)
          for (final i in items) ...[
            if (_link(i[':submenu']) case (final g, _)) g,
            if (_link(i[':section']) case (final g, _)) g,
          ],
      };

  void _onMenus(DBusSignal s) {
    if (s.signature.value != 'a(uuuuaa{sv})') return;
    for (final c in s.values.single.asArray()) {
      final v = c.asStruct();
      final list = _lists.putIfAbsent((v[0].asUint32(), v[1].asUint32()), () => []);
      final at = v[2].asUint32().clamp(0, list.length);
      final end = (at + v[3].asUint32()).clamp(at, list.length);
      list.replaceRange(at, end, [for (final i in v[4].asArray()) i.asStringVariantDict()]);
    }
    _subscribe(_referred());
    _changed();
  }

  /// `(as a{sb} a{sv} a{s(bgav)})`: removed, enabled, states, added.
  void _onActions(List<_Actions> here, DBusSignal s) {
    if (s.signature.value != 'asa{sb}a{sv}a{s(bgav)}') return;
    for (final a in here) {
      s.values[0].asStringArray().forEach(a.all.remove);
      for (final MapEntry(:key, :value) in s.values[1].asDict().entries) {
        final name = key.asString();
        a.all[name] = (value.asBoolean(), a.all[name]?.$2);
      }
      for (final MapEntry(:key, :value) in s.values[2].asStringVariantDict().entries) {
        a.all[key] = (a.all[key]?.$1 ?? true, value);
      }
      for (final MapEntry(:key, :value) in s.values[3].asDict().entries) {
        a.describe(key.asString(), value);
      }
    }
    _changed();
  }

  /// Many at once make one change.
  void _changed() {
    if (_disposed) return;
    _soon ??= Timer(const Duration(milliseconds: 20), () {
      _soon = null;
      _built = null;
      notifyListeners();
    });
  }

  // ── as the Pane wants it ─────────────────────────────────────────────────

  @override
  List<MenuBarMenu>? get menus => _built ??= _build();

  List<MenuBarMenu>? _build() {
    _choices.clear();
    _submenuActions.clear();
    final top = [for (final e in _entries((0, 0), 0)) if (e is MenuSub && e.label.isNotEmpty) MenuBarMenu(e.label, e.items, id: e.id, enabled: e.enabled)];
    return top.isEmpty ? null : top;
  }

  List<MenuEntry> _entries((int, int) at, int depth) {
    final out = <MenuEntry>[];
    if (depth > 8) return out;
    for (final (n, i) in (_lists[at] ?? const <_Item>[]).indexed) {
      final section = _link(i[':section']);
      if (section != null) {
        final part = _entries(section, depth + 1);
        if (part.isEmpty) continue;
        if (out.isNotEmpty && out.last is! MenuDivider) out.add(const MenuDivider());
        out
          ..addAll(part)
          ..add(const MenuDivider());
        continue;
      }
      final label = MenuNode.plainLabel(i['label'].string ?? '');
      final action = i['action'].string, target = i['target'];
      final known = action == null ? null : _find(action);
      final sub = _link(i[':submenu']);
      // What cannot be done now may be hidden instead of grey.
      final hidden = switch (i['hidden-when'].string) {
        'action-disabled' => !(known?.$1 ?? false),
        'action-missing' => action != null && known == null,
        _ => false,
      };
      if (hidden) continue;
      if (sub != null) {
        final id = 'sub:${at.$1}.${at.$2}.$n';
        if (i['submenu-action'].string case final a?) _submenuActions[id] = a;
        out.add(MenuSub(id, label, _entries(sub, depth + 1), enabled: action == null || (known?.$1 ?? true)));
        continue;
      }
      if (label.isEmpty) continue;
      final id = 'item:${at.$1}.${at.$2}.$n';
      if (action != null) _choices[id] = (action, target);
      final state = known?.$2;
      out.add(MenuAction(
        id,
        label,
        enabled: known?.$1 ?? false,
        checked: target == null ? state is DBusBoolean && state.value : state == target,
        shortcut: _shortcut(i['accel'].string),
      ));
    }
    while (out.isNotEmpty && out.last is MenuDivider) {
      out.removeLast();
    }
    return out;
  }

  (bool, DBusValue?)? _find(String action) {
    final (group, name) = _split(action);
    return group?.all[name];
  }

  (_Actions?, String) _split(String action) {
    final dot = action.indexOf('.');
    return dot < 0 ? (null, action) : (_actions[action.substring(0, dot)], action.substring(dot + 1));
  }

  /// `<Primary><Shift>s` → `Ctrl+Shift+S`.
  static String? _shortcut(String? accel) {
    if (accel == null || accel.isEmpty) return null;
    final m = RegExp(r'^((?:<[^>]+>)*)(.+)$').firstMatch(accel);
    return m == null ? null : shortcutText([for (final x in RegExp('<([^>]+)>').allMatches(m[1]!)) x[1]!], m[2]!);
  }

  // ── what the user does ───────────────────────────────────────────────────

  /// Programs that fill a menu late have an action for it, on while it shows.
  void _show(String id, bool on) {
    final action = _submenuActions[id];
    if (action == null) return;
    final (group, name) = _split(action);
    if (group == null) return;
    _call(group.path, actionsInterface, 'SetState', [DBusString(name), DBusVariant(DBusBoolean(on)), DBusDict.stringVariant(const {})]);
  }

  @override
  void opened(String id) => _show(id, true);
  @override
  void closed(String id) => _show(id, false);

  @override
  void activate(String id) {
    final (action, target) = _choices[id] ?? (null, null);
    if (action == null) return;
    final (group, name) = _split(action);
    if (group == null) return;
    _call(group.path, actionsInterface, 'Activate', [DBusString(name), DBusArray.variant([?target]), DBusDict.stringVariant(const {})]);
  }

  @override
  void dispose() {
    _disposed = true;
    _soon?.cancel();
    _signals.forEach(endSignals);
    if (_groups.isNotEmpty) {
      _client
          .callMethod(destination: owner, path: menubar, interface: menusInterface, name: 'End', values: [DBusArray.uint32(_groups)], noReplyExpected: true)
          .then((_) {}, onError: (Object _) {});
    }
    super.dispose();
  }
}
