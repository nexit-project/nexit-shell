import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:klara_ui/klara_ui.dart';

import '../services/displays.dart';
import '../services/monitors.dart';

/// "Displays" in Klara Settings.
class DisplaysPage extends StatefulWidget {
  const DisplaysPage({super.key, required this.service, this.monitors, required this.openSheet, required this.closeSheet});

  final DisplayService? service;

  /// For the brightness of external ones.
  final MonitorService? monitors;
  final ValueChanged<Widget> openSheet;
  final VoidCallback closeSheet;

  @override
  State<DisplaysPage> createState() => _DisplaysPageState();
}

class _DisplaysPageState extends State<DisplaysPage> {
  String? _picked;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.monitors?.refresh();
  }

  DisplayService get _s => widget.service!;

  Future<void> _change(List<Display> next) async {
    final ok = await _s.change(next);
    if (mounted) setState(() => _failed = !ok);
  }

  /// What may leave a screen dark: goes back by itself unless confirmed.
  Future<void> _try(List<Display> next, {bool? mirror}) async {
    final before = _s.displays, mirrored = _s.mirror;
    final ok = await _s.show(next, mirror: mirror);
    if (!mounted) return;
    setState(() => _failed = !ok);
    void back() {
      widget.closeSheet();
      _s.show(before, mirror: mirrored);
    }

    if (!ok) {
      _s.show(before, mirror: mirrored);
      return;
    }
    widget.openSheet(_KeepSheet(
      onKeep: () {
        widget.closeSheet();
        _s.keep();
      },
      onBack: back,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    if (service == null) {
      return const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SettingsTitle('Displays'),
        SettingsNote('Klara runs in a window: the displays are those of the desktop around it.'),
      ]);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([service, widget.monitors]),
      builder: (context, _) {
        final all = service.displays;
        final d = all.where((x) => x.name == _picked).firstOrNull ?? service.primary;
        final several = all.length > 1;
        final on = all.where((x) => x.on).length;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SettingsTitle('Displays'),
          if (several) ...[
            SettingsGroup(children: [
              if (!service.mirror) _Arrangement(service: service, picked: d?.name, onPick: (n) => setState(() => _picked = n), onMoved: _change),
              SettingsRow(
                'Mirror displays',
                KlaraSwitch(value: service.mirror, onChanged: on > 1 ? (v) => _try(DisplayService.tidy(all), mirror: v) : null),
                hint: 'All show the same.',
              ),
            ]),
            if (!service.mirror) const SettingsNote('Drag a display to where it stands on your desk. The dark bar marks the main display.'),
          ],
          if (_failed) const SettingsNote('The display cannot do that.'),
          if (d != null) ..._one(d, several: several, last: on < 2),
        ]);
      },
    );
  }

  Widget? _brightness(Display d) {
    final m = widget.monitors;
    return switch (m?.reach(d)) {
      MonitorReach.ok => SettingsRow('Brightness', KlaraSlider(value: m!.level(d), onChanged: (v) => m.setLevel(d, v))),
      MonitorReach.noProgram => SettingsRow('Brightness', Text('Not available', style: uiText(context)), hint: 'Install ddcutil and log in again.'),
      MonitorReach.noAnswer => SettingsRow('Brightness', Text('Not available', style: uiText(context)), hint: 'The monitor does not answer. DDC/CI may be off in its own menu.'),
      _ => null,
    };
  }

  List<Widget> _one(Display d, {required bool several, required bool last}) {
    final sizes = <DisplayMode>[];
    for (final m in d.modes) {
      if (!sizes.any(m.sameSize)) sizes.add(m); // the fastest of that size
    }
    final rates = [for (final m in d.modes) if (m.sameSize(d.mode)) m];
    void set(Display next) => _change(_s.replaced(next));
    void attempt(Display next) => _try(_s.replaced(next));
    return [
      if (several)
        Row(children: [
          for (final x in _s.displays)
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 12),
              child: KlaraButton(x.label, primary: x.name == d.name, onTap: () => setState(() => _picked = x.name)),
            ),
        ])
      else
        SettingsNote(d.label),
      SettingsGroup(children: [
        if (several)
          SettingsRow('Use this display', KlaraSwitch(value: d.on, onChanged: d.on && last ? null : (v) => attempt(d.copyWith(on: v, primary: v && d.primary)))),
        if (d.on) ...[
          if (several) SettingsRow('Main display', KlaraSwitch(value: d.primary, onChanged: d.primary ? null : (_) => set(d.copyWith(primary: true))), hint: 'Has the menu bar and the Dock.'),
          ?_brightness(d),
          if (sizes.isNotEmpty)
            SettingsRow(
              'Resolution',
              KlaraChoice(
                value: sizes.where((m) => m.sameSize(d.mode)).firstOrNull,
                choices: {for (final m in sizes) m: m.size},
                onChanged: (m) => attempt(d.copyWith(mode: m)),
              ),
            )
          else
            SettingsRow('Resolution', Text(d.mode.size, style: uiText(context))),
          if (rates.isNotEmpty)
            SettingsRow('Refresh rate', KlaraChoice(value: d.mode, choices: {for (final m in rates) m: m.rate}, onChanged: rates.length < 2 ? null : (DisplayMode m) => attempt(d.copyWith(mode: m)))),
          SettingsRow(
            'Scale',
            KlaraChoice(value: d.scale, choices: {for (final v in {...DisplayService.scales, d.scale}.toList()..sort()) v: '${(v * 100).round()}%'}, onChanged: (v) => set(d.copyWith(scale: v))),
            hint: 'Larger text and windows.',
          ),
          SettingsRow(
            'Rotation',
            KlaraChoice(value: d.transform, choices: {0: 'Standard', 1: '90°', 2: '180°', 3: '270°', if (d.transform > 3) d.transform: 'Mirrored'}, onChanged: (v) => attempt(d.copyWith(transform: v))),
          ),
        ],
      ]),
    ];
  }
}

/// The displays as they stand, to be dragged around.
class _Arrangement extends StatefulWidget {
  const _Arrangement({required this.service, required this.picked, required this.onPick, required this.onMoved});

  final DisplayService service;
  final String? picked;
  final ValueChanged<String> onPick;
  final ValueChanged<List<Display>> onMoved;

  @override
  State<_Arrangement> createState() => _ArrangementState();
}

class _ArrangementState extends State<_Arrangement> {
  String? _dragged;
  Offset _by = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final on = [for (final d in widget.service.displays) if (d.on) d];
    if (on.isEmpty) return const SizedBox.shrink();
    final bounds = on.map((d) => d.rect).reduce((a, b) => a.expandToInclude(b));
    return LayoutBuilder(builder: (context, box) {
      const height = 170.0;
      final k = math.min(box.maxWidth / (bounds.width * 1.5), height / (bounds.height * 1.5));
      final origin = Offset(box.maxWidth / 2, height / 2) - bounds.center * k;
      return SizedBox(
        height: height,
        child: Stack(clipBehavior: Clip.none, children: [
          for (final d in on)
            Positioned.fromRect(
              rect: (d.rect.topLeft * k + origin + (_dragged == d.name ? _by : Offset.zero)) & (d.rect.size * k),
              child: GestureDetector(
                onTap: () => widget.onPick(d.name),
                onPanStart: (_) {
                  widget.onPick(d.name);
                  setState(() {
                    _dragged = d.name;
                    _by = Offset.zero;
                  });
                },
                onPanUpdate: (e) => setState(() => _by += e.delta),
                onPanEnd: (_) {
                  widget.onMoved(widget.service.moved(d, d.rect.topLeft + _by / k));
                  setState(() => _dragged = null);
                },
                onPanCancel: () => setState(() => _dragged = null),
                child: Container(
                  margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: Color(KlaraColors.of(context).dark ? 0xFF3A4A66 : 0xFFDCE6F5),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: d.name == widget.picked ? KlaraTokens.accent : KlaraColors.of(context).ink(0x40), width: d.name == widget.picked ? 2 : 1),
                  ),
                  child: Stack(children: [
                    if (d.primary) Positioned(top: 0, left: 0, right: 0, height: 5, child: ColoredBox(color: KlaraColors.of(context).ink(0xB3))),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Text(d.label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: uiText(context, size: 10.5)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      );
    });
  }
}

class _KeepSheet extends StatefulWidget {
  const _KeepSheet({required this.onKeep, required this.onBack});

  final VoidCallback onKeep;
  final VoidCallback onBack;

  @override
  State<_KeepSheet> createState() => _KeepSheetState();
}

class _KeepSheetState extends State<_KeepSheet> {
  int _left = 15;
  late final Timer _timer;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_left <= 1) return _end(widget.onBack);
      setState(() => _left--);
    });
  }

  void _end(VoidCallback then) {
    if (_done) return;
    _done = true;
    _timer.cancel();
    then();
  }

  @override
  void dispose() {
    _timer.cancel();
    // The window was closed instead: nobody said yes.
    if (!_done) scheduleMicrotask(widget.onBack);
    _done = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KlaraSheet(
        title: 'Keep these display settings?',
        message: 'They go back to what they were in $_left ${_left == 1 ? 'second' : 'seconds'}.',
        onCancel: () => _end(widget.onBack),
        onSubmit: () => _end(widget.onKeep),
        buttons: [KlaraButton('Go Back', onTap: () => _end(widget.onBack)), KlaraButton('Keep', primary: true, onTap: () => _end(widget.onKeep))],
      );
}
