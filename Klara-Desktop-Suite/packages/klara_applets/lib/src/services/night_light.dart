import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'config_file.dart';

/// Warm colours on the screens in the evening. The compositor shows them;
/// this decides when and how warm, and remembers it.
class NightLightService extends ChangeNotifier {
  NightLightService({this.configure, File? file, DateTime Function()? now, this.fade = const Duration(milliseconds: 1200)})
      : _file = file ?? klaraConfigFile('nightlight.json'),
        _now = now ?? DateTime.now {
    if (configure == null) return;
    final j = readConfig(_file);
    int minutes(String k, int fallback) => j[k] is int ? (j[k] as int) % day : fallback;
    _on = j['on'] == true;
    _scheduled = j['scheduled'] == true;
    _from = minutes('from', _from);
    _to = minutes('to', _to);
    if (j['warmth'] case final num w) _warmth = w.toDouble().clamp(0.0, 1.0);
    // What was chosen by hand counts until the schedule turns the next time.
    _night = j['night'] == true;
    _follow();
    _shown = _target;
    _send();
  }

  /// Minutes of a day.
  static const day = 24 * 60;

  /// Tells the screens how much of red, green and blue to show; false if they
  /// cannot. Null when there is no compositor.
  final Future<bool> Function(double r, double g, double b)? configure;
  final File _file;
  final DateTime Function() _now;
  final Duration fade;

  bool _available = false;
  bool _on = false, _scheduled = false, _night = false;
  int _from = 20 * 60, _to = 7 * 60;
  double _warmth = 0.5;

  /// How warm it is right now, on the way to [_target].
  double _shown = 0;
  Timer? _clock, _fading;
  bool _disposed = false;

  /// A screen here can do it.
  bool get available => _available;

  bool get on => _on;
  set on(bool v) {
    if (v == _on) return;
    _on = v;
    _changed(faded: true);
  }

  /// On at [from], off at [to].
  bool get scheduled => _scheduled;
  set scheduled(bool v) {
    if (v == _scheduled) return;
    _scheduled = v;
    if (v) _on = _night = _isNight;
    _follow();
    _changed(faded: true);
  }

  /// Minutes after midnight.
  int get from => _from;
  set from(int v) => _times(v, _to);
  int get to => _to;
  set to(int v) => _times(_from, v);

  void _times(int from, int to) {
    _from = from % day;
    _to = to % day;
    if (_scheduled) _on = _night = _isNight;
    _changed(faded: true);
  }

  /// 0..1
  double get warmth => _warmth;
  set warmth(double v) {
    _warmth = v.clamp(0.0, 1.0);
    _changed();
  }

  bool get _isNight {
    final t = _now(), m = t.hour * 60 + t.minute;
    return _from <= _to ? m >= _from && m < _to : m >= _from || m < _to;
  }

  /// Looks at the clock while there is a schedule. Often, rather than at the
  /// right moment: the computer may sleep, the clock may be set.
  void _follow() {
    _clock?.cancel();
    if (!_scheduled) return;
    _turn();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_turn()) _changed(faded: true);
    });
  }

  bool _turn() {
    if (_isNight == _night) return false;
    _on = _night = !_night;
    return true;
  }

  double get _target => _on ? 0.15 + 0.85 * _warmth : 0;

  void _changed({bool faded = false}) {
    if (configure == null) return;
    writeConfig(_file, {'on': _on, 'scheduled': _scheduled, 'from': _from, 'to': _to, 'warmth': _warmth, 'night': _night});
    _fading?.cancel();
    if (faded && fade > Duration.zero) {
      const step = Duration(milliseconds: 40);
      final steps = math.max(1, fade.inMilliseconds ~/ step.inMilliseconds), begin = _shown;
      var i = 0;
      _fading = Timer.periodic(step, (t) {
        if (++i >= steps) t.cancel();
        _shown = begin + (_target - begin) * i / steps;
        _send();
      });
    } else {
      _shown = _target;
      _send();
    }
    notifyListeners();
  }

  /// A monitor came or went: it may be the first that can do it.
  void screensChanged() => _send();

  Future<void> _send() async {
    final (r, g, b) = colours(6500 - 4000 * _shown);
    final ok = await configure?.call(r, g, b) ?? false;
    if (ok == _available || _disposed) return;
    _available = ok;
    notifyListeners();
  }

  /// What white is at a colour temperature in kelvin, 6500 being plain white.
  /// Tanner Helland's fit of the black body.
  static (double, double, double) colours(double kelvin) {
    final t = kelvin.clamp(1900.0, 6500.0) / 100;
    double green(double t) => 0.39008157876901960784 * math.log(t) - 0.63184144378862745098;
    double blue(double t) => t <= 19 ? 0 : 0.54320678911019607843 * math.log(t - 10) - 1.19625408914;
    return (1, (green(t) / green(65)).clamp(0.0, 1.0), (blue(t) / blue(65)).clamp(0.0, 1.0));
  }

  @override
  void dispose() {
    _disposed = true;
    _clock?.cancel();
    _fading?.cancel();
    super.dispose();
  }
}
