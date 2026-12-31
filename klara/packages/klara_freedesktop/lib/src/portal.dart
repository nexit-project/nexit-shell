import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:klara_core/klara_core.dart';

import 'bus_object.dart';

/// What programs should look like.
typedef PortalLook = ({bool dark, int accent});

/// The part of the desktop portal that is Klara's: dark mode and the file
/// chooser. Programs talk to `xdg-desktop-portal`, and that to us.
class PortalService {
  PortalService({required this.choose, PortalLook look = (dark: false, accent: 0xFF0A84FF)}) : _look = look;

  static const busName = 'org.freedesktop.impl.portal.desktop.klara';
  static const _path = '/org/freedesktop/portal/desktop';

  /// More at once is no person's wish.
  static const maxOpen = 8;

  /// Asks the person; null when they cancel. Ends early with [cancelled].
  final Future<ChooserResult?> Function(ChooserRequest request, {required Future<void> cancelled}) choose;

  final Map<String, ({String caller, Completer<void> cancel})> _open = {};

  late final BusObjects object = BusObjects([_settings, _chooser]);

  // ── look ─────────────────────────────────────────────────────────────────

  /// The portal that reads the person's GTK settings: font, icons, cursor.
  static const _gtk = 'org.freedesktop.impl.portal.desktop.gtk', _interface = 'org.freedesktop.impl.portal.Settings';

  PortalLook _look;
  PortalLook get look => _look;
  set look(PortalLook v) {
    if (v == _look) return;
    final before = _ours(_look);
    _look = v;
    for (final MapEntry(key: ns, value: keys) in _ours(v).entries) {
      for (final MapEntry(:key, :value) in keys.entries) {
        if (before[ns]![key] != value) _changed(ns, key, value);
      }
    }
  }

  void _changed(String ns, String key, DBusValue value) => _settings.emit('SettingChanged', [DBusString(ns), DBusString(key), DBusVariant(value)]);

  static Map<String, Map<String, DBusValue>> _ours(PortalLook l) {
    DBusDouble part(int shift) => DBusDouble(((l.accent >> shift) & 0xFF) / 255);
    return {
      'org.freedesktop.appearance': {
        'color-scheme': DBusUint32(l.dark ? 1 : 2),
        'accent-color': DBusStruct([part(16), part(8), part(0)]),
        'contrast': const DBusUint32(0),
      },
      // GTK 3 knows only themes.
      'org.gnome.desktop.interface': {
        'color-scheme': DBusString(l.dark ? 'prefer-dark' : 'default'),
        'gtk-theme': DBusString(l.dark ? 'Klara-dark' : 'Klara'),
      },
    };
  }

  /// What GTK programs miss when its portal is not there.
  static const _basic = <String, Map<String, DBusValue>>{
    'org.gnome.desktop.interface': {'font-name': DBusString('Ubuntu,Adwaita Sans,Cantarell,DejaVu Sans 10')},
    'org.gnome.desktop.wm.preferences': {'button-layout': DBusString(':')},
  };

  Future<Map<String, Map<String, DBusValue>>>? _theirs;
  StreamSubscription<DBusSignal>? _theirChanges;

  /// Theirs with ours on top. Not both portals side by side: the programs
  /// would get two answers about dark mode, and the last one wins.
  Future<Map<String, Map<String, DBusValue>>> _all() async {
    final theirs = await (_theirs ??= _readTheirs());
    final ours = _ours(_look);
    return {
      for (final ns in {...theirs.keys, ...ours.keys}) ns: {...?theirs[ns], ...?ours[ns]},
    };
  }

  Future<Map<String, Map<String, DBusValue>>> _readTheirs() async {
    final client = object.client;
    if (client == null) return _basic;
    final o = DBusRemoteObject(client, name: _gtk, path: DBusObjectPath(_path));
    try {
      final r = await o.callMethod(_interface, 'ReadAll', [DBusArray.string(const [''])], replySignature: DBusSignature('a{sa{sv}}')).timeout(const Duration(seconds: 3));
      final all = {
        for (final MapEntry(:key, :value) in r.values.single.asDict().entries) key.asString(): {...value.asStringVariantDict()},
      };
      _theirChanges ??= DBusRemoteObjectSignalStream(object: o, interface: _interface, name: 'SettingChanged', signature: DBusSignature('ssv')).listen((s) {
        final ns = s.values[0].asString(), key = s.values[1].asString(), value = s.values[2].asVariant();
        (all[ns] ??= {})[key] = value;
        if (_ours(_look)[ns]?.containsKey(key) != true) _changed(ns, key, value);
      }, onError: (Object _) {});
      return all;
    } catch (_) {
      _theirs = null; // it may come later
      return _basic;
    }
  }

  late final BusObject _settings = BusObject(_path, _interface, methods: {
    'ReadAll': BusMethod('as', 'a{sa{sv}}', (c) async {
      final wanted = c.values[0].asStringArray().toList();
      bool match(String ns) => wanted.isEmpty || wanted.any((w) => w.isEmpty || w == ns || (w.endsWith('*') && ns.startsWith(w.substring(0, w.length - 1))));
      return [
        DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
          for (final MapEntry(:key, :value) in (await _all()).entries)
            if (match(key)) DBusString(key): DBusDict.stringVariant(value),
        }),
      ];
    }),
    'Read': BusMethod('ss', 'v', (c) async {
      final ns = c.values[0].asString(), key = c.values[1].asString();
      final v = _ours(_look)[ns]?[key] ?? (await _all())[ns]?[key];
      if (v == null) throw const BusError('Requested setting not found', name: 'org.freedesktop.portal.Error.NotFound');
      return [DBusVariant(v)];
    }),
  }, properties: {
    'version': () => const DBusUint32(1),
  }, signals: const {
    'SettingChanged': 'ssv',
  });

  // ── file chooser ─────────────────────────────────────────────────────────

  late final BusObject _chooser = BusObject(_path, 'org.freedesktop.impl.portal.FileChooser', methods: {
    'OpenFile': BusMethod('osssa{sv}', 'ua{sv}', (c) => _ask(c, (o) => o['directory'].boolean == true ? ChooserKind.openFolder : ChooserKind.openFile)),
    'SaveFile': BusMethod('osssa{sv}', 'ua{sv}', (c) => _ask(c, (_) => ChooserKind.saveFile)),
    'SaveFiles': BusMethod('osssa{sv}', 'ua{sv}', (c) => _ask(c, (_) => ChooserKind.saveFiles)),
  });

  static List<DBusValue> _response(int code, [Map<String, DBusValue> results = const {}]) => [DBusUint32(code), DBusDict.stringVariant(results)];

  Future<List<DBusValue>> _ask(DBusMethodCall c, ChooserKind Function(Map<String, DBusValue>) kind) async {
    final handle = c.values[0].asObjectPath().value;
    if (!handle.startsWith('$_path/request/') || _open.containsKey(handle) || _open.length >= maxOpen) return _response(2);
    final options = c.values[4].asStringVariantDict();
    final (request, filters) = readRequest(kind(options), c.values[1].asString(), c.values[3].asString(), options);

    // The program may take its question back, through this object.
    final cancel = Completer<void>();
    void close() {
      if (!cancel.isCompleted) cancel.complete();
    }

    final client = object.client;
    final ticket = BusObject(handle, 'org.freedesktop.impl.portal.Request', methods: {
      'Close': BusMethod('', '', (_) {
        close();
        return const [];
      }),
    });
    _open[handle] = (caller: c.sender ?? '', cancel: cancel);
    try {
      await client?.registerObject(ticket);
      final r = await choose(request, cancelled: cancel.future);
      if (r == null || r.paths.isEmpty) return _response(1);
      return _response(0, {
        'uris': DBusArray.string([for (final p in r.paths) Uri.file(p, windows: false).toString()]),
        if (request.kind == ChooserKind.openFile) 'writable': const DBusBoolean(true),
        if (r.filter case final f? when f < filters.length) 'current_filter': filters[f],
        if (r.choices.isNotEmpty)
          'choices': DBusArray(DBusSignature('(ss)'), [
            for (final MapEntry(:key, :value) in r.choices.entries) DBusStruct([DBusString(key), DBusString(value)]),
          ]),
      });
    } finally {
      _open.remove(handle);
      if (ticket.client != null) await client?.unregisterObject(ticket);
    }
  }

  /// The request, and its filters as they came: the answer names one of them.
  static (ChooserRequest, List<DBusValue>) readRequest(ChooserKind kind, String appId, String title, Map<String, DBusValue> o) {
    List<DBusValue> list(String key, String signature) => switch (o[key]) {
          final DBusArray a when a.childSignature.value == signature => a.children,
          _ => const [],
        };
    const filterType = '(sa(us))';
    final filters = [...list('filters', filterType)];
    final current = o['current_filter'];
    var first = 0;
    if (current != null && current.signature.value == filterType) {
      first = filters.indexOf(current);
      if (first < 0) {
        filters.insert(0, current);
        first = 0;
      }
    }
    FileFilter filter(DBusValue v) {
      final [name, rules] = v.asStruct();
      final pairs = [for (final r in rules.asArray()) r.asStruct()];
      List<String> of(int type) => [for (final p in pairs) if (p[0].asUint32() == type) p[1].asString()];
      return FileFilter(name.asString(), globs: of(0), mimeTypes: of(1));
    }

    ChooserChoice choice(DBusValue v) {
      final [id, label, options, value] = v.asStruct();
      final all = [for (final x in options.asArray()) (x.asStruct()[0].asString(), x.asStruct()[1].asString())];
      var chosen = value.asString();
      if (all.isEmpty) {
        chosen = '${chosen == 'true'}';
      } else if (!all.any((x) => x.$1 == chosen)) {
        chosen = all.first.$1;
      }
      return ChooserChoice(id: id.asString(), label: label.asString(), options: all, value: chosen);
    }

    // Only names: "../../.bashrc" stays in the folder the person sees.
    String base(String s) => s.substring(s.lastIndexOf('/') + 1);
    final file = o['current_file'].bytesAsString;
    return (
      ChooserRequest(
        kind: kind,
        appId: appId,
        title: title,
        accept: o['accept_label'].string ?? '',
        multiple: o['multiple'].boolean ?? false,
        filters: [for (final f in filters) filter(f)],
        filter: first,
        choices: [for (final c in list('choices', '(ssa(ss)s)')) choice(c)],
        folder: file != null && file.startsWith('/') ? FileOps.dirOf(file) : o['current_folder'].bytesAsString,
        name: base(file ?? o['current_name'].string ?? ''),
        names: [
          for (final n in list('files', 'ay'))
            if (base(n.bytesAsString ?? '') case final name when FileOps.validateName(name) == null) name,
        ],
      ),
      filters
    );
  }

  /// A connection ended, and its questions with it.
  void gone(String name) {
    for (final r in _open.values.toList()) {
      if (r.caller == name && !r.cancel.isCompleted) r.cancel.complete();
    }
  }

  void dispose() {
    _theirChanges?.cancel().catchError((Object _) {});
    for (final r in _open.values.toList()) {
      if (!r.cancel.isCompleted) r.cancel.complete();
    }
  }
}
