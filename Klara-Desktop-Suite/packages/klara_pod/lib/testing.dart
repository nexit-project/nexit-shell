/// Stands in for appd and sessiond in tests, on a private message bus.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';

import 'src/bus_service.dart';

export 'src/bus_service.dart' show BusException;

const _apps = 'org.klara.Apps1', _session = 'org.klara.Session1';

/// The contract as the tests see it: names of the arguments, types in, types
/// out. What the real services take is checked by their own tests in Pod/.
const _methods = <String, (List<String>, String)>{
  '$_apps.List': ([], ''),
  '$_apps.Install': (['source_path', 'replace'], 'sb'),
  '$_apps.Launch': (['package_id', ''], 'sa{sv}'),
  '$_apps.Stop': (['package_id', 'instance_id', 'force'], 'ssb'),
  '$_apps.Uninstall': (['package_id', 'force'], 'sb'),
  '$_apps.WindowOpened': (['window_id', 'package_id', 'instance_id'], 'xss'),
  '$_apps.WindowClosed': (['window_id'], 'x'),
  '$_session.Info': ([], ''),
  '$_session.ListAccounts': ([], ''),
  '$_session.Lock': ([], ''),
  '$_session.Unlock': (['password'], 'h'),
  '$_session.Power': (['action'], 's'),
  '$_session.Authenticate': (['password', 'id'], 'hs'),
  '$_session.CancelAuthentication': (['id'], 's'),
  '$_session.UpdateAccount': (['user_name', ''], 'sa{sv}'),
  '$_session.SetPassword': (['old_password', 'password', 'user_name'], 'hhs'),
  '$_session.CreateAccount': (['password', 'user_name', 'real_name', 'admin'], 'hssb'),
  '$_session.DeleteAccount': (['user_name', 'delete_files'], 'sb'),
};

class _Object extends DBusObject {
  _Object(this.fake, this.name) : super(DBusObjectPath('/${name.replaceAll('.', '/')}'));

  final FakeServices fake;
  final String name;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    final m = _methods['$name.${call.name}'];
    if (m == null) return DBusMethodErrorResponse.unknownMethod();
    if (call.signature.value != m.$2) return DBusMethodErrorResponse.invalidArgs('${call.signature.value}, not ${m.$2}');
    final args = <String, Object?>{};
    for (final (i, v) in call.values.indexed) {
      final native = v is DBusUnixFd ? await utf8.decodeStream(v.handle.toReadPipe()) : busNative(v);
      native is Map<String, Object?> ? args.addAll(native) : args[m.$1[i]] = native;
    }
    try {
      return DBusMethodSuccessResponse(fake._answer(call.name, args));
    } on BusException catch (e) {
      return DBusMethodErrorResponse('$klaraErrorPrefix${e.code}', [DBusString(e.message), busDict(e.detail ?? const {})]);
    }
  }
}

class FakeServices {
  FakeServices._(this._dir, this._daemon, this._address);

  static Future<FakeServices> start() async {
    final dir = Directory.systemTemp.createTempSync('klara_bus_');
    final p = await Process.start('dbus-daemon', ['--session', '--nofork', '--nopidfile', '--print-address', '--address=unix:path=${dir.path}/bus']);
    final address = (await p.stdout.transform(utf8.decoder).transform(const LineSplitter()).first).trim();
    final f = FakeServices._(dir, p, DBusAddress(address));
    await f._serve();
    return f;
  }

  final Directory _dir;
  final Process _daemon;
  final DBusAddress _address;
  DBusClient? _client;
  late Map<String, _Object> _objects;

  /// For the services under test.
  DBusClient connect() => DBusClient(_address);

  /// What List returns.
  List<Map<String, Object?>> apps = [];

  /// Calls other than List, by method.
  final List<(String, Map<String, Object?>)> requests = [];

  /// What the shell told about windows.
  final List<(String, Map<String, Object?>)> windows = [];

  /// Answers a call; throw [BusException] to fail it. Install returns the
  /// app, Info its map, ListAccounts `{accounts, can_edit}`.
  Object? Function(String method, Map<String, Object?> args) onRequest = (_, _) => const <String, Object?>{};

  Future<void> _serve() async {
    final c = _client = connect();
    _objects = {for (final n in const [_apps, _session]) n: _Object(this, n)};
    for (final MapEntry(key: name, value: o) in _objects.entries) {
      await c.registerObject(o);
      await c.requestName(name);
    }
  }

  List<DBusValue> _answer(String method, Map<String, Object?> args) {
    if (method == 'List') return [_dicts(apps)];
    if (method.startsWith('Window')) {
      windows.add((method, args));
      return const [];
    }
    requests.add((method, args));
    final r = (onRequest(method, args) as Map?)?.cast<String, Object?>() ?? const {};
    return switch (method) {
      'Install' || 'Info' => [busDict(r)],
      'Launch' => const [DBusString('i1'), DBusString('')],
      'ListAccounts' => [_dicts((r['accounts'] as List? ?? const []).cast()), DBusBoolean(r['can_edit'] == true)],
      _ => const [],
    };
  }

  static DBusValue _dicts(List<Map<String, Object?>> l) => DBusArray(DBusSignature('a{sv}'), [for (final m in l) busDict(m)]);

  static const _sessionSignals = {'LockRequested', 'Unlocked', 'Woke', 'AuthRequested', 'AuthFinished', 'AccountsChanged'};

  void emit(String signal, [List<Object> args = const []]) {
    final name = _sessionSignals.contains(signal) ? _session : _apps;
    unawaited(_client?.emitSignal(path: _objects[name]!.path, interface: name, name: signal, values: [for (final a in args) busValue(a)]));
  }

  /// The services crash and come back after [away].
  Future<void> restart({Duration away = const Duration(milliseconds: 100)}) async {
    await _client?.close();
    _client = null;
    await Future<void>.delayed(away);
    await _serve();
  }

  /// The services end.
  Future<void> stop() async {
    await _client?.close();
    _client = null;
  }

  /// The services under test say goodbye to the bus after dispose(), which does
  /// not wait. Without the bus that fails, in whatever test runs then.
  Future<void> _alone() async {
    final c = connect();
    final end = DateTime.now().add(const Duration(seconds: 10));
    while ((await c.listNames()).where((n) => n.startsWith(':')).length > 1 && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await c.close();
  }

  Future<void> close() async {
    await stop();
    await _alone();
    _daemon.kill();
    await _daemon.exitCode;
    _dir.deleteSync(recursive: true);
  }
}

/// Waits (in real time) until [ok]. The limit is only for what never happens:
/// a busy computer may take seconds.
Future<void> eventually(bool Function() ok, {String what = 'condition'}) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('never happened: $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
