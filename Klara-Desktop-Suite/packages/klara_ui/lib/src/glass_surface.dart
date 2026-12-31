import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'glass_area.dart';
import 'glass_backdrop.dart';
import 'glass_settings.dart';

/// A panel of Klara Glass: what is behind it, blurred and bent at the edge
/// like in a lens, a soft tint and light on the rim.
///
/// Over the bare wallpaper the shader takes it from [GlassBackdrop.picture]:
/// nothing is blurred again and the edge can bend it. Over anything else
/// (see [GlassCover]) a `BackdropFilter` blurs and the shader does the rest.
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.blurSigma = 24,
    this.tint,
    this.padding,
    this.elevation = 1,
  });

  final Widget child;
  final BorderRadius borderRadius;

  /// Over the bare wallpaper it is always 24.
  final double blurSigma;
  final Color? tint;
  final EdgeInsetsGeometry? padding;

  /// 0 disables the drop shadow.
  final double elevation;

  /// Loads the shader. Glass works without it too, only simpler.
  static Future<void> warmUp() => _GlassProgram.load();

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  final GlobalKey _pane = GlobalKey();
  int? _windowId;

  /// Only the wallpaper is behind it.
  bool _bare = false;

  @override
  void initState() {
    super.initState();
    _GlassWatch.add(this);
    _GlassProgram.load();
    _GlassProgram.ready.addListener(_rebuild);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _windowId = GlassLevel.of(context);
  }

  @override
  void dispose() {
    _GlassProgram.ready.removeListener(_rebuild);
    _GlassWatch.remove(this);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// After each frame, with all that lies on the wallpaper.
  void _look(List<Rect> covers) {
    final box = _pane.currentContext?.findRenderObject();
    if (box is! _RenderGlass) return;
    final rect = visibleRectOf(box);
    if (rect == null) return;
    final back = GlassBackdrop.picture.value?.rect;
    final bare = _windowId == null &&
        back != null &&
        rect.overlaps(back) &&
        !covers.any(rect.overlaps) &&
        !GlassArea.othersAt(box, rect);
    if (bare != _bare) setState(() => _bare = bare);
    if (bare) box.movedTo(rect);
  }

  @override
  Widget build(BuildContext context) {
    final s = GlassSettings.of(context);
    final base = widget.tint ?? (s.dark ? const Color(0xFF242428) : const Color(0xFFF2F2F5));
    final radius = widget.borderRadius;
    final elevation = widget.elevation;
    final shadows = elevation <= 0
        ? null
        : [
            BoxShadow(
              color: const Color(0xFF000000).withValues(alpha: 0.12 * elevation),
              blurRadius: 24 * elevation,
              offset: Offset(0, 8 * elevation),
            ),
          ];
    final content = Padding(padding: widget.padding ?? EdgeInsets.zero, child: widget.child);

    if (s.reduceTransparency) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: base,
          borderRadius: radius,
          boxShadow: shadows,
          border: Border.all(
            color: (s.dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000)).withValues(alpha: 0.10),
            width: 0.5,
          ),
        ),
        child: content,
      );
    }

    final alpha = (0.22 + (1 - s.transparency) * 0.68).clamp(0.0, 1.0);
    final top = (alpha + 0.10).clamp(0.0, 1.0);
    final program = _GlassProgram.ready.value;
    final bare = _bare && program != null;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
      child: ClipRRect(
        borderRadius: radius,
        child: GlassArea(
          blurs: !bare,
          child: BackdropFilter(
            enabled: !bare,
            filter: ui.ImageFilter.blur(sigmaX: widget.blurSigma, sigmaY: widget.blurSigma),
            child: program != null
                ? _Glass(
                    key: _pane,
                    look: _GlassLook(program, bare, radius, base, top, alpha, s.dark ? 0.45 : 0.9),
                    child: content,
                  )
                : CustomPaint(
                    foregroundPainter: _RimPainter(borderRadius: radius, dark: s.dark),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [base.withValues(alpha: top), base.withValues(alpha: alpha)],
                        ),
                      ),
                      child: content,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

abstract final class _GlassProgram {
  static final ValueNotifier<ui.FragmentProgram?> ready = ValueNotifier(null);
  static Future<void>? _loading;

  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    // The second is its name in the tests of this package.
    for (final key in const ['packages/klara_ui/shaders/glass.frag', 'shaders/glass.frag']) {
      try {
        ready.value = await ui.FragmentProgram.fromAsset(key);
        return;
      } catch (e) {
        if (key == 'shaders/glass.frag') debugPrint('[Glass] no shader: $e');
      }
    }
  }
}

/// Looks after each frame what lies behind which glass.
abstract final class _GlassWatch {
  static final Set<_GlassSurfaceState> _all = {};
  static SchedulerBinding? _on;

  static void add(_GlassSurfaceState s) {
    _all.add(s);
    final binding = SchedulerBinding.instance;
    if (_on == binding) return;
    _on = binding;
    // It cannot be removed, so there is one for all.
    binding.addPersistentFrameCallback((_) {
      if (_all.isNotEmpty) binding.addPostFrameCallback((_) => _look());
    });
  }

  static void remove(_GlassSurfaceState s) => _all.remove(s);

  static void _look() {
    final covers = GlassBackdrop.picture.value == null ? const <Rect>[] : GlassCover.onScreen().toList();
    for (final s in _all.toList()) {
      if (s.mounted) s._look(covers);
    }
  }
}

@immutable
class _GlassLook {
  const _GlassLook(this.program, this.bare, this.radius, this.tint, this.top, this.bottom, this.rim);

  final ui.FragmentProgram program;
  final bool bare;
  final BorderRadius radius;
  final Color tint;
  final double top, bottom, rim;

  @override
  bool operator ==(Object other) =>
      other is _GlassLook &&
      other.program == program &&
      other.bare == bare &&
      other.radius == radius &&
      other.tint == tint &&
      other.top == top &&
      other.bottom == bottom &&
      other.rim == rim;

  @override
  int get hashCode => Object.hash(program, bare, radius, tint, top, bottom, rim);
}

class _Glass extends SingleChildRenderObjectWidget {
  const _Glass({super.key, required this.look, super.child});

  final _GlassLook look;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlass(look);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderGlass).look = look;
}

class _RenderGlass extends RenderProxyBox {
  _RenderGlass(this._look) : _shader = _look.program.fragmentShader();

  ui.FragmentShader _shader;
  Rect? _painted;

  _GlassLook _look;
  set look(_GlassLook v) {
    if (v == _look) return;
    if (v.program != _look.program) {
      _shader.dispose();
      _shader = v.program.fragmentShader();
    }
    _look = v;
    markNeedsPaint();
  }

  /// A layer above can move it without painting it again.
  void movedTo(Rect rect) {
    if (rect != _painted) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    GlassBackdrop.picture.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    GlassBackdrop.picture.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!size.isEmpty) _paintGlass(context.canvas, offset);
    super.paint(context, offset);
  }

  void _paintGlass(Canvas canvas, Offset offset) {
    final l = _look, r = l.radius;
    final on = MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
    final back = l.bare ? GlassBackdrop.picture.value : null;
    _painted = on;
    final most = size.shortestSide / 2;
    double corner(Radius c) => c.x.clamp(0.0, most);
    final values = [
      size.width, size.height,
      on.left - (back?.rect.left ?? 0), on.top - (back?.rect.top ?? 0),
      on.width / size.width, on.height / size.height,
      back?.rect.width ?? 0, back?.rect.height ?? 0,
      corner(r.topLeft), corner(r.topRight), corner(r.bottomRight), corner(r.bottomLeft),
      l.tint.r, l.tint.g, l.tint.b, l.top,
      l.bottom,
      l.rim,
    ];
    for (final (i, v) in values.indexed) {
      _shader.setFloat(i, v);
    }
    _shader
      ..setImageSampler(0, back?.soft ?? _nothing)
      ..setImageSampler(1, back?.clear ?? _nothing);
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawRect(Offset.zero & size, Paint()..shader = _shader)
      ..restore();
  }

  /// A sampler must have a picture.
  static final ui.Image _nothing = () {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    return recorder.endRecording().toImageSync(1, 1);
  }();
}

/// Without the shader: a thin light edge, brighter where "light" hits the glass (top-left).
class _RimPainter extends CustomPainter {
  _RimPainter({required this.borderRadius, required this.dark});

  final BorderRadius borderRadius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(0.5);
    const white = Color(0xFFFFFFFF);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          white.withValues(alpha: dark ? 0.32 : 0.80),
          white.withValues(alpha: dark ? 0.06 : 0.20),
          white.withValues(alpha: dark ? 0.16 : 0.50),
        ],
        stops: const [0, 0.5, 1],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.dark != dark || old.borderRadius != borderRadius;
}
