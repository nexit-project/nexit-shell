import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'glass_backdrop.dart';

/// Says which window the glass below it in the tree belongs to. Without one
/// glass lies above all windows (Dock, menus, panels).
class GlassLevel extends InheritedWidget {
  const GlassLevel({super.key, required this.windowId, required super.child});

  final int windowId;

  static int? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GlassLevel>()?.windowId;

  @override
  bool updateShouldNotify(GlassLevel old) => old.windowId != windowId;
}

/// Marks an area that blurs what is behind it. What is behind must then be
/// painted by Flutter: see `ClientLayout` in klara_wayland.
class GlassArea extends SingleChildRenderObjectWidget {
  const GlassArea({super.key, this.blurs = true, super.child});

  /// False while it shows only the wallpaper, which it has a picture of.
  final bool blurs;

  /// All glass that blurs now, in screen coordinates.
  static Iterable<({Rect rect, int? windowId})> onScreen() sync* {
    for (final a in _RenderGlassArea._all) {
      if (!a.blurs) continue;
      if (visibleRectOf(a) case final r?) yield (rect: r, windowId: a.windowId);
    }
  }

  /// Whether other glass is painted where [box] is, which lies at [rect].
  static bool othersAt(RenderObject box, Rect rect) {
    for (final a in _RenderGlassArea._all) {
      if (_within(a, box) || _within(box, a)) continue;
      // A submenu lies on the edge of its menu.
      if (visibleRectOf(a)?.deflate(6).overlaps(rect) ?? false) return true;
    }
    return false;
  }

  static bool _within(RenderObject? a, RenderObject b) {
    for (; a != null; a = a.parent) {
      if (a == b) return true;
    }
    return false;
  }

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassArea(GlassLevel.of(context), blurs);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGlassArea)
        ..windowId = GlassLevel.of(context)
        ..blurs = blurs;
}

class _RenderGlassArea extends RenderProxyBox {
  _RenderGlassArea(this.windowId, this.blurs);

  static final Set<_RenderGlassArea> _all = {};

  int? windowId;
  bool blurs;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _all.add(this);
  }

  @override
  void detach() {
    _all.remove(this);
    super.detach();
  }
}
