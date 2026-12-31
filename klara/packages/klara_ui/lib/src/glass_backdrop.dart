import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Small blurred pictures of the wallpaper, for glass with nothing else
/// behind it.
class GlassPicture {
  GlassPicture._(this.rect, this.soft, this.clear);

  /// Where it is on the screen.
  final Rect rect;

  /// Blurred as glass is.
  final ui.Image soft;

  /// Blurred a little: seen through the edge.
  final ui.Image clear;

  void _dispose() {
    soft.dispose();
    clear.dispose();
  }
}

/// Holds the wallpaper of the desktop and keeps [picture] up to date.
class GlassBackdrop extends StatefulWidget {
  const GlassBackdrop({super.key, required this.child});

  final Widget child;

  /// Null until the first one is ready, or without a desktop.
  static ValueListenable<GlassPicture?> get picture => _picture;
  static final ValueNotifier<GlassPicture?> _picture = ValueNotifier(null);

  /// The wallpaper looks different from the next frame on.
  static void changed(BuildContext context) => context.findAncestorStateOfType<_GlassBackdropState>()?._capture();

  /// Also in glass.frag.
  static const scale = 0.25;

  @override
  State<GlassBackdrop> createState() => _GlassBackdropState();
}

class _GlassBackdropState extends State<GlassBackdrop> {
  final GlobalKey _boundary = GlobalKey();
  GlassPicture? _mine;
  Size? _size;
  bool _waiting = false;
  int _run = 0;

  void _capture() {
    if (_waiting) return;
    _waiting = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _waiting = false;
        if (mounted) unawaited(_take());
      })
      ..ensureVisualUpdate();
  }

  Future<void> _take() async {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) return;
    final run = ++_run;
    final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    try {
      final small = await box.toImage(pixelRatio: GlassBackdrop.scale);
      final soft = await _blur(small, 24 * GlassBackdrop.scale);
      final clear = await _blur(small, 5 * GlassBackdrop.scale);
      small.dispose();
      final next = GlassPicture._(rect, soft, clear);
      if (!mounted || run != _run) return next._dispose();
      _show(next);
    } catch (e) {
      debugPrint('[Glass] no picture of the wallpaper: $e'); // glass blurs by itself
    }
  }

  void _show(GlassPicture? next) {
    final old = _mine;
    _mine = next;
    if (next != null || GlassBackdrop._picture.value == old) GlassBackdrop._picture.value = next;
    // Until nothing on the screen is painted with it.
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old._dispose());
  }

  static Future<ui.Image> _blur(ui.Image image, double sigma) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(
      image,
      Offset.zero,
      Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(image.width, image.height);
    } finally {
      picture.dispose();
    }
  }

  @override
  void dispose() {
    // Not while the tree is being taken apart: glass listens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(null));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (_size != box.biggest) {
          _size = box.biggest;
          _capture();
        }
        return RepaintBoundary(key: _boundary, child: widget.child);
      });
}

/// Put around what is painted over the wallpaper (a window, an icon). Glass
/// above it blurs what is really there.
class GlassCover extends SingleChildRenderObjectWidget {
  const GlassCover({super.key, this.margin = 0, super.child});

  /// Room for a shadow.
  final double margin;

  /// All that is painted now, in screen coordinates.
  static Iterable<Rect> onScreen() sync* {
    for (final c in _RenderGlassCover._all) {
      if (visibleRectOf(c) case final r?) yield r.inflate(c.margin);
    }
  }

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassCover(margin);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderGlassCover).margin = margin;
}

class _RenderGlassCover extends RenderProxyBox {
  _RenderGlassCover(this.margin);

  static final Set<_RenderGlassCover> _all = {};

  double margin;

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

/// Where [box] is on the screen; null when it is not painted.
Rect? visibleRectOf(RenderBox box) {
  if (!box.attached || !box.hasSize || box.size.isEmpty) return null;
  // Faded out or offstage.
  RenderObject child = box;
  for (var p = box.parent; p != null; child = p, p = p.parent) {
    if (!p.paintsChild(child)) return null;
  }
  return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
}
