import 'package:flutter/widgets.dart';

import '../applet.dart';
import '../glyphs.dart';
import '../panel.dart';
import '../services/brightness.dart';
import '../services/displays.dart';
import '../services/monitors.dart';
import 'sound.dart';

/// How large everything on the screen is drawn; the compositor does it.
class DisplayScale {
  const DisplayScale({required this.read, required this.write});

  final double Function() read;
  final void Function(double) write;

  static const choices = [1.0, 1.25, 1.5, 1.75, 2.0];
}

/// The screens: how bright they are, and the scale where there is a compositor.
class BrightnessApplet extends AppletBase {
  BrightnessApplet(this.brightness, {this.scale, this.displays, this.monitors}) : super([brightness, ?displays, ?monitors]);

  final BrightnessService brightness;
  final DisplayService? displays;

  /// Those on a cable.
  final MonitorService? monitors;
  final DisplayScale? scale;

  @override
  void onAttached() {
    // Until 0.2 the scale was kept here; now with the displays.
    final v = pref<double>('scale', 0);
    if (scale == null || v == 0) return;
    if (DisplayScale.choices.contains(v)) scale!.write(v);
    setPref('scale', null);
  }

  @override
  String get id => 'brightness';
  @override
  String get name => 'Display';
  @override
  String? get settingsPage => 'displays';
  /// The backlight belongs to a screen that is in use: not under a closed lid.
  bool get _backlight {
    final all = displays?.displays ?? const [];
    return brightness.available && (all.isEmpty || all.any((d) => d.builtIn && d.on));
  }

  /// Every screen that can be set, the one that matters most first.
  List<({String title, double level, Future<void> Function(double) set})> get _screens {
    final external = [...?monitors?.controlled]..sort((a, b) => (b.primary ? 1 : 0) - (a.primary ? 1 : 0));
    return [
      if (_backlight) (title: 'Built-in Display', level: brightness.level, set: brightness.setLevel),
      for (final d in external) (title: d.label, level: monitors!.level(d), set: (v) => monitors!.setLevel(d, v)),
    ];
  }

  @override
  void onOpened() {
    super.onOpened();
    monitors?.refresh();
  }

  @override
  bool get available => _screens.isNotEmpty || scale != null;
  @override
  String? get unavailableReason => 'The brightness of this screen cannot be set.';
  @override
  bool get hasTile => _screens.isNotEmpty;
  @override
  bool get wideTile => true;

  /// The keys are for the built-in screen; without one for all others, each
  /// from where it is.
  void step(int by, {bool showLevel = true}) {
    final all = _screens;
    if (all.isEmpty) return;
    double next(double level) => (((level * 16).round() + by) / 16).clamp(0.0, 1.0);
    if (showLevel) host.showLevel(AppletGlyph.sun, next(all.first.level));
    for (final s in _backlight ? all.take(1) : all) {
      run(() => s.set(next(s.level)));
    }
  }

  @override
  void onScroll(double steps) => step(steps > 0 ? 1 : -1, showLevel: false);

  @override
  Widget buildIcon(BuildContext context, AppletStyle style) => GlyphIcon(AppletGlyph.sun, color: style.color);

  Widget _slider(({String title, double level, Future<void> Function(double) set}) s) =>
      PanelSlider(glyph: AppletGlyph.sun, value: s.level, onChanged: (v) => run(() => s.set(v)));

  @override
  Widget buildTile(BuildContext context, VoidCallback open) => TitledSlider(title: name, onOpen: open, slider: _slider(_screens.first));

  @override
  Widget buildContent(BuildContext context, VoidCallback close) {
    final all = _screens;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final s in all) ...[
        if (all.length > 1) PanelSection(s.title),
        _slider(s),
      ],
      if (scale case final s?) ...[
        const PanelSection('Scale'),
        for (final v in DisplayScale.choices)
          PanelRow(title: '${(v * 100).round()}%', checked: (s.read() - v).abs() < 0.01, onTap: () => s.write(v)),
      ],
    ]);
  }
}
