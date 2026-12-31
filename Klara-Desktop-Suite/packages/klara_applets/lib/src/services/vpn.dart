import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import '../applet.dart';
import 'bus.dart';
import 'wireguard.dart';

const _nm = 'org.freedesktop.NetworkManager';
const _root = '/org/freedesktop/NetworkManager';
const _active = '$_nm.Connection.Active';
const _saved = '$_nm.Settings.Connection';

enum VpnState { off, connecting, on }

/// A VPN NetworkManager knows how to reach.
@immutable
class VpnConnection {
  const VpnConnection({required this.path, required this.name, required this.kind, this.interface = '', this.state = VpnState.off});

  /// Of the saved connection (object path).
  final String path;
  final String name;

  /// WireGuard, OpenVPN, …
  final String kind;

  /// The network interface it asks for; may be empty.
  final String interface;
  final VpnState state;
}

/// What a VPN wants to know before it lets us in.
class VpnQuestion {
  VpnQuestion._(this.connection, this.name, this.keys, {this.message, this.again = false});

  /// Object path and name of the connection.
  final String connection, name;

  /// What to ask for, as the VPN calls it.
  final List<String> keys;

  /// What the server says about it.
  final String? message;

  /// The last answer was not right.
  final bool again;

  final Completer<Map<String, String>?> _done = Completer();

  /// By key; null = the person does not want to.
  void answer(Map<String, String>? secrets) {
    if (!_done.isCompleted) _done.complete(secrets);
  }

  static String label(String key) => switch (key) {
        'password' || 'Xauth password' => 'Password',
        'cert-pass' => 'Password of the key',
        'http-proxy-password' => 'Password of the proxy',
        'IPSec secret' => 'Password of the group',
        'challenge-response' => 'Code',
        _ => key,
      };
}

/// VPNs through NetworkManager: on, off, new ones from a file. Asks for the
/// passwords that are not saved.
class VpnService extends ChangeNotifier {
  /// [bus] follows NetworkManager; it stays the caller's.
  VpnService(this._bus, {this.nmcli = 'nmcli', String? user}) : _user = user ?? Platform.environment['USER'] ?? '' {
    _bus.addListener(_onBus);
    _updates = _bus.signals.listen(_onSignal);
    _onBus();
  }

  final BusMirror _bus;

  /// Reads the files of OpenVPN, for which NetworkManager has no D-Bus call.
  final String nmcli;
  final String _user;

  /// By object path. Not only VPNs are asked, but only they are kept.
  final Map<String, VpnConnection> _known = {};
  Set<String> _asked = {};
  late final StreamSubscription<DBusSignal> _updates;
  bool _disposed = false;

  bool get running => _bus.running;

  List<VpnConnection> get connections => [
        for (final c in _known.values) VpnConnection(path: c.path, name: c.name, kind: c.kind, interface: c.interface, state: _stateOf(c.path)),
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// The active connection made from [saved].
  String? _activeOf(String saved) => _bus.having(_active).where((p) => _bus.props(p, _active).path('Connection') == saved && (_bus.props(p, _active).number('State') ?? 0) <= 2).firstOrNull;

  VpnState _stateOf(String saved) => switch (_activeOf(saved)) {
        null => VpnState.off,
        final a => _bus.props(a, _active).number('State') == 2 ? VpnState.on : VpnState.connecting,
      };

  // ── what there is ────────────────────────────────────────────────────────

  void _onBus() {
    if (_bus.running != _registered) {
      _registered = _bus.running;
      if (_registered) unawaited(_register());
      if (!_registered) _ask(null);
    }
    final paths = _bus.having(_saved).toSet();
    _known.removeWhere((p, _) => !paths.contains(p));
    final fresh = paths.difference(_asked);
    _asked = paths;
    fresh.forEach(_read);
    notifyListeners();
  }

  void _onSignal(DBusSignal s) {
    if (s.name == 'Updated' && s.interface == _saved) unawaited(_read(s.path.value));
  }

  Future<void> _read(String path) async {
    try {
      final r = await _bus.call(path, _saved, 'GetSettings');
      if (_disposed || !_asked.contains(path)) return;
      final s = r.first.asDict().map((k, v) => MapEntry(k.asString(), v.asStringVariantDict()));
      final c = s['connection'], kind = _kind(c.text('type'), s['vpn'].text('service-type'));
      if (kind == null) return;
      _known[path] = VpnConnection(path: path, name: c.text('id'), kind: kind, interface: c.text('interface-name'));
      notifyListeners();
    } catch (_) {/* not ours to read, or gone */}
  }

  static String? _kind(String type, String service) {
    if (type == 'wireguard') return 'WireGuard';
    if (type != 'vpn') return null;
    final s = service.split('.').last;
    return const {'openvpn': 'OpenVPN', 'openconnect': 'OpenConnect', 'vpnc': 'Cisco', 'l2tp': 'L2TP', 'pptp': 'PPTP', 'strongswan': 'IPsec', 'libreswan': 'IPsec', 'sstp': 'SSTP'}[s] ?? 'VPN';
  }

  // ── actions ──────────────────────────────────────────────────────────────

  Future<void> connect(VpnConnection c) async {
    if (_stateOf(c.path) != VpnState.off) return;
    _refused = false;
    // The reason is told once, in the signal; it may come before the answer
    // to our call.
    final reasons = <String, int>{};
    final sub = _bus.signals.listen((s) {
      if (s.interface == _active && s.name == 'StateChanged' && s.values.length == 2 && s.values[0].asUint32() >= 3) reasons.putIfAbsent(s.path.value, () => s.values[1].asUint32());
    });
    try {
      final r = await _bus.call(_root, _nm, 'ActivateConnection', [DBusObjectPath(c.path), DBusObjectPath('/'), DBusObjectPath('/')], true);
      final active = r.first.asObjectPath().value;
      var seen = false;
      num? state;
      await _bus.until(() {
        final p = _bus.props(active, _active);
        seen |= p != null;
        state = p.number('State');
        return state == 2 || state == 4 || (seen && p == null) || reasons.containsKey(active);
      }, timeout: const Duration(minutes: 3)); // somebody may be typing
      if (state == 2 && !reasons.containsKey(active)) return;
      if (_refused) return; // they know
      throw AppletException(switch (reasons[active]) {
        2 => 'The VPN was disconnected.',
        6 || 7 => '“${c.name}” does not answer.',
        8 => 'The program for ${c.kind} could not be started. Is it installed?',
        9 => '“${c.name}” needs a password.',
        10 => '“${c.name}” did not accept the password.',
        _ => 'Could not connect to “${c.name}”.',
      });
    } on DBusMethodResponseException catch (e) {
      if (!e.errorName.startsWith('$_nm.')) rethrow;
      throw switch (e.errorName.split('.').last) {
        // "Could not find source connection"
        'UnknownConnection' => const AppletException('There is no network to reach the VPN through.'),
        'ConnectionNotAvailable' => AppletException('${c.kind} is not installed for NetworkManager.'),
        // Ubuntu without its desktop lets it manage only Wi-Fi.
        'DependencyFailed' => AppletException('NetworkManager is not set up to manage ${c.kind} here.'),
        _ => e,
      };
    } on TimeoutException {
      throw AppletException('“${c.name}” does not answer.');
    } finally {
      await sub.cancel();
    }
  }

  Future<void> disconnect(VpnConnection c) async {
    if (_question?.connection == c.path) _ask(null);
    final a = _activeOf(c.path);
    if (a != null) await _bus.call(_root, _nm, 'DeactivateConnection', [DBusObjectPath(a)], true);
  }

  Future<void> remove(VpnConnection c) => _bus.call(c.path, _saved, 'Delete', const [], true);

  /// Adds the VPN that [path] describes: a WireGuard `.conf` or an OpenVPN
  /// `.ovpn` (or `.conf`). It is not switched on.
  Future<void> import(String path) async {
    final file = File(path);
    final String text;
    try {
      if (await file.length() > 1 << 20) throw const AppletException('This is not a VPN file.');
      text = await file.readAsString();
    } on FileSystemException {
      // Also what is not text.
      throw const AppletException('The file cannot be read.');
    }
    final base = path.split('/').last, name = base.contains('.') ? base.substring(0, base.lastIndexOf('.')) : base;
    if (WireGuardFile.looksLike(text)) {
      final settings = WireGuardFile.parse(text).settings(name, interface: _freeInterface(name), user: _user);
      await _bus.call('$_root/Settings', '$_nm.Settings', 'AddConnection', [
        DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {for (final e in settings.entries) DBusString(e.key): DBusDict.stringVariant(e.value)}),
      ], true);
      return;
    }
    if (!RegExp(r'^\s*(remote|client|<connection>)(\s|$)', multiLine: true).hasMatch(text)) throw const AppletException('This is not a WireGuard or OpenVPN file.');
    final ProcessResult r;
    try {
      r = await Process.run(nmcli, ['connection', 'import', 'type', 'openvpn', 'file', path], environment: const {'LC_ALL': 'C.UTF-8'});
    } on ProcessException {
      throw const AppletException('nmcli is missing; it is a part of NetworkManager.');
    }
    if (r.exitCode == 0) return;
    final why = '${r.stderr}'.trim();
    debugPrint('[VPN] $why');
    if (why.contains('unknown VPN plugin') || why.contains('failed to load VPN plugin')) {
      throw const AppletException('OpenVPN for NetworkManager is not installed (network-manager-openvpn).');
    }
    throw AppletException(why.contains('authoriz') || why.contains('privileges') ? 'You are not allowed to add a VPN.' : 'The file could not be read as an OpenVPN file.');
  }

  /// Two connections with one interface would push each other out.
  String _freeInterface(String name) {
    final base = WireGuardFile.interfaceName(name), taken = {for (final c in _known.values) c.interface};
    var free = base;
    for (var n = 2; taken.contains(free); n++) {
      final end = '$n';
      free = '${base.length + end.length > 15 ? base.substring(0, 15 - end.length) : base}$end';
    }
    return free;
  }

  // ── passwords ────────────────────────────────────────────────────────────

  bool _registered = false;
  bool _refused = false;
  late final _Agent _agent = _Agent(this);
  bool _agentThere = false;

  VpnQuestion? _question;
  VpnQuestion? get question => _question;

  /// There is something to ask.
  VoidCallback? onQuestion;

  Future<void> _register() async {
    try {
      if (!_agentThere) {
        _agentThere = true;
        await _bus.client.registerObject(_agent);
      }
      await _bus.call('$_root/AgentManager', '$_nm.AgentManager', 'Register', const [DBusString('org.klara.shell')]);
    } catch (e) {
      debugPrint('[VPN] passwords cannot be asked for: $e');
    }
  }

  void _ask(VpnQuestion? q) {
    _question?.answer(null);
    _question = q;
    if (_disposed) return;
    notifyListeners();
    if (q != null) onQuestion?.call();
  }

  /// Which secrets are wanted: those the VPN names, else those its settings
  /// say are not saved.
  static List<String> wanted(List<String> hints, Map<String, String> data) {
    final named = hints.where((h) => !h.startsWith('x-')).toSet();
    if (named.isNotEmpty) return named.toList();
    const suffix = '-flags';
    final flagged = [
      for (final MapEntry(:key, :value) in data.entries)
        // 1 the desktop has it, 2 always ask, 4 not needed
        if (key.endsWith(suffix) && const {1, 2, 3}.contains((int.tryParse(value) ?? 0) & 7)) key.substring(0, key.length - suffix.length),
    ];
    return flagged.isEmpty ? const ['password'] : flagged;
  }

  @override
  void dispose() {
    _disposed = true;
    _ask(null);
    _updates.cancel().catchError((Object _) {});
    _bus.removeListener(_onBus);
    super.dispose();
  }
}

/// `org.freedesktop.NetworkManager.SecretAgent`: NetworkManager asks us, we
/// ask the person. Nothing is kept here.
class _Agent extends DBusObject {
  _Agent(this.service) : super(DBusObjectPath('/org/freedesktop/NetworkManager/SecretAgent'));

  final VpnService service;

  static const _interface = '$_nm.SecretAgent';
  static DBusMethodResponse _error(String name, String why) => DBusMethodErrorResponse('$_interface.$name', [DBusString(why)]);

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface != _interface) return DBusMethodErrorResponse.unknownInterface();
    // Another program could ask for the password in the name of the VPN.
    if (call.sender == null || await service._bus.client.getNameOwner(_nm) != call.sender) return _error('PermissionDenied', 'Only NetworkManager may ask.');
    final v = call.values;
    switch (call.name) {
      case 'GetSecrets':
        if (call.signature != DBusSignature('a{sa{sv}}osasu')) return DBusMethodErrorResponse.invalidArgs();
        final flags = v[4].asUint32();
        // Wi-Fi has its own way; and nobody is disturbed without having asked.
        if (v[2].asString() != 'vpn' || flags & 1 == 0) return _error('NoSecrets', 'Nothing is kept here.');
        final settings = v[0].asDict().map((k, v) => MapEntry(k.asString(), v.asStringVariantDict()));
        final data = settings['vpn']?['data'];
        final hints = v[3].asStringArray().toList();
        const said = 'x-vpn-message:';
        final q = VpnQuestion._(
          v[1].asObjectPath().value,
          settings['connection'].text('id'),
          VpnService.wanted(hints, data is DBusDict ? {for (final e in data.children.entries) if ((e.key, e.value) case (final DBusString k, final DBusString v)) k.value: v.value} : const {}),
          message: hints.where((h) => h.startsWith(said)).firstOrNull?.substring(said.length).trim(),
          again: flags & 2 != 0,
        );
        service._ask(q);
        final got = await q._done.future;
        if (service._question == q) service._ask(null);
        if (got == null) {
          service._refused = true;
          return _error('UserCanceled', 'The person does not want to.');
        }
        return DBusMethodSuccessResponse([
          DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
            const DBusString('vpn'): DBusDict.stringVariant({
              'secrets': DBusDict(DBusSignature('s'), DBusSignature('s'), {for (final e in got.entries) DBusString(e.key): DBusString(e.value)}),
            }),
          }),
        ]);
      case 'CancelGetSecrets':
        if (v.isNotEmpty && v[0] is DBusObjectPath && service._question?.connection == v[0].asObjectPath().value) service._ask(null);
        return DBusMethodSuccessResponse();
      case 'SaveSecrets' || 'DeleteSecrets':
        return DBusMethodSuccessResponse();
    }
    return DBusMethodErrorResponse.unknownMethod();
  }
}
