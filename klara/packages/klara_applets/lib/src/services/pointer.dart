import 'dart:io';

import 'package:flutter/foundation.dart';

import 'config_file.dart';

/// How a mouse or a touchpad behaves. Some of it is only for touchpads.
@immutable
class PointerSettings {
  const PointerSettings({
    this.speed = 0,
    this.flat = false,
    this.natural = false,
    this.leftHanded = false,
    this.tap = true,
    this.tapDrag = true,
    this.whileTyping = false,
    this.clickFingers = true,
  });

  /// -1..1, 0 is as the device comes.
  final double speed;

  /// The pointer goes as far as the hand, however fast.
  final bool flat;

  /// The content follows the fingers.
  final bool natural;
  final bool leftHanded;
  final bool tap;
  final bool tapDrag;

  /// The touchpad works while keys are pressed.
  final bool whileTyping;

  /// A click with two fingers is the right button; else the corner is.
  final bool clickFingers;

  PointerSettings copyWith({double? speed, bool? flat, bool? natural, bool? leftHanded, bool? tap, bool? tapDrag, bool? whileTyping, bool? clickFingers}) => PointerSettings(
        speed: speed ?? this.speed,
        flat: flat ?? this.flat,
        natural: natural ?? this.natural,
        leftHanded: leftHanded ?? this.leftHanded,
        tap: tap ?? this.tap,
        tapDrag: tapDrag ?? this.tapDrag,
        whileTyping: whileTyping ?? this.whileTyping,
        clickFingers: clickFingers ?? this.clickFingers,
      );

  Map<String, Object?> toJson() => {
        'speed': speed,
        'flat': flat,
        'natural': natural,
        'leftHanded': leftHanded,
        'tap': tap,
        'tapDrag': tapDrag,
        'whileTyping': whileTyping,
        'clickFingers': clickFingers,
      };

  PointerSettings read(Object? j) {
    if (j is! Map) return this;
    bool? flag(String k) => j[k] is bool ? j[k] as bool : null;
    final speed = j['speed'];
    return copyWith(
      speed: speed is num ? speed.toDouble().clamp(-1.0, 1.0) : null,
      flat: flag('flat'),
      natural: flag('natural'),
      leftHanded: flag('leftHanded'),
      tap: flag('tap'),
      tapDrag: flag('tapDrag'),
      whileTyping: flag('whileTyping'),
      clickFingers: flag('clickFingers'),
    );
  }
}

/// Mice and touchpads. The compositor does the work; this decides and
/// remembers.
class PointerService extends ChangeNotifier {
  PointerService({required this.configure, File? file}) : _file = file ?? klaraConfigFile('pointer.json') {
    final j = readConfig(_file);
    _mouse = _mouse.read(j['mouse']);
    _touchpad = _touchpad.read(j['touchpad']);
    _apply();
  }

  /// Null when there is no compositor to tell.
  final void Function(Map<String, Object?> config)? configure;
  final File _file;

  PointerSettings _mouse = const PointerSettings();
  PointerSettings _touchpad = const PointerSettings(natural: true);
  bool _hasMouse = false, _hasTouchpad = false;

  PointerSettings get mouse => _mouse;
  set mouse(PointerSettings v) {
    _mouse = v;
    _changed();
  }

  PointerSettings get touchpad => _touchpad;
  set touchpad(PointerSettings v) {
    _touchpad = v;
    _changed();
  }

  bool get available => configure != null;
  bool get hasMouse => _hasMouse;
  bool get hasTouchpad => _hasTouchpad;

  /// From the compositor: what is plugged in.
  void devicesChanged(Map<String, Object?> present) {
    _hasMouse = present['mouse'] == true;
    _hasTouchpad = present['touchpad'] == true;
    notifyListeners();
  }

  Map<String, Object?> get _config => {'mouse': _mouse.toJson(), 'touchpad': _touchpad.toJson()};

  void _apply() => configure?.call(_config);

  void _changed() {
    writeConfig(_file, _config);
    _apply();
    notifyListeners();
  }
}
