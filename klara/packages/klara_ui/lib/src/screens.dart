import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Where the monitors are within the one view that spans all of them.
class ScreensScope extends InheritedWidget {
  const ScreensScope({super.key, required this.screens, required this.primary, required super.child});

  final List<Rect> screens;
  final Rect primary;

  static ScreensScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ScreensScope>();

  /// The monitor [point] is on; null when there is only one.
  static Rect? at(BuildContext context, Offset point) {
    final s = maybeOf(context);
    if (s == null || s.screens.length < 2) return null;
    return s.screens.where((r) => r.inflate(1).contains(point)).firstOrNull ?? s.primary;
  }

  @override
  bool updateShouldNotify(ScreensScope old) => old.primary != primary || !listEquals(old.screens, screens);
}

/// Gives [child] the primary monitor instead of all the room there is.
class PrimaryScreen extends StatelessWidget {
  const PrimaryScreen({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = ScreensScope.maybeOf(context);
    return CustomSingleChildLayout(delegate: _On(s == null || s.screens.length < 2 ? null : s.primary), child: child);
  }
}

class _On extends SingleChildLayoutDelegate {
  const _On(this.rect);

  final Rect? rect;

  Rect _in(Size size) {
    final all = Offset.zero & size, r = rect?.intersect(all);
    // The view and the news of its monitors do not change in the same frame.
    return r == null || r.width <= 0 || r.height <= 0 ? all : r;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints.tight(_in(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) => _in(size).topLeft;

  @override
  bool shouldRelayout(_On old) => old.rect != rect;
}
