import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'bus_object.dart';
import 'dbus_menu.dart';
import 'pixels.dart';

const _patience = Duration(seconds: 5);

/// The icon of one program (`org.kde.StatusNotifierItem`).
class StatusItem extends ChangeNotifier {
  StatusItem(this._client, this.owner, this.path) {
    _signals = DBusSignalStream(_client, sender: owner, path: path).listen(_onSignal, onError: (Object _) {});
  }

  static const interface = 'org.kde.StatusNotifierItem';

  final DBusClient _client;
  final String owner;
  final DBusObjectPath path;
  late final StreamSubscription<DBusSignal> _signals;
  Map<String, DBusValue> _props = const {};
  DbusMenu? _menu;
  bool _disposed = false;
  bool _stale = false, _reading = false;

  String get _text => _props['Title'].string ?? '';
  String get id => _props['Id'].string ?? '';
  String get title => _text.isNotEmpty ? _text : (_tip.isNotEmpty ? _tip : id);

  /// The title in `(sa(iiay)ss)`.
  String get _tip => switch (_props['ToolTip']) { final DBusStruct s when s.children.length == 4 => s.children[2].string ?? '', _ => '' };

  /// Wants to be seen, calls for attention.
  bool get passive => _props['Status'].string == 'Passive';
  bool get urgent => _props['Status'].string == 'NeedsAttention';

  String get iconName {
    final n = urgent ? _props['AttentionIconName'].string ?? '' : '';
    return n.isNotEmpty ? n : _props['IconName'].string ?? '';
  }

  String get iconDir => _props['IconThemePath'].string ?? '';
  Pixels? _pixels;
  Pixels? get pixels => _pixels;

  DBusObjectPath? get _menuPath => switch (_props['Menu']) { final DBusObjectPath p when p.value != '/' && p.value != '/NO_DBUSMENU' => p, _ => null };
  bool get hasMenu => _menuPath != null;

  /// Clicking the icon itself does nothing.
  bool get menuOnly => _props['ItemIsMenu'].boolean ?? false;

  /// The menu as last read; null before.
  MenuNode? get menu => _menu?.root;

  /// False when there is no such item.
  Future<bool> read() async {
    if (_reading) {
      _stale = true;
      return true;
    }
    _reading = true;
    try {
      do {
        _stale = false;
        final p = await DBusRemoteObject(_client, name: owner, path: path).getAllProperties(interface).timeout(_patience);
        if (_disposed) return false;
        _props = p;
        _pixels = Pixels.fromIcons(urgent ? p['AttentionIconPixmap'] ?? p['IconPixmap'] : p['IconPixmap']);
      } while (_stale);
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[Status items] $owner: $e');
      return false;
    } finally {
      _reading = false;
    }
  }

  void _onSignal(DBusSignal s) {
    // NewIcon, NewTitle, NewStatus …: they do not say what is new.
    if (s.interface == interface || s.interface == 'org.freedesktop.DBus.Properties') read();
  }

  Future<List<DBusValue>> _call(DBusObjectPath at, String interface, String method, List<DBusValue> args) async =>
      (await _client.callMethod(destination: owner, path: at, interface: interface, name: method, values: args).timeout(_patience)).returnValues;

  /// What a click means to the program.
  Future<void> activate() => _quietly(() => _call(path, interface, 'Activate', const [DBusInt32(0), DBusInt32(0)]));
  Future<void> scroll(int steps) => _quietly(() => _call(path, interface, 'Scroll', [DBusInt32(steps * 120), const DBusString('vertical')]));

  // ── menu ─────────────────────────────────────────────────────────────────

  Future<void> openMenu() async {
    final at = _menuPath;
    if (at == null || _disposed) return;
    if (_menu?.path != at) {
      _menu?.dispose();
      _menu = DbusMenu(_client, owner, at)..addListener(notifyListeners);
    }
    final m = _menu!;
    await m.watch();
    await m.aboutToShow(0);
    await m.event(0, 'opened');
  }

  Future<void> closeMenu() async {
    _menu?.unwatch();
    await _menu?.event(0, 'closed');
  }

  Future<void> openSubmenu(MenuNode n) async => _menu?.aboutToShow(n.id);

  Future<void> click(MenuNode n) async => _menu?.click(n.id);

  Future<void> _quietly(Future<Object?> Function() f) async {
    try {
      await f();
    } catch (e) {
      debugPrint('[Status items] $id: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    endSignals(_signals);
    _menu?.dispose();
    super.dispose();
  }
}

/// `org.kde.StatusNotifierWatcher`, the name under which the specification
/// of freedesktop.org lives: programs with an icon tell it so.
class StatusItemsService {
  StatusItemsService({required this.onAdded, required this.onRemoved});

  static const busName = 'org.kde.StatusNotifierWatcher';
  static const maxItems = 40;

  final void Function(StatusItem item) onAdded;
  final void Function(StatusItem item) onRemoved;

  final Map<String, StatusItem> _items = {};
  Iterable<StatusItem> get items => _items.values;

  late final BusObject _object = BusObject(
    '/StatusNotifierWatcher',
    busName,
    methods: {
      'RegisterStatusNotifierItem': BusMethod('s', '', (c) {
        final what = c.values[0].asString();
        final DBusObjectPath path;
        try {
          // The name of the item's service, or the path of its object. Either
          // way the item is the sender's own.
          path = DBusObjectPath(what.startsWith('/') ? what : '/StatusNotifierItem');
        } catch (_) {
          throw const BusError('not an object path', name: 'org.freedesktop.DBus.Error.InvalidArgs');
        }
        _register(c.sender ?? '', path);
        return const [];
      }),
      // The host is the Pane.
      'RegisterStatusNotifierHost': BusMethod('s', '', (_) => const []),
    },
    properties: {
      'RegisteredStatusNotifierItems': () => DBusArray.string(_items.keys),
      'IsStatusNotifierHostRegistered': () => const DBusBoolean(true),
      'ProtocolVersion': () => const DBusInt32(0),
    },
    signals: const {'StatusNotifierItemRegistered': 's', 'StatusNotifierItemUnregistered': 's', 'StatusNotifierHostRegistered': ''},
  );
  DBusObject get object => _object;

  Future<void> _register(String sender, DBusObjectPath path) async {
    final key = '$sender${path.value}';
    if (_items.containsKey(key) || _items.length >= maxItems) return;
    final item = _items[key] = StatusItem(_object.client!, sender, path);
    if (!await item.read()) {
      if (_items[key] == item) {
        _items.remove(key);
        item.dispose();
      }
      return;
    }
    if (_items[key] != item) return; // left meanwhile
    onAdded(item);
    _object.emit('StatusNotifierItemRegistered', [DBusString(key)]);
  }

  void gone(String sender) {
    for (final key in _items.keys.where((k) => k.startsWith('$sender/')).toList()) {
      final item = _items.remove(key)!;
      onRemoved(item);
      item.dispose();
      _object.emit('StatusNotifierItemUnregistered', [DBusString(key)]);
    }
  }

  void dispose() {
    for (final i in _items.values) {
      i.dispose();
    }
    _items.clear();
  }
}
