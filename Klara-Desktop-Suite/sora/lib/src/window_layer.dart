import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';

import 'spread_layout.dart';
import 'funnel.dart';
import 'sim_window.dart';

enum _Phase { normal, capturing, minimizing, minimized, restoring, closing }

/// Per-window animation state.
class _Tracked {
  _Tracked(this.window, TickerProvider vsync)
      : appear = AnimationController(vsync: vsync),
        funnel = AnimationController(vsync: vsync, duration: KlaraMotion.funnel),
        geometry = AnimationController.unbounded(vsync: vsync, value: 1);

  ShellWindow window;
  final GlobalKey boundary = GlobalKey();

  /// 0 = invisible, 1 = shown (open / close).
  final AnimationController appear;

  /// 0 = on screen, 1 = inside its Dock tile.
  final AnimationController funnel;

  /// 0 → [fromRect], 1 → window.rect (spring, may overshoot).
  final AnimationController geometry;
  Rect fromRect = Rect.zero;

  ui.Image? snapshot;

  /// Whether a client body may show the real client right now (no
  /// transform, fully shown, settled): see `ClientSurface`.
  final ValueNotifier<bool> live = ValueNotifier(false);
  _Phase phase = _Phase.normal;

  /// An animation waits for the content of the client to be painted; until
  /// then the window stays as it is.
  bool waiting = false;
  Rect? waitingRect;

  /// Of a client window; kept while it fades out after the client is gone.
  Widget? body;
  bool ownTitleBar = false;

  /// Dock tile rect captured when a restore starts: the thumbnail leaves the
  /// Dock immediately, but the window must still grow out of where it was.
  Rect? frozenTarget;

  Rect get rect => waitingRect ?? _rect;
  Rect get _rect => geometry.isAnimating ? Rect.lerp(fromRect, window.rect, geometry.value)! : window.rect;

  void dispose() {
    appear.dispose();
    funnel.dispose();
    geometry.dispose();
    live.dispose();
    snapshot?.dispose();
  }
}

/// All app windows, with their transitions.
///
/// Works purely by diffing [ShellController.windows] between updates:
/// * new window → spring in (scale + fade);
/// * removed window → quick fade/shrink of a ghost;
/// * minimized false→true → snapshot, then Funnel into the Dock tile;
/// * minimized true→false → reverse Funnel out of the tile;
/// * zoom / fullscreen / snap change → spring between the old and new rect;
/// * any other rect change (drag, resize) → follows 1:1;
/// * current Workspace change → all windows slide sideways together;
/// * Spread / Overview → windows spring into a non-overlapping
///   grid (scaled, not re-laid out) and back.
class WindowLayer extends StatefulWidget {
  const WindowLayer({
    super.key,
    required this.shell,
    this.contents = const {},
    this.spreadInsets = _defaultInsets,
    this.clientBody,
    this.prepareContent,
    this.revealTitle = false,
  });

  final ShellController shell;

  /// Bodies of in-process apps (Klara Files), by app id.
  final Map<String, WindowContentBuilder> contents;

  /// Area left free around the Spread grid on the primary monitor; `overview` is true when
  /// the Workspaces bar is shown on top.
  final EdgeInsets Function(bool overview) spreadInsets;

  /// Body of a window that shows a Wayland client (below the standard title
  /// bar), or null for other windows. [live] says when the client itself may
  /// be shown instead of its picture.
  final Widget? Function(ShellWindow window, ValueListenable<bool> live)? clientBody;

  /// Called before an animation of these windows; the animation starts when
  /// the content of the clients among them can be painted. Null = at once.
  final Future<void>? Function(Iterable<int> windowIds)? prepareContent;

  /// Show the title bar of a client in fullscreen.
  final bool revealTitle;

  static EdgeInsets _defaultInsets(bool overview) => const EdgeInsets.all(48);

  @override
  State<WindowLayer> createState() => _WindowLayerState();
}

class _WindowLayerState extends State<WindowLayer> with TickerProviderStateMixin {
  final Map<int, _Tracked> _tracked = {};

  /// Paint order: shell order, with closing ghosts kept where they were.
  List<int> _order = [];

  ShellAnchors? _anchors;

  /// Current Workspace as a continuous value (springs between integers).
  late final AnimationController _workspace =
      AnimationController.unbounded(vsync: this, value: widget.shell.currentWorkspace.toDouble());

  /// 0 = normal, 1 = spread out by Spread.
  late final AnimationController _spread = AnimationController.unbounded(vsync: this);

  /// Windows taking part in the current (or just dismissed) Spread.
  Set<int> _spreadIds = const {};
  bool _overview = false;
  int? _spreadHover;

  @override
  void initState() {
    super.initState();
    widget.shell.addListener(_sync);
    _sync(initial: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _anchors = ShellAnchorsScope.maybeOf(context);
  }

  @override
  void didUpdateWidget(WindowLayer old) {
    super.didUpdateWidget(old);
    if (old.shell != widget.shell) {
      old.shell.removeListener(_sync);
      widget.shell.addListener(_sync);
    }
  }

  @override
  void dispose() {
    widget.shell.removeListener(_sync);
    for (final t in _tracked.values) {
      t.dispose();
    }
    _workspace.dispose();
    _spread.dispose();
    super.dispose();
  }

  /// Runs [start], an animation of [windowIds], as soon as they can be
  /// painted.
  void _whenReady(Iterable<int> windowIds, VoidCallback start) {
    final ready = widget.prepareContent?.call(windowIds);
    if (ready == null) return start();
    ready.whenComplete(() {
      if (mounted) start();
    });
  }

  /// Takes the pictures for the Dock and the Workspaces bar after the next frame.
  void _takePictures(Iterable<int> windowIds) {
    final ids = windowIds.toList();
    if (_anchors == null || ids.isEmpty) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) async {
        for (final id in ids) {
          final t = _tracked[id];
          final image = t == null || !mounted ? null : await _capture(t, small: true);
          if (image == null) continue;
          mounted && _tracked.containsKey(id) ? _anchors!.pictures.put(id, image) : image.dispose();
        }
      })
      ..scheduleFrame();
  }

  Iterable<int> _windowsOf(int workspace) => [
        for (final w in widget.shell.windows)
          if (w.workspace == workspace && !w.minimized) w.id,
      ];

  void _syncWorkspacesAndSpread() {
    final shell = widget.shell;
    final workspace = shell.currentWorkspace.toDouble();
    if (_workspaceTarget != workspace) {
      final from = _workspaceTarget.round();
      _workspaceTarget = workspace;
      _whenReady([..._windowsOf(from), ..._windowsOf(workspace.round())], () {
        if (_workspaceTarget != workspace) return;
        KlaraMotion.springTo(_workspace, workspace, spring: _workspaceSpring);
        _takePictures(_windowsOf(from));
      });
    }
    if (shell.spreadActive) {
      final app = shell.spreadAppId;
      _overview = app == null;
      _spreadIds = {
        for (final w in shell.windows)
          if (w.workspace == shell.currentWorkspace && !w.minimized && (app == null || w.appId == app)) w.id,
      };
      if (_spreadTarget != 1) {
        _spreadTarget = 1;
        _whenReady(_spreadIds, () {
          if (_spreadTarget != 1) return;
          KlaraMotion.springTo(_spread, 1, spring: _spreadSpring);
          if (_overview) _takePictures(_spreadIds);
        });
      }
    } else if (_spreadTarget != 0) {
      _spreadTarget = 0;
      _spreadHover = null;
      KlaraMotion.springTo(_spread, 0, spring: _spreadSpring).whenCompleteOrCancel(() {
        if (mounted && !widget.shell.spreadActive && _spread.value.abs() < 0.01) {
          setState(() => _spreadIds = const {});
        }
      });
    }
  }

  late double _workspaceTarget = widget.shell.currentWorkspace.toDouble();
  double _spreadTarget = 0;
  static final _workspaceSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 260, ratio: 0.92);
  static final _spreadSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 300, ratio: 0.82);

  void _sync({bool initial = false}) {
    final current = widget.shell.windows;
    final ids = {for (final w in current) w.id};

    for (final w in current) {
      final t = _tracked[w.id];
      if (t == null) {
        final n = _Tracked(w, this);
        _tracked[w.id] = n;
        if (w.minimized) {
          n.phase = _Phase.minimized;
        } else if (initial) {
          n.appear.value = 1;
        } else {
          n.appear.value = 0;
          _whenReady([w.id], () {
            if (_tracked[w.id] == n && n.phase != _Phase.closing) KlaraMotion.springTo(n.appear, 1);
          });
        }
        continue;
      }
      final old = t.window;
      if (t.phase == _Phase.closing) {
        // Reappeared with the same id (unlikely) – treat as new.
        t.phase = _Phase.normal;
        KlaraMotion.springTo(t.appear, 1);
      }
      if (!old.minimized && w.minimized) {
        _startMinimize(t);
      } else if (old.minimized && !w.minimized) {
        _startRestore(t);
      }
      if (old.modeDiffers(w) && old.rect != w.rect) {
        t.fromRect = t.rect; // current on-screen rect, even mid-animation
        t.waitingRect = t.fromRect;
        _whenReady([w.id], () {
          if (_tracked[w.id] != t || t.waitingRect == null) return;
          t.waitingRect = null;
          t.geometry.value = 0;
          KlaraMotion.springTo(t.geometry, 1);
        });
      } else if (old.rect != w.rect && t.geometry.isAnimating) {
        t.geometry.stop();
        t.geometry.value = 1;
      }
      t.window = w;
    }

    for (final entry in _tracked.entries.toList()) {
      final t = entry.value;
      if (!ids.contains(entry.key) && t.phase != _Phase.closing) {
        _startClose(entry.key, t);
      }
    }

    // New order: shell order, then splice ghosts back at their old index.
    final next = [for (final w in current) w.id];
    for (var i = 0; i < _order.length; i++) {
      final id = _order[i];
      if (!ids.contains(id) && _tracked.containsKey(id)) {
        next.insert(i.clamp(0, next.length), id);
      }
    }
    _order = next;
    _syncWorkspacesAndSpread();
    if (!initial && mounted) setState(() {});
  }

  void _startClose(int id, _Tracked t) {
    t.phase = _Phase.closing;
    t.waiting = true;
    _whenReady([id], () {
      if (_tracked[id] != t) return;
      setState(() => t.waiting = false);
      t.appear
          .animateBack(0, duration: KlaraMotion.close, curve: Curves.easeInCubic)
          .whenCompleteOrCancel(() {
        if (!mounted) return;
        setState(() {
          _tracked.remove(id)?.dispose();
          _order.remove(id);
        });
        _anchors?.pictures.remove(id);
      });
    });
  }

  void _startMinimize(_Tracked t) {
    t.phase = _Phase.capturing;
    _anchors?.setInFlight('win:${t.window.id}', true);
    t.waiting = true;
    _whenReady([t.window.id], () {
      t.waiting = false;
      if (t.phase != _Phase.capturing) return;
      // Let the window paint one more frame, then snapshot it.
      setState(() => _snapshot(t));
    });
  }

  void _snapshot(_Tracked t) {
    _takePictures([t.window.id]);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final image = await _capture(t);
      if (!mounted || t.phase != _Phase.capturing) {
        image?.dispose();
        return;
      }
      t.snapshot?.dispose();
      t.snapshot = image;
      if (image == null) {
        _finishMinimize(t);
        return;
      }
      setState(() => t.phase = _Phase.minimizing);
      t.funnel.duration = KlaraMotion.funnel;
      t.funnel.forward(from: 0).whenCompleteOrCancel(() => _finishMinimize(t));
    });
  }

  void _finishMinimize(_Tracked t) {
    _anchors?.setInFlight('win:${t.window.id}', false);
    if (!mounted || !t.window.minimized) return;
    setState(() => t.phase = _Phase.minimized);
  }

  void _startRestore(_Tracked t) {
    if (t.snapshot == null) {
      t.phase = _Phase.normal;
      t.appear.value = 0;
      KlaraMotion.springTo(t.appear, 1);
      return;
    }
    t.phase = _Phase.restoring;
    t.frozenTarget = _anchors?['win:${t.window.id}'];
    _anchors?.setInFlight('win:${t.window.id}', true);
    t.funnel.reverse(from: 1).whenCompleteOrCancel(() {
      _anchors?.setInFlight('win:${t.window.id}', false);
      if (!mounted || t.window.minimized) return;
      setState(() => t.phase = _Phase.normal);
    });
  }

  Future<ui.Image?> _capture(_Tracked t, {bool small = false}) async {
    final ro = t.boundary.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize) return null;
    try {
      final dpr = View.of(context).devicePixelRatio;
      return await ro.toImage(pixelRatio: small ? dpr * math.min(1, 320 / math.max(1, ro.size.width)) : dpr);
    } catch (_) {
      return null;
    }
  }

  /// Where a window should fly to/from: its own thumbnail tile, else its
  /// app's icon, else the bottom centre of the screen.
  Rect _target(_Tracked t, Size size) {
    final a = _anchors;
    final frozen = t.phase == _Phase.restoring ? t.frozenTarget : null;
    final global = frozen ?? a?['win:${t.window.id}'] ?? a?['app:${t.window.appId}'];
    if (global != null) {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) return global.shift(-box.localToGlobal(Offset.zero));
      return global;
    }
    final on = _primary(size);
    return Rect.fromCenter(center: Offset(on.center.dx, on.bottom - 40), width: 48, height: 48);
  }

  Rect _primary(Size size) => widget.shell.screens.length > 1 ? widget.shell.primaryScreen : Offset.zero & size;

  /// Spread slots for the participating windows, in local coordinates. Each
  /// stays on its monitor.
  Map<int, Rect> _spreadTargets(Size size) {
    if (_spreadIds.isEmpty) return const {};
    final shell = widget.shell, primary = _primary(size);
    final on = <Rect, List<int>>{};
    for (final id in _order) {
      final t = _tracked[id];
      if (!_spreadIds.contains(id) || t == null || t.phase != _Phase.normal) continue;
      (on[shell.screens.length > 1 ? shell.screenOf(t.window.rect).rect : primary] ??= []).add(id);
    }
    return {
      for (final MapEntry(key: screen, value: ids) in on.entries)
        for (final (i, slot) in spreadLayout(
          [for (final id in ids) _tracked[id]!.window.rect],
          (screen == primary ? widget.spreadInsets(_overview) : const EdgeInsets.all(48)).deflateRect(screen),
        ).indexed)
          ids[i]: slot,
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      return AnimatedBuilder(
        animation: Listenable.merge([_workspace, _spread]),
        builder: (context, _) => _buildLayer(context, size),
      );
    });
  }

  Widget _buildLayer(BuildContext context, Size size) {
    final shell = widget.shell;
    final focusedId = shell.focusedWindow?.id;
    final workspace = _workspace.value;
    final e = _spread.value;
    final spreading = e > 0.001 && _spreadIds.isNotEmpty;
    final targets = spreading ? _spreadTargets(size) : const <int, Rect>{};
    final interactive = shell.spreadActive;

    final children = <Widget>[];

    // Overview / Spread backdrop: dims and blurs the desktop; a
    // click on it dismisses.
    if (spreading) {
      final k = e.clamp(0.0, 1.0);
      children.add(Positioned.fill(
        key: const ValueKey('spread-scrim'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: interactive ? shell.dismissSpread : null,
          child: ClipRect(
            child: GlassCover(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14 * k, sigmaY: 14 * k),
                child: ColoredBox(color: const Color(0xFF000000).withValues(alpha: 0.28 * k)),
              ),
            ),
          ),
        ),
      ));
    }

    for (final id in _order) {
      final t = _tracked[id];
      if (t == null) continue;
      // Windows of other Workspaces exist only while sliding past.
      final dx = (t.window.workspace - workspace) * size.width;
      if (dx.abs() >= size.width) continue;
      switch (t.phase) {
        case _Phase.minimized:
          continue;
        case _Phase.minimizing:
        case _Phase.restoring:
          final image = t.snapshot!;
          final from = t.window.rect;
          children.add(Positioned.fill(
            key: ValueKey('funnel:$id'),
            child: IgnorePointer(
              child: GlassCover(
                child: CustomPaint(
                  painter: FunnelPainter(
                    image: image,
                    from: from,
                    to: () => _target(t, size),
                    progress: t.funnel,
                  ),
                ),
              ),
            ),
          ));
        case _Phase.normal:
        case _Phase.capturing:
        case _Phase.closing:
          final focused = id == focusedId;
          final slot = targets[id];
          final dimOut = spreading && slot == null ? (1 - e).clamp(0.0, 1.0) : 1.0;
          final content = widget.contents[t.window.appId];
          final snap = shell.snapPreview;
          if (snap != null && snap.windowId == id) {
            children.add(AnimatedPositioned.fromRect(
              key: const ValueKey('snap-preview'),
              rect: snap.rect.deflate(6),
              duration: KlaraTokens.medium,
              curve: Curves.easeOutCubic,
              child: const _SnapPreviewBox(),
            ));
          }
          if (t.phase != _Phase.closing) {
            t.body = widget.clientBody?.call(t.window, t.live);
            t.ownTitleBar = shell.hasOwnTitleBar(id);
          }
          children.add(AnimatedBuilder(
            key: ValueKey(id),
            animation: Listenable.merge([t.appear, t.geometry]),
            builder: (context, child) {
              final a = t.appear.value.clamp(0.0, 1.0);
              final r = t.rect;
              t.live.value = (t.phase == _Phase.normal || t.waiting) &&
                  a >= 0.999 &&
                  !t.geometry.isAnimating &&
                  !spreading &&
                  dx == 0 &&
                  dimOut >= 1;
              // Exactly 1 when settled: an identity transform adds no layer,
              // so a client body lines up pixel-exactly with its client.
              Widget w = Transform.scale(scale: a >= 0.999 ? 1.0 : 0.94 + 0.06 * a, child: child);
              if (slot != null && r.width > 0) {
                // Spread: move and scale the finished window as a picture;
                // its client is not asked to re-layout.
                final l = Rect.lerp(r, slot, e)!;
                final k = l.width / r.width;
                w = Transform(
                  transform: Matrix4.translationValues(l.left - r.left, l.top - r.top, 0)
                    ..multiply(Matrix4.diagonal3Values(k, k, 1)),
                  child: w,
                );
              }
              // At rest on whole pixels, as the compositor places clients.
              final at = t.live.value
                  ? Rect.fromLTRB(r.left.roundToDouble(), r.top.roundToDouble(), r.right.roundToDouble(), r.bottom.roundToDouble())
                  : r.shift(Offset(dx, 0));
              return Positioned.fromRect(
                rect: at,
                child: IgnorePointer(
                  ignoring: t.phase != _Phase.normal || spreading,
                  child: Opacity(opacity: (a * dimOut).clamp(0.0, 1.0), child: w),
                ),
              );
            },
            child: RepaintBoundary(
              key: t.boundary,
              child: GlassLevel(
                windowId: id,
                child: GlassCover(margin: 24, child: SimWindow(
                  window: t.window,
                  app: shell.appById(t.window.appId),
                  focused: focused,
                  shell: shell,
                  content: content,
                  body: t.body,
                  ownTitleBar: t.ownTitleBar,
                  revealTitle: widget.revealTitle,
                )),
              ),
            ),
          ));
      }
    }

    // Spread hit targets: hover highlight + title, click to pick, drag
    // onto a Workspace in Overview.
    if (spreading) {
      for (final entry in targets.entries) {
        final t = _tracked[entry.key]!;
        final r = Rect.lerp(t.rect, entry.value, e)!;
        children.add(Positioned.fromRect(
          key: ValueKey('spread:${entry.key}'),
          rect: r,
          child: _SpreadTile(
            window: t.window,
            interactive: interactive,
            hovered: _spreadHover == entry.key,
            progress: e.clamp(0.0, 1.0),
            onHover: (h) => setState(() => _spreadHover = h ? entry.key : (_spreadHover == entry.key ? null : _spreadHover)),
            onPick: () => shell.focusWindow(entry.key),
          ),
        ));
      }
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }
}

/// Where the dragged window will go. Plain colour, no blur: programs below it
/// need not be painted by the shell for it.
class _SnapPreviewBox extends StatelessWidget {
  const _SnapPreviewBox();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: KlaraTokens.medium,
          builder: (_, k, _) => GlassCover(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: KlaraTokens.accent.withValues(alpha: 0.22 * k),
                borderRadius: BorderRadius.circular(SimWindow.radius),
                border: Border.all(color: KlaraTokens.accent.withValues(alpha: 0.7 * k), width: 2),
              ),
            ),
          ),
        ),
      );
}

/// Invisible box over a window in Spread: highlight ring and title on
/// hover, click to choose, draggable onto a Workspace thumbnail.
class _SpreadTile extends StatelessWidget {
  const _SpreadTile({
    required this.window,
    required this.interactive,
    required this.hovered,
    required this.progress,
    required this.onHover,
    required this.onPick,
  });

  final ShellWindow window;
  final bool interactive;
  final bool hovered;
  final double progress;
  final ValueChanged<bool> onHover;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final ring = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hovered ? KlaraTokens.accent : const Color(0x00000000),
          width: 3,
        ),
      ),
    );
    final title = Positioned(
      left: -40,
      right: -40,
      bottom: -34,
      child: Center(
        child: AnimatedOpacity(
          opacity: hovered ? 1 : 0,
          duration: KlaraTokens.fast,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(9),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              window.title,
              overflow: TextOverflow.ellipsis,
              style: uiText(context, size: 12.5, weight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
    final body = Stack(clipBehavior: Clip.none, children: [Positioned.fill(child: ring), title]);
    if (!interactive) return IgnorePointer(child: body);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: Draggable<int>(
        data: window.id,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Opacity(
          opacity: 0.85,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(window.title, style: uiText(context, size: 13.5, weight: FontWeight.w600)),
          ),
        ),
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onPick, child: body),
      ),
    );
  }
}
