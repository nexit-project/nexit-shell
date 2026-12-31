import 'package:flutter/widgets.dart';

import 'colors.dart';
import 'tokens.dart';

/// A line with a knob, for a settings page. [value] is 0..1; [onChanged]
/// comes all the while it is dragged.
class KlaraSlider extends StatelessWidget {
  const KlaraSlider({super.key, required this.value, required this.onChanged, this.width = 170});

  final double value;
  final ValueChanged<double>? onChanged;
  final double width;

  static const _knob = 18.0;

  void _at(double x) {
    var v = ((x - _knob / 2) / (width - _knob)).clamp(0.0, 1.0);
    if ((v - 0.5).abs() < 0.03) v = 0.5; // the middle is easy to find again
    onChanged!(v);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        slider: true,
        value: '${(value * 100).round()}%',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: onChanged == null ? null : (d) => _at(d.localPosition.dx),
          onHorizontalDragUpdate: onChanged == null ? null : (d) => _at(d.localPosition.dx),
          child: Opacity(
            opacity: onChanged == null ? 0.4 : 1,
            child: SizedBox(
              width: width,
              height: 24,
              child: Stack(alignment: Alignment.centerLeft, children: [
                Container(height: 4, decoration: BoxDecoration(color: KlaraColors.of(context).ink(0x24), borderRadius: BorderRadius.circular(2))),
                Container(width: 1, height: 9, margin: EdgeInsets.only(left: width / 2), color: KlaraColors.of(context).ink(0x33)),
                Positioned(
                  left: value.clamp(0.0, 1.0) * (width - _knob),
                  child: Container(
                    width: _knob,
                    height: _knob,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFFFFFFFF),
                      border: Border.all(color: KlaraTokens.accent, width: 1.5),
                      boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 3, offset: Offset(0, 1))],
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}
