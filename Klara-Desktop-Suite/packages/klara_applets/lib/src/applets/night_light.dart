import 'package:flutter/widgets.dart';
import 'package:klara_ui/klara_ui.dart';

import '../applet.dart';
import '../glyphs.dart';
import '../panel.dart';
import '../services/night_light.dart';
import '../settings.dart';

/// Warm colours in the evening.
class NightLightApplet extends AppletBase {
  NightLightApplet(this._night) : super([_night]);

  final NightLightService _night;

  @override
  String get id => 'night_light';
  @override
  String get name => 'Night Light';
  @override
  AppletShow get defaultShow => AppletShow.whenActive;
  @override
  bool get available => _night.available;
  @override
  String? get unavailableReason => NightLightSettings.unavailable;
  @override
  bool get active => _night.on;
  @override
  bool get hasTile => true;
  @override
  String? get settingsPage => 'displays';

  String get _subtitle => _night.scheduled
      ? (_night.on ? 'Until ${nightLightTime(_night.to)}' : 'From ${nightLightTime(_night.from)}')
      : (_night.on ? 'On' : 'Off');

  @override
  (bool, ValueChanged<bool>)? get mainSwitch => (_night.on, (v) => _night.on = v);

  @override
  Widget buildIcon(BuildContext context, AppletStyle style) => GlyphIcon(AppletGlyph.nightLight, color: style.color);

  @override
  Widget buildTile(BuildContext context, VoidCallback open) =>
      PanelTile(glyph: AppletGlyph.nightLight, on: _night.on, title: name, subtitle: _subtitle, onToggle: () => _night.on = !_night.on, onOpen: open);

  @override
  Widget buildContent(BuildContext context, VoidCallback close) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PanelSection('Warmth'),
        PanelSlider(glyph: AppletGlyph.nightLight, value: _night.warmth, onChanged: (v) => _night.warmth = v),
        if (_night.scheduled) PanelNote('From ${nightLightTime(_night.from)} to ${nightLightTime(_night.to)}.'),
      ]);
}

/// Minutes after midnight as 20:00.
String nightLightTime(int m) => '${'${m ~/ 60}'.padLeft(2, '0')}:${'${m % 60}'.padLeft(2, '0')}';

/// Its part of the Displays page.
class NightLightSettings extends StatelessWidget {
  const NightLightSettings({super.key, required this.service});

  final NightLightService service;

  static const unavailable = 'This screen cannot change its colours.';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: service,
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SettingsTitle('Night Light'),
          if (!service.available)
            const SettingsNote(unavailable)
          else ...[
            SettingsGroup(children: [
              SettingsRow('Warm colours', KlaraSwitch(value: service.on, onChanged: (v) => service.on = v), hint: 'Less blue light, easier on the eyes in the evening.'),
              SettingsRow('Warmth', SizedBox(width: 180, child: PanelSlider(glyph: AppletGlyph.nightLight, value: service.warmth, onChanged: (v) => service.warmth = v))),
              SettingsRow('On a schedule', KlaraSwitch(value: service.scheduled, onChanged: (v) => service.scheduled = v)),
              if (service.scheduled) ...[
                SettingsRow('From', _time(context, service.from, (v) => service.from = v)),
                SettingsRow('To', _time(context, service.to, (v) => service.to = v)),
              ],
            ]),
            if (service.scheduled) const SettingsNote('What you switch by hand stays until the schedule turns the next time.'),
          ],
        ]),
      );

  Widget _time(BuildContext context, int at, ValueChanged<int> set) => Row(mainAxisSize: MainAxisSize.min, children: [
        KlaraIconButton('−', onTap: () => set(at - 30)),
        SizedBox(width: 48, child: Text(nightLightTime(at), textAlign: TextAlign.center, style: uiText(context))),
        KlaraIconButton('+', onTap: () => set(at + 30)),
      ]);
}
