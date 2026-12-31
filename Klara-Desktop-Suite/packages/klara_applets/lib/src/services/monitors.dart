import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'displays.dart';

/// Whether the brightness of an external monitor can be set.
enum MonitorReach { looking, ok, noProgram, noAnswer }

class _Monitor {
  MonitorReach reach = MonitorReach.looking;
  int? bus;
  int max = 100;
  int now = 0;
  int? wanted;
  bool busy = false;
  Timer? retry;
}

/// Runs `ddcutil` with the arguments.
typedef DdcRun = Future<ProcessResult> Function(List<String> args);

/// The brightness of external monitors, which they keep themselves. They are
/// asked over the cable (DDC/CI) by `ddcutil`; one question takes about a
/// tenth of a second, and many monitors have it switched off in their menu.
class MonitorService extends ChangeNotifier {
  MonitorService(this._displays, {DdcRun? run, String sysfs = '/sys/class/drm', this.patience = const [Duration(seconds: 2), Duration(seconds: 6)]})
      : _run = run ?? _ddcutil,
        _root = Directory(sysfs) {
    _displays.addListener(_follow);
    _follow();
  }

  final DisplayService _displays;
  final DdcRun _run;
  final Directory _root;

  /// A monitor that was just connected does not answer at once.
  final List<Duration> patience;
  final Map<String, _Monitor> _all = {};
  bool _disposed = false;

  static Future<ProcessResult> _ddcutil(List<String> args) => Process.run('ddcutil', args).timeout(const Duration(seconds: 15));

  /// Null for a display that is not an external monitor.
  MonitorReach? reach(Display d) => _all[d.name]?.reach;

  /// The external monitors whose brightness can be set.
  List<Display> get controlled => [for (final d in _displays.displays) if (reach(d) == MonitorReach.ok) d];

  /// 0..1
  double level(Display d) => switch (_all[d.name]) { final m? => m.now / m.max, _ => 0 };

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _follow() {
    // Off ones do not answer. The monitor counts too: another one may come
    // at the same connector.
    final now = {for (final d in _displays.displays) if (d.on && !d.builtIn) d.name: '${d.name} ${d.monitor}'};
    for (final name in [..._all.keys]) {
      if (now[name] == _ids[name]) continue;
      _all.remove(name)?.retry?.cancel();
      _ids.remove(name);
    }
    for (final MapEntry(key: name, value: id) in now.entries) {
      if (_all.containsKey(name)) continue;
      _ids[name] = id;
      final m = _all[name] = _Monitor();
      unawaited(_find(name, m));
    }
  }

  final Map<String, String> _ids = {};

  bool _gone(String name, _Monitor m) => _disposed || _all[name] != m;

  Future<void> _find(String name, _Monitor m, [int attempt = 0]) async {
    try {
      m.bus ??= await _bus(name);
      if (_gone(name, m)) return;
      if (m.bus != null) await _read(m);
    } on ProcessException {
      m.reach = MonitorReach.noProgram;
    } on TimeoutException {
      // Like no answer.
    }
    if (_gone(name, m)) return;
    if (m.reach == MonitorReach.looking) {
      if (m.bus != null && attempt < patience.length) {
        m.retry = Timer(patience[attempt], () => _find(name, m, attempt + 1));
        return;
      }
      m.reach = MonitorReach.noAnswer;
    }
    _changed();
  }

  /// The number of the I2C bus that leads to the monitor at [connector].
  Future<int?> _bus(String connector) async {
    final i2c = RegExp(r'^i2c-(\d+)$');
    int? number(String path) => int.tryParse(i2c.firstMatch(path.split('/').last)?[1] ?? '');
    var connected = false;
    try {
      for (final e in _root.listSync()) {
        if (!RegExp('^card\\d+-${RegExp.escape(connector)}\$').hasMatch(e.path.split('/').last)) continue;
        if (File('${e.path}/status').readAsStringSync().trim() != 'connected') continue;
        connected = true;
        // DisplayPort has its own. `ddc` comes second: with some drivers it
        // is the bus of an HDMI adapter in the same socket.
        for (final c in Directory(e.path).listSync(followLinks: false)) {
          if (number(c.path) case final n?) return n;
        }
        final ddc = Link('${e.path}/ddc');
        if (ddc.existsSync()) {
          if (number(ddc.resolveSymbolicLinksSync()) case final n?) return n;
        }
      }
    } on FileSystemException {
      // It was just pulled out.
    }
    if (!connected) return null;
    // The driver does not tell (NVIDIA): ddcutil finds it by trying them all.
    final r = await _run(const ['detect', '--terse']);
    int? bus;
    for (final line in '${r.stdout}'.split('\n')) {
      if (RegExp(r'I2C bus:\s*/dev/i2c-(\d+)').firstMatch(line) case final x?) bus = int.parse(x[1]!);
      if (RegExp(r'DRM.connector:\s*card\d+-(\S+)').firstMatch(line)?[1] == connector) return bus;
    }
    return null;
  }

  static const _brightness = '10'; // of the VESA control set, hexadecimal

  Future<void> _read(_Monitor m) async {
    if (m.busy) return;
    m.busy = true;
    try {
      final r = await _run(['--bus', '${m.bus}', 'getvcp', _brightness, '--terse']);
      final x = RegExp(r'^VCP 10 C (\d+) (\d+)', multiLine: true).firstMatch('${r.stdout}');
      final max = int.parse(x?[2] ?? '0');
      if (max <= 0) return;
      m
        ..max = max
        ..now = int.parse(x![1]!).clamp(0, max)
        ..reach = MonitorReach.ok;
    } finally {
      m.busy = false;
      // The slider was moved meanwhile.
      if (m.wanted != null) unawaited(_send(m));
    }
  }

  /// Asks again: monitors do not tell when their own buttons are used.
  Future<void> refresh() async {
    await Future.wait([
      for (final m in _all.values)
        if (m.reach == MonitorReach.ok) _read(m).catchError((Object e) => debugPrint('[Monitors] $e')),
    ]);
    _changed();
  }

  Future<void> setLevel(Display d, double v) async {
    final m = _all[d.name];
    if (m == null || m.reach != MonitorReach.ok) return;
    m.wanted = m.now = (v.clamp(0.0, 1.0) * m.max).round();
    _changed();
    if (!m.busy) await _send(m);
  }

  /// A slider moves faster than the cable: sends the latest, skips the rest.
  Future<void> _send(_Monitor m) async {
    m.busy = true;
    var failed = false;
    try {
      while (m.wanted != null && !_disposed) {
        final n = m.wanted!;
        m.wanted = null;
        m.now = n;
        final r = await _run(['--bus', '${m.bus}', 'setvcp', _brightness, '$n', '--noverify']);
        failed = r.exitCode != 0;
        if (failed) debugPrint('[Monitors] ${'${r.stdout}${r.stderr}'.trim()}');
      }
    } on Exception catch (e) {
      failed = true;
      debugPrint('[Monitors] $e');
    } finally {
      m.busy = false;
    }
    if (!failed || _disposed) return;
    // Show what it really has.
    await _read(m).catchError((Object e) => debugPrint('[Monitors] $e'));
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    _displays.removeListener(_follow);
    for (final m in _all.values) {
      m.retry?.cancel();
    }
    super.dispose();
  }
}
