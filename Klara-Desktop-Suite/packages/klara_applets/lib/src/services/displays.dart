import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'config_file.dart';

@immutable
class DisplayMode {
  const DisplayMode(this.width, this.height, this.mhz);

  final int width;
  final int height;

  /// Thousandths of a picture per second.
  final int mhz;

  String get size => '$width × $height';
  String get rate {
    final hz = mhz / 1000;
    return '${(hz - hz.round()).abs() < 0.05 ? hz.round() : hz.toStringAsFixed(2)} Hz';
  }

  bool sameSize(DisplayMode o) => o.width == width && o.height == height;

  @override
  bool operator ==(Object o) => o is DisplayMode && o.width == width && o.height == height && o.mhz == mhz;
  @override
  int get hashCode => Object.hash(width, height, mhz);
}

/// One monitor.
@immutable
class Display {
  const Display({
    required this.name,
    this.monitor = '',
    this.builtIn = false,
    this.on = true,
    this.primary = false,
    this.rect = Rect.zero,
    this.scale = 1,
    this.transform = 0,
    this.mode = const DisplayMode(0, 0, 0),
    this.modes = const [],
  });

  /// Its connector, "HDMI-A-1".
  final String name;

  /// Maker, model and serial number.
  final String monitor;
  final bool builtIn;
  final bool on;
  final bool primary;

  /// Its part of the desktop, in logical pixels.
  final Rect rect;
  final double scale;

  /// Quarter turns; 4 and more are mirrored (`wl_output_transform`).
  final int transform;
  final DisplayMode mode;

  /// Largest first. Empty when nested in another desktop.
  final List<DisplayMode> modes;

  String get label => builtIn ? 'Built-in Display' : (monitor.isEmpty || monitor == name ? name : monitor);

  /// How much room the desktop has on it.
  Size get logicalSize {
    final w = (mode.width / scale).floorToDouble(), h = (mode.height / scale).floorToDouble();
    return transform.isOdd ? Size(h, w) : Size(w, h);
  }

  Display copyWith({bool? on, bool? primary, Rect? rect, double? scale, int? transform, DisplayMode? mode}) => Display(
        name: name,
        monitor: monitor,
        builtIn: builtIn,
        on: on ?? this.on,
        primary: primary ?? this.primary,
        rect: rect ?? this.rect,
        scale: scale ?? this.scale,
        transform: transform ?? this.transform,
        mode: mode ?? this.mode,
        modes: modes,
      );

  static Display? fromJson(Object? j) {
    if (j is! Map || j['name'] is! String) return null;
    double n(String k) => (j[k] as num?)?.toDouble() ?? 0;
    final modes = {
      for (final m in (j['modes'] as List? ?? const []).whereType<List<Object?>>())
        if (m.length == 3) DisplayMode((m[0]! as num).toInt(), (m[1]! as num).toInt(), (m[2]! as num).toInt()),
    }.toList()
      ..sort((a, b) {
        final size = (b.width * b.height).compareTo(a.width * a.height);
        return size != 0 ? size : b.mhz.compareTo(a.mhz);
      });
    return Display(
      name: j['name'] as String,
      monitor: j['monitor'] as String? ?? '',
      builtIn: j['builtIn'] == true,
      on: j['on'] == true,
      primary: j['primary'] == true,
      rect: Rect.fromLTWH(n('x'), n('y'), n('w'), n('h')),
      scale: n('scale') > 0 ? n('scale') : 1,
      transform: n('transform').toInt(),
      mode: DisplayMode(n('width').toInt(), n('height').toInt(), n('mhz').toInt()),
      modes: modes,
    );
  }

  Map<String, Object?> _config() => {
        'on': on,
        'primary': primary,
        'x': rect.left.round(),
        'y': rect.top.round(),
        'scale': scale,
        'transform': transform,
        'width': mode.width,
        'height': mode.height,
        'mhz': mode.mhz,
      };
}

/// The monitors: how they stand to each other and what each shows. The
/// compositor does the work; this decides, and remembers it for each set of
/// monitors that was ever connected (at the desk, at home).
class DisplayService extends ChangeNotifier {
  DisplayService({required this.configure, File? file}) : _file = file ?? klaraConfigFile('displays.json') {
    _saved = readConfig(_file);
  }

  static const scales = [1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];

  final Future<bool> Function(Map<String, Object?> config) configure;
  final File _file;
  late final Map<String, Object?> _saved;

  List<Display> _displays = const [];
  bool _mirror = false;
  String _set = '';
  double? _scaleBefore;

  List<Display> get displays => _displays;

  /// All show the same.
  bool get mirror => _mirror;

  /// Null before the compositor told of any.
  Display? get primary => _displays.where((d) => d.primary).firstOrNull ?? _displays.firstOrNull;

  // ── from the compositor ──────────────────────────────────────────────────

  void screensChanged(Map<String, Object?> j) {
    _displays = [for (final s in j['screens'] as List? ?? const []) ?Display.fromJson(s)];
    _mirror = j['mirror'] == true;
    final keys = _keys(), set = (keys.values.toList()..sort()).join(' | ');
    if (set.isNotEmpty && set != _set) {
      // Other monitors than before: as they were left the last time.
      _set = set;
      if (_remembered(keys) case final config?) {
        configure(config);
      } else if (_scaleBefore case final v?) {
        setScale(v);
      }
    }
    _scaleBefore = null;
    notifyListeners();
  }

  /// Connector → what to remember the monitor by. Two of a kind without
  /// serial numbers can only be told apart by the connector.
  Map<String, String> _keys() => {
        for (final d in _displays) d.name: _displays.where((o) => o.monitor == d.monitor).length > 1 ? '${d.monitor} @${d.name}' : d.monitor,
      };

  Map<String, Object?>? _remembered(Map<String, String> keys) {
    final s = _saved[_set];
    if (s is! Map || s['screens'] is! Map) return null;
    final screens = s['screens'] as Map;
    final list = [
      for (final e in keys.entries)
        if (screens[e.value] case final Map<Object?, Object?> m) {...m.cast<String, Object?>(), 'name': e.key},
    ];
    if (!list.any((m) => m['on'] == true)) return null;
    return {'mirror': s['mirror'] == true, 'screens': list};
  }

  // ── changes ──────────────────────────────────────────────────────────────

  static Map<String, Object?> _config(List<Display> list, bool mirror) => {
        'mirror': mirror,
        'screens': [for (final d in list) {'name': d.name, ...d._config()}],
      };

  /// Shows [next]. It is only remembered with [keep]; false if a monitor
  /// cannot do it.
  Future<bool> show(List<Display> next, {bool? mirror}) => configure(_config(next, mirror ?? _mirror));

  /// Remembers how things are now.
  void keep() {
    if (_set.isEmpty) return;
    final keys = _keys();
    _saved[_set] = {
      'mirror': _mirror,
      'screens': {for (final d in _displays) keys[d.name]!: d._config()},
    };
    writeConfig(_file, _saved);
  }

  /// [show] and [keep], for what cannot leave the screen dark.
  Future<bool> change(List<Display> next) async {
    final ok = await show(next);
    if (ok) keep();
    return ok;
  }

  /// The list with [d] in place of the one of the same name. Its size may be
  /// another, so the rest moves up to it.
  List<Display> replaced(Display d) {
    final list = [
      for (final o in _displays)
        o.name == d.name
            ? d
            : d.primary
                ? o.copyWith(primary: false)
                : o,
    ];
    if (!list.any((o) => o.primary && o.on)) {
      final i = list.indexWhere((o) => o.on);
      if (i >= 0) {
        for (var k = 0; k < list.length; k++) {
          list[k] = list[k].copyWith(primary: k == i);
        }
      }
    }
    return tidy(list);
  }

  /// Scale of the primary display.
  Future<void> setScale(double v) async {
    final p = primary;
    if (p == null) {
      _scaleBefore = v; // when they are known
      return;
    }
    if ((p.scale - v).abs() > 0.001) await change(replaced(p.copyWith(scale: v)));
  }

  /// [d] dropped at [to], next to the others.
  List<Display> moved(Display d, Offset to) {
    final others = [for (final o in _displays) if (o.on && o.name != d.name) o.rect];
    final r = beside(to & d.logicalSize, others);
    return [for (final o in _displays) o.name == d.name ? o.copyWith(rect: r) : o];
  }

  /// Puts those that are on edge to edge, close to where they are.
  static List<Display> tidy(List<Display> list) {
    final on = [for (final d in list) if (d.on) d];
    if (on.isEmpty) return list;
    final first = on.firstWhere((d) => d.primary, orElse: () => on.first);
    final placed = {first.name: first.rect.topLeft & first.logicalSize};
    final rest = [for (final d in on) if (d != first) d]
      ..sort((a, b) => (a.rect.center - first.rect.center).distance.compareTo((b.rect.center - first.rect.center).distance));
    for (final d in rest) {
      // One that was off has no place yet: to the right.
      final at = d.rect.isEmpty ? Offset(placed.values.map((r) => r.right).reduce(math.max), first.rect.top) : d.rect.topLeft;
      placed[d.name] = beside(at & d.logicalSize, placed.values);
    }
    return [for (final d in list) placed[d.name] == null ? d : d.copyWith(rect: placed[d.name])];
  }

  /// The place nearest to [r] where it touches one of [others] along an edge
  /// and lies over none.
  static Rect beside(Rect r, Iterable<Rect> others) {
    if (others.isEmpty) return Offset.zero & r.size;
    const least = 60.0, magnet = 48.0;
    double along(double v, double size, double lo, double hi) {
      if ((v - lo).abs() < magnet) return lo;
      if ((v + size - hi).abs() < magnet) return hi - size;
      return v.clamp(lo - size + least, hi - least);
    }

    Rect? best;
    var distance = double.infinity;
    for (final o in others) {
      final x = along(r.left, r.width, o.left, o.right), y = along(r.top, r.height, o.top, o.bottom);
      for (final at in [Offset(o.right, y), Offset(o.left - r.width, y), Offset(x, o.bottom), Offset(x, o.top - r.height)]) {
        final c = Offset(at.dx.roundToDouble(), at.dy.roundToDouble()) & r.size;
        if (others.any((p) => p.deflate(0.5).overlaps(c))) continue;
        final d = (c.topLeft - r.topLeft).distance;
        if (d < distance) {
          distance = d;
          best = c;
        }
      }
    }
    // Enclosed from all sides: to the right of everything.
    return best ?? Offset(others.map((o) => o.right).reduce(math.max), others.first.top) & r.size;
  }
}
