import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:klara_core/klara_core.dart';

import 'bus_object.dart';
import 'dbus_menu.dart';
import 'gtk_menu.dart';

/// A window of a program. [menu] is what the compositor heard of its menu bar:
/// `{bus, menubar, window, app}` or `{bus, path}` (see `klara/src/menus.h`).
typedef ProgramWindow = ({int id, int pid, int xid, int? parent, Map<String, String>? menu});

/// A menu bar that is a [DbusMenu].
class _DbusMenuBar extends ChangeNotifier implements ProgramMenus {
  _DbusMenuBar(this._menu) {
    _menu
      ..addListener(notifyListeners)
      ..watch();
  }

  final DbusMenu _menu;

  @override
  List<MenuBarMenu>? get menus {
    final top = [for (final n in _menu.root?.children ?? const <MenuNode>[]) if (!n.separator && n.label.isNotEmpty) MenuBarMenu(n.label, _entries(n.children), id: '${n.id}', enabled: n.enabled)];
    return top.isEmpty ? null : top;
  }

  static List<MenuEntry> _entries(List<MenuNode> nodes) {
    final out = <MenuEntry>[];
    for (final n in nodes) {
      if (n.separator) {
        // Hidden entries leave them at the ends and next to each other.
        if (out.isNotEmpty && out.last is! MenuDivider) out.add(const MenuDivider());
      } else if (n.submenu || n.children.isNotEmpty) {
        out.add(MenuSub('${n.id}', n.label, _entries(n.children), enabled: n.enabled));
      } else {
        out.add(MenuAction('${n.id}', n.label, enabled: n.enabled, checked: n.checked ?? false, shortcut: n.shortcut));
      }
    }
    if (out.lastOrNull is MenuDivider) out.removeLast();
    return out;
  }

  @override
  void opened(String id) {
    // Not the "opened" event too: Firefox then shows its own menu bar.
    _menu.aboutToShow(int.parse(id));
  }

  @override
  void closed(String id) => _menu.event(int.parse(id), 'closed');
  @override
  void activate(String id) => _menu.click(int.parse(id));

  @override
  void dispose() {
    _menu.dispose();
    super.dispose();
  }
}

/// The menu bars of the programs, for the Pane. A program says where its own
/// is through the compositor, or (Qt, X11) to `com.canonical.AppMenu.Registrar`
/// here. That name on the bus is also how programs know that somebody shows
/// their menus; they leave them out of their windows then.
class ProgramMenusService extends ChangeNotifier implements ProgramMenus {
  static const busName = 'com.canonical.AppMenu.Registrar', _path = '/com/canonical/AppMenu/Registrar';
  static const maxWindows = 500;

  DBusClient? _client;
  bool _disposed = false;

  /// By the program's name on the bus and its own number for the window.
  final Map<(String, int), DBusObjectPath> _registered = {};
  final Map<String, int> _pids = {};

  final Map<String, ProgramMenus> _bars = {};
  List<ProgramWindow> _windows = const [];
  int? _focused;
  ProgramMenus? _current;

  late final BusObject object = BusObject(
    _path,
    busName,
    methods: {
      'RegisterWindow': BusMethod('uo', '', (c) async {
        final sender = c.sender ?? '', id = c.values[0].asUint32(), path = c.values[1].asObjectPath();
        if (_registered.length >= maxWindows) throw const BusError('too many windows');
        _pids[sender] ??= (await _client!.getConnectionCredentials(sender)).processId ?? 0;
        _registered[(sender, id)] = path;
        object.emit('WindowRegistered', [DBusUint32(id), DBusString(sender), path]);
        _update();
        return const [];
      }),
      'UnregisterWindow': BusMethod('u', '', (c) {
        if (_registered.remove((c.sender ?? '', c.values[0].asUint32())) != null) {
          object.emit('WindowUnregistered', [c.values[0]]);
          _update();
        }
        return const [];
      }),
      'GetMenuForWindow': BusMethod('u', 'so', (c) {
        for (final MapEntry(key: (owner, id), value: path) in _registered.entries) {
          if (id == c.values[0].asUint32()) return [DBusString(owner), path];
        }
        throw const BusError('no menu for this window');
      }),
      'GetMenus': BusMethod('', 'a(uso)', (_) => [
            DBusArray(DBusSignature('(uso)'), [
              for (final MapEntry(key: (owner, id), value: path) in _registered.entries) DBusStruct([DBusUint32(id), DBusString(owner), path]),
            ]),
          ]),
    },
    signals: const {'WindowRegistered': 'uso', 'WindowUnregistered': 'u'},
  );

  void start(DBusClient client) {
    _client = client;
    _update();
  }

  /// A program left the bus.
  void gone(String owner) {
    _pids.remove(owner);
    final before = _registered.length;
    _registered.removeWhere((k, _) => k.$1 == owner);
    if (_registered.length != before) _update();
  }

  /// What windows there are, and the one that the user works with.
  void sync(List<ProgramWindow> windows, int? focused) {
    _windows = windows;
    _focused = focused;
    _update();
  }

  Map<String, String>? _addressOf(ProgramWindow w) {
    if (w.menu != null) return w.menu;
    Map<String, String> at((String, int) k) => {'bus': k.$1, 'path': _registered[k]!.value};
    // On X11 the number is that of the window for everybody.
    if (w.xid != 0) {
      for (final k in _registered.keys) {
        if (k.$2 == w.xid) return at(k);
      }
      return null;
    }
    // On Wayland it is the program's own, but they count up as windows open.
    if (w.pid <= 0 || w.parent != null) return null;
    final own = [for (final k in _registered.keys) if (_pids[k.$1] == w.pid) k]..sort((a, b) => a.$2.compareTo(b.$2));
    if (own.isEmpty) return null;
    final open = [for (final o in _windows) if (o.pid == w.pid && o.parent == null && o.xid == 0) o.id];
    return at(own[own.length == open.length ? open.indexOf(w.id) : own.length - 1]);
  }

  ProgramWindow? _window(int? id) => _windows.where((w) => w.id == id).firstOrNull;

  void _update() {
    final client = _client;
    if (_disposed || client == null) return;
    // In a dialog the menus stay those of its window.
    var w = _window(_focused);
    var address = w == null ? null : _addressOf(w);
    for (var n = 0; address == null && w?.parent != null && n < 8; n++) {
      w = _window(w!.parent);
      address = w == null ? null : _addressOf(w);
    }
    final used = {for (final w in _windows) if (_addressOf(w) case final a?) '$a'};
    final next = address == null ? null : _bars['$address'] ?? _open(client, address);
    for (final key in _bars.keys.where((k) => !used.contains(k)).toList()) {
      final bar = _bars.remove(key)! as ChangeNotifier;
      if (bar == _current) _current = null;
      bar.dispose();
    }
    if (next == _current) return;
    _current?.removeListener(notifyListeners);
    _current = next?..addListener(notifyListeners);
    notifyListeners();
  }

  ProgramMenus? _open(DBusClient client, Map<String, String> a) {
    try {
      final owner = a['bus']!;
      return _bars['$a'] = a['menubar'] == null
          ? _DbusMenuBar(DbusMenu(client, owner, DBusObjectPath(a['path']!)))
          : (GtkMenu(client, owner: owner, menubar: DBusObjectPath(a['menubar']!), window: a['window'], app: a['app'])..start());
    } catch (e) {
      debugPrint('[Menu] $a: $e'); // not names
      return null;
    }
  }

  @override
  List<MenuBarMenu>? get menus => _current?.menus;
  @override
  void opened(String id) => _current?.opened(id);
  @override
  void closed(String id) => _current?.closed(id);
  @override
  void activate(String id) => _current?.activate(id);

  @override
  void dispose() {
    _disposed = true;
    for (final b in _bars.values) {
      (b as ChangeNotifier).dispose();
    }
    _bars.clear();
    super.dispose();
  }
}
