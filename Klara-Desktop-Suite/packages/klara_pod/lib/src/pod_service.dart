import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'bus_service.dart';

/// An installed AppImage (the bus' AppCatalogItem).
@immutable
class PodApp {
  const PodApp({
    required this.packageId,
    required this.name,
    required this.filePath,
    this.version = '',
    this.iconPath,
    this.comment = '',
    this.categories = const [],
    this.mimeTypes = const [],
    this.instances = const {},
  });

  factory PodApp.fromJson(Map<String, Object?> j) => PodApp(
        packageId: j['package_id'] as String,
        name: j['name'] as String? ?? j['package_id'] as String,
        filePath: j['file_path'] as String? ?? '',
        version: j['version'] as String? ?? '',
        iconPath: j['icon_path'] as String?,
        comment: j['comment'] as String? ?? '',
        categories: [...?(j['categories'] as List?)?.cast<String>()],
        mimeTypes: [...?(j['mime_types'] as List?)?.cast<String>()],
        instances: {for (final i in (j['instances'] as List?) ?? const []) (i as Map)['instance_id'] as String},
      );

  final String packageId;
  final String name;
  final String filePath;
  final String version;

  /// Extracted icon (absolute path), if the image has one.
  final String? iconPath;
  final String comment;
  final List<String> categories;
  final List<String> mimeTypes;

  /// Ids of the running instances.
  final Set<String> instances;

  bool get isRunning => instances.isNotEmpty;

  PodApp _with(Set<String> instances) => PodApp(
      packageId: packageId, name: name, filePath: filePath, version: version, iconPath: iconPath, comment: comment, categories: categories, mimeTypes: mimeTypes, instances: instances);
}

/// An AppImage being copied into Applications.
@immutable
class PodInstall {
  const PodInstall(this.packageId, this.name, this.progress);

  final String packageId;
  final String name;

  /// 0 to 1.
  final double progress;
}

/// The shell's id for an installed AppImage.
String podAppId(String packageId) => 'pod.$packageId';

/// What happened to an app.
sealed class PodEvent {
  const PodEvent(this.packageId);
  final String packageId;
}

/// It is being started: the Dock icon bounces.
class PodStarting extends PodEvent {
  const PodStarting(super.packageId);
}

class PodExited extends PodEvent {
  const PodExited(super.packageId, this.instanceId);
  final String instanceId;
}

/// It did not start; [detail] is the end of its error output.
class PodLaunchFailed extends PodEvent {
  const PodLaunchFailed(super.packageId, this.reason, this.detail);
  final String reason;
  final String detail;
}

class PodRemoved extends PodEvent {
  const PodRemoved(super.packageId);
}

/// Live view of the installed apps. Connects by itself and keeps trying:
/// the shell works (without AppImages) while appd is not there.
class PodService extends ChangeNotifier {
  PodService({DBusClient Function()? connect, Duration retry = const Duration(seconds: 2)}) {
    _bus = BusService('org.klara.Apps1', connect: connect, retry: retry, onUp: _refresh, onDown: _lost, onSignal: _onSignal);
  }

  late final BusService _bus;

  /// Keeps what is told about windows in order.
  Future<void> _windows = Future.value();
  bool _ready = false;
  bool _disposed = false;
  final Map<String, PodApp> _apps = {};
  final Map<String, PodInstall> _installs = {};
  final Set<String> _new = {};
  final StreamController<PodEvent> _events = StreamController.broadcast(sync: true);

  /// appd answers.
  bool get available => _ready;
  List<PodApp> get apps => List.unmodifiable(_apps.values);
  PodApp? app(String packageId) => _apps[packageId];
  PodApp? appAt(String path) {
    for (final a in _apps.values) {
      if (a.filePath == path) return a;
    }
    return null;
  }

  Stream<PodEvent> get events => _events.stream;

  /// Installs in progress, by package id.
  Map<String, PodInstall> get installs => Map.unmodifiable(_installs);

  /// Installed during this session and not opened yet.
  bool isNew(String packageId) => _new.contains(packageId);

  void _lost() {
    if (_disposed) return;
    _installs.clear();
    _ready = false;
    notifyListeners();
  }

  Future<void> _refresh() async {
    try {
      final [list] = await _bus.call('List');
      if (_disposed) return;
      _apps
        ..clear()
        ..addEntries([
          for (final j in (list! as List).cast<Map<String, Object?>>()) PodApp.fromJson(j),
        ].map((a) => MapEntry(a.packageId, a)));
      _ready = true;
      notifyListeners();
    } on BusException catch (e) {
      debugPrint('[Pod] $e'); // it went away again
    }
  }

  void _onSignal(String signal, List<Object?> args) {
    if (_disposed) return;
    switch ((signal, args)) {
      case ('Installing', [final String id, final String name, final int done, final int total]):
        _installs[id] = PodInstall(id, name, total <= 0 ? 0 : (done / total).clamp(0, 1));
        notifyListeners();
      case ('InstallFinished', [final String id, _]):
        _installs.remove(id);
        notifyListeners();
      case ('AppRegistered' || 'AppUpdated', [final Map<String, Object?> j]):
        final app = PodApp.fromJson(j);
        _apps[app.packageId] = app;
        if (signal == 'AppRegistered') _new.add(app.packageId);
        notifyListeners();
      case ('AppRemoved', [final String id]):
        _new.remove(id);
        if (_apps.remove(id) == null) return;
        _events.add(PodRemoved(id));
        notifyListeners();
      case ('Starting', [final String id]):
        if (_new.remove(id)) notifyListeners();
        _events.add(PodStarting(id));
      case ('Bound', [{'package_id': final String id, 'instance_id': final String instance}]):
        final a = _apps[id];
        if (a != null) _apps[id] = a._with({...a.instances, instance});
        notifyListeners();
      case ('Exited', [{'package_id': final String id, 'instance_id': final String instance}]):
        final a = _apps[id];
        if (a != null) _apps[id] = a._with({...a.instances}..remove(instance));
        _events.add(PodExited(id, instance));
        notifyListeners();
      case ('LaunchFailed', [{'package_id': final String id, 'reason': final String reason, 'detail': final String detail}]):
        _events.add(PodLaunchFailed(id, reason, detail));
    }
  }

  /// Starts an instance on this session's Wayland display. Never throws:
  /// every failure is a [PodLaunchFailed] event.
  Future<void> launch(String packageId, {String? uri}) async {
    var reported = false;
    final sub = events.listen((e) => reported |= e is PodLaunchFailed && e.packageId == packageId);
    try {
      await _bus.call('Launch', [
        DBusString(packageId),
        busDict({'uri': uri, 'wayland_display': Platform.environment['WAYLAND_DISPLAY']}),
      ]);
    } on BusException catch (e) {
      // appd announces failed starts itself, before it answers.
      if (!reported && !_disposed) _events.add(PodLaunchFailed(packageId, e.code, e.message));
    } finally {
      await sub.cancel();
    }
  }

  /// Ends all instances: SIGTERM, then SIGKILL after three seconds.
  Future<void> stop(String packageId, {bool force = false}) async {
    try {
      await _bus.call('Stop', [DBusString(packageId), const DBusString(''), DBusBoolean(force)]);
    } on BusException catch (e) {
      if (e.code != 'not_running') debugPrint('[Pod] stop $packageId: $e');
    }
  }

  /// Copies the AppImage at [path] into Applications. Fails with
  /// `already_installed` (details: name, installed_version, new_version)
  /// unless [replace] is set.
  Future<PodApp> install(String path, {bool replace = false}) async =>
      PodApp.fromJson((await _bus.call('Install', [DBusString(path), DBusBoolean(replace)])).single! as Map<String, Object?>);

  Future<void> uninstall(String packageId) async {
    await _bus.call('Uninstall', [DBusString(packageId), const DBusBoolean(false)]);
  }

  /// Tells the session which app a window belongs to.
  void windowOpened(int windowId, {required String packageId, required String instanceId}) =>
      _tell('WindowOpened', [DBusInt64(windowId), DBusString(packageId), DBusString(instanceId)]);

  void windowClosed(int windowId) => _tell('WindowClosed', [DBusInt64(windowId)]);

  void _tell(String method, List<DBusValue> args) =>
      _windows = _windows.then((_) => _bus.call(method, args)).then((_) {}, onError: (Object _) {}); // appd is away: it forgot them all

  @override
  void dispose() {
    _disposed = true;
    _bus.close();
    _events.close();
    super.dispose();
  }
}
