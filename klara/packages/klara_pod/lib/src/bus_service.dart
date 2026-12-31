import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'cgroup.dart';

/// A failed call, with the service's stable [code].
class BusException implements Exception {
  const BusException(this.code, this.message, [this.detail]);

  final String code;
  final String message;
  final Map<String, Object?>? detail;

  @override
  String toString() => '$code: $message';
}

/// Comes before the code in the name of a D-Bus error.
const String klaraErrorPrefix = 'org.klara.Error.';

/// The other side of one of Klara's own services (see docs/DBUS.md): an
/// object and an interface that are called like the bus name. Finds it by
/// itself, also when it starts later or again.
class BusService {
  BusService(this.name, {DBusClient Function()? connect, this.retry = const Duration(seconds: 2), required this.onUp, required this.onDown, required this.onSignal})
      : _connect = connect ?? DBusClient.session,
        path = DBusObjectPath('/${name.replaceAll('.', '/')}') {
    _open();
  }

  final String name;
  final DBusObjectPath path;
  final DBusClient Function() _connect;
  final Duration retry;

  /// The service is there: read its state.
  final VoidCallback onUp;
  final VoidCallback onDown;
  final void Function(String signal, List<Object?> args) onSignal;

  DBusClient? _client;
  final List<StreamSubscription<Object?>> _subs = [];
  String? _owner;
  Timer? _timer;
  bool _closed = false;

  bool get up => _owner != null;

  Future<void> _open() async {
    DBusClient? client;
    try {
      client = _connect();
      await client.ping(); // is there a bus at all?
      if (_closed) return await client.close();
      _client = client;
      _subs.add(client.nameOwnerChanged.where((e) => e.name == name).listen((e) => _owned(e.newOwner), onError: _streamError));
      _subs.add(DBusSignalStream(client, interface: name, path: path).listen((s) {
        // Only from who has the name: anybody can send a signal.
        if (_owner != null && s.sender == _owner) onSignal(s.name, [for (final v in s.values) busNative(v)]);
      }, onError: _streamError));
      await client.ping(); // both are in force now
      final owner = await client.getNameOwner(name);
      if (owner != null) return await _owned(owner);
      // Starts it if it is installed for that.
      await client.startServiceByName(name);
    } on DBusMethodResponseException {
      // Not installed: it shows up when somebody starts it.
    } catch (e) {
      _client = null;
      unawaited(_release(client));
      if (!_closed) _timer = Timer(retry, _open);
    }
  }

  void _streamError(Object e) => debugPrint('[D-Bus] $name: $e');

  Future<void> _owned(String? owner) async {
    final had = _owner != null;
    _owner = null;
    if (had) onDown();
    if (owner == null || owner.isEmpty) return;
    final genuine = await _genuine(owner);
    if (_closed || _owner != null || await _client?.getNameOwner(name).catchError((Object _) => null) != owner) return;
    if (!genuine) {
      debugPrint('[D-Bus] $name is held by an app, not used');
      return;
    }
    if (_closed || _owner != null) return;
    _owner = owner;
    onUp();
  }

  /// An AppImage may take the name before our service does. It would be
  /// told passwords, so nobody in an app's cgroup is believed.
  /// On FreeBSD appd starts no AppImages, so nobody is one.
  Future<bool> _genuine(String owner) async {
    if (File('/bin/freebsd-version').existsSync()) return true;
    try {
      final pid = await _client!.getConnectionUnixProcessId(owner);
      return podOfCgroup(await File('/proc/$pid/cgroup').readAsString()) == null;
    } catch (_) {
      return false;
    }
  }

  static const _gone = BusException('closed', 'The service is not running.');

  Future<List<Object?>> call(String method, [List<DBusValue> args = const []]) async {
    final client = _client, owner = _owner;
    if (client == null || owner == null) throw _gone;
    try {
      // To the process that was checked, not to whoever has the name now.
      final r = await client.callMethod(destination: owner, path: path, interface: name, name: method, values: args);
      return [for (final v in r.returnValues) busNative(v)];
    } on DBusMethodResponseException catch (e) {
      if (!e.errorName.startsWith(klaraErrorPrefix)) {
        debugPrint('[D-Bus] $name.$method: $e');
        throw _gone;
      }
      final body = [for (final v in e.response.values) busNative(v)];
      final detail = body.length > 1 ? body[1] : null;
      throw BusException(e.errorName.substring(klaraErrorPrefix.length), body.isEmpty ? '' : '${body[0]}', detail is Map<String, Object?> && detail.isNotEmpty ? detail : null);
    } on DBusClosedException {
      throw _gone;
    } on SocketException {
      throw _gone;
    }
  }

  /// Like [call], with [secrets] before the other arguments. They go through
  /// pipes: other programs can listen to the messages of the session bus.
  /// They come first because package:dbus 0.8.1 does not align a file
  /// descriptor after a string, and the bus hangs up on such a message.
  Future<List<Object?>> callWithSecrets(String method, List<String> secrets, [List<DBusValue> args = const []]) async {
    final pipes = <Pipe>[];
    try {
      for (final s in secrets) {
        final p = await Pipe.create();
        pipes.add(p);
        p.write.add(utf8.encode(s));
        await p.write.close();
      }
      return await call(method, [for (final p in pipes) DBusUnixFd(ResourceHandle.fromReadPipe(p.read)), ...args]);
    } finally {
      for (final p in pipes) {
        unawaited(p.read.listen((_) {}).cancel().catchError((Object _) {}));
      }
    }
  }

  void close() {
    _closed = true;
    _owner = null;
    _timer?.cancel();
    final c = _client;
    _client = null;
    unawaited(_release(c));
  }

  /// Unsubscribes while the connection is still there, then ends it.
  Future<void> _release(DBusClient? client) async {
    final subs = [..._subs];
    _subs.clear();
    try {
      await Future.wait([for (final s in subs) s.cancel()]);
      // cancel() does not wait for its RemoveMatch; the answer to this comes
      // after it.
      await client?.ping();
    } catch (_) {
      // The bus went away first.
    }
    try {
      await client?.close();
    } catch (_) {}
  }
}

/// Plain Dart values: `a{sv}` becomes a map, variants what is in them.
Object? busNative(DBusValue v) => switch (v) {
      DBusVariant(:final value) => busNative(value),
      DBusDict(:final children) => <String, Object?>{for (final e in children.entries) '${busNative(e.key)}': busNative(e.value)},
      DBusArray(:final children) => <Object?>[for (final c in children) busNative(c)],
      _ => v.toNative(),
    };

/// The other way, for options and changes. Null values are left out.
DBusDict busDict(Map<String, Object?> m) => DBusDict.stringVariant({for (final e in m.entries) if (e.value != null) e.key: busValue(e.value!)});

DBusValue busValue(Object v) => switch (v) {
      final bool b => DBusBoolean(b),
      final int i => DBusInt64(i),
      final double d => DBusDouble(d),
      final Map<String, Object?> m => busDict(m),
      final List<Object?> l when l.isNotEmpty && l.first is Map => DBusArray(DBusSignature('a{sv}'), [for (final m in l) busDict((m! as Map).cast())]),
      final List<Object?> l => DBusArray.string([for (final s in l) '$s']),
      _ => DBusString('$v'),
    };
