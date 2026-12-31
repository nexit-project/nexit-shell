import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:klara_pod/klara_pod.dart';

import 'account.dart';

enum PowerAction { sleep, restart, shutdown }

/// Something asks for a password to make changes to the system (polkit).
@immutable
class AuthRequest {
  const AuthRequest({required this.id, required this.message, required this.user, required this.realName, this.action = ''});

  factory AuthRequest.fromJson(Map<String, Object?> j) => AuthRequest(
        id: j['id'] as String,
        action: j['action'] as String? ?? '',
        message: j['message'] as String? ?? '',
        user: j['user'] as String? ?? '',
        realName: j['real_name'] as String? ?? '',
      );

  final String id;

  /// polkit's action id, e.g. `org.freedesktop.login1.reboot`.
  final String action;
  final String message;
  final String user;
  final String realName;
}

/// The shell's view of sessiond. Connects by itself and keeps trying.
/// Requests throw [BusException]; its message is fit for showing.
class SessionService extends ChangeNotifier {
  SessionService({DBusClient Function()? connect, Duration retry = const Duration(seconds: 2)}) {
    _bus = BusService('org.klara.Session1', connect: connect, retry: retry, onUp: _refresh, onDown: _lost, onSignal: _onSignal);
  }

  late final BusService _bus;
  bool _ready = false;
  bool _disposed = false;

  Account? _account;
  Map<String, bool> _can = const {};
  List<Account> _accounts = const [];
  bool _canEdit = false;
  final List<AuthRequest> _auth = [];

  /// logind, a lid or sleep wants the screen locked.
  VoidCallback? onLockRequested;

  /// Unlocked from outside (`loginctl unlock-session`).
  VoidCallback? onUnlocked;

  bool get available => _ready;
  Account? get account => _account;
  List<Account> get accounts => _accounts;

  /// Accounts can be changed (AccountsService is installed).
  bool get canEditAccounts => _canEdit;
  bool can(PowerAction a) => _can[a.name] ?? false;

  /// Open password questions, oldest first.
  List<AuthRequest> get authRequests => List.unmodifiable(_auth);

  void _lost() {
    if (_disposed) return;
    _ready = false;
    _auth.clear();
    notifyListeners();
  }

  Future<void> _refresh() async {
    try {
      final (infoReply, listReply) = await (_bus.call('Info'), _bus.call('ListAccounts')).wait;
      if (_disposed) return;
      final info = infoReply.single! as Map<String, Object?>;
      final me = info['account'] as Map<String, Object?>?;
      _account = me == null ? null : Account.fromJson(me);
      _can = ((info['can'] as Map?) ?? const {}).cast<String, bool>();
      _auth
        ..clear()
        ..addAll([for (final a in (info['auth'] as List?) ?? const []) AuthRequest.fromJson(a as Map<String, Object?>)]);
      _accounts = [for (final a in listReply[0]! as List) Account.fromJson(a as Map<String, Object?>)];
      _canEdit = listReply[1] == true;
      _ready = true;
      notifyListeners();
    } on ParallelWaitError catch (e) {
      debugPrint('[Session] $e'); // it went away again
    }
  }

  void _onSignal(String signal, List<Object?> args) {
    if (_disposed) return;
    switch ((signal, args)) {
      case ('AccountsChanged', _):
        _refresh();
      case ('LockRequested', _):
        onLockRequested?.call();
      case ('Unlocked', _):
        onUnlocked?.call();
      case ('AuthRequested', [final Map<String, Object?> j]):
        final a = AuthRequest.fromJson(j);
        if (!_auth.any((x) => x.id == a.id)) _auth.add(a);
        notifyListeners();
      case ('AuthFinished', [final String id]):
        _auth.removeWhere((a) => a.id == id);
        notifyListeners();
    }
  }

  /// Tells the system that the screen is covered now.
  Future<void> locked() async {
    await _bus.call('Lock');
  }

  /// Checks my password; completes when it is right.
  Future<void> unlock(String password) async {
    await _bus.callWithSecrets('Unlock', [password]);
  }

  Future<void> power(PowerAction a) async {
    await _bus.call('Power', [DBusString(a.name)]);
  }

  Future<void> answerAuth(AuthRequest a, String password) async {
    await _bus.callWithSecrets('Authenticate', [password], [DBusString(a.id)]);
  }
  Future<void> cancelAuth(AuthRequest a) async {
    await _bus.call('CancelAuthentication', [DBusString(a.id)]);
  }

  Future<void> updateAccount(String userName, {String? realName, String? icon, bool? admin, bool? autoLogin}) async {
    await _bus.call('UpdateAccount', [DBusString(userName), busDict({'real_name': realName, 'icon': icon, 'admin': admin, 'auto_login': autoLogin})]);
  }

  /// [old] is needed for my own account.
  Future<void> setPassword(String userName, {String old = '', required String password}) async {
    await _bus.callWithSecrets('SetPassword', [old, password], [DBusString(userName)]);
  }

  Future<void> createAccount({required String userName, required String realName, required String password, bool admin = false}) async {
    await _bus.callWithSecrets('CreateAccount', [password], [DBusString(userName), DBusString(realName), DBusBoolean(admin)]);
  }

  Future<void> deleteAccount(String userName, {required bool deleteFiles}) async {
    await _bus.call('DeleteAccount', [DBusString(userName), DBusBoolean(deleteFiles)]);
  }

  @override
  void dispose() {
    _disposed = true;
    _bus.close();
    super.dispose();
  }
}
