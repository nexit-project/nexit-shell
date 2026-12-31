import 'package:flutter/widgets.dart';
import 'package:klara_ui/klara_ui.dart';

import '../services/pointer.dart';

/// "Mouse & Touchpad" in Klara Settings.
class PointerPage extends StatelessWidget {
  const PointerPage({super.key, required this.service});

  final PointerService service;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: service,
        builder: (context, _) {
          final s = service, m = s.mouse, t = s.touchpad;
          Widget flag(String label, bool value, ValueChanged<bool> set, {String? hint}) => SettingsRow(label, KlaraSwitch(value: value, onChanged: s.available ? set : null), hint: hint);
          Widget speed(PointerSettings p, ValueChanged<PointerSettings> set) => SettingsRow(
                'Pointer speed',
                KlaraSlider(value: (p.speed + 1) / 2, onChanged: s.available ? (v) => set(p.copyWith(speed: v * 2 - 1)) : null),
              );
          // Without any of them (a tablet, a test) both are there to look at.
          final none = !s.hasMouse && !s.hasTouchpad;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!s.available) const SettingsNote('Klara runs in a window: mouse and touchpad are those of the desktop around it.'),
            if (s.hasTouchpad || none) ...[
              const SettingsTitle('Touchpad'),
              SettingsGroup(children: [
                speed(t, (v) => s.touchpad = v),
                flag('Tap to click', t.tap, (v) => s.touchpad = t.copyWith(tap: v), hint: 'Two fingers: right button. Three: middle button.'),
                if (t.tap) flag('Tap and drag', t.tapDrag, (v) => s.touchpad = t.copyWith(tapDrag: v), hint: 'Tap, then touch again and move.'),
                flag('Natural scrolling', t.natural, (v) => s.touchpad = t.copyWith(natural: v), hint: 'The content follows your fingers.'),
              ]),
              SettingsGroup(children: [
                SettingsRow(
                  'Right button',
                  KlaraChoice(
                    value: t.clickFingers,
                    choices: const {true: 'Press with two fingers', false: 'Press in the right corner'},
                    onChanged: s.available ? (bool v) => s.touchpad = t.copyWith(clickFingers: v) : null,
                  ),
                ),
                flag('Use while typing', t.whileTyping, (v) => s.touchpad = t.copyWith(whileTyping: v), hint: 'Off: a palm on the touchpad does not move the pointer.'),
                flag('Left-handed', t.leftHanded, (v) => s.touchpad = t.copyWith(leftHanded: v)),
              ]),
              const SettingsNote('Three fingers left or right: the next Workspace. Up: Overview. Down: the windows of the app.'),
            ],
            if (s.hasMouse || none) ...[
              const SettingsTitle('Mouse'),
              SettingsGroup(children: [
                speed(m, (v) => s.mouse = v),
                flag('Acceleration', !m.flat, (v) => s.mouse = m.copyWith(flat: !v), hint: 'Quick movements go further.'),
                flag('Natural scrolling', m.natural, (v) => s.mouse = m.copyWith(natural: v)),
                flag('Left-handed', m.leftHanded, (v) => s.mouse = m.copyWith(leftHanded: v), hint: 'Swaps the left and the right button.'),
              ]),
            ],
          ]);
        },
      );
}
