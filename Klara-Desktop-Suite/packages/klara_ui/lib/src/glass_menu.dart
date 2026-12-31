import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';

import 'controls.dart';
import 'glass_settings.dart';
import 'glass_surface.dart';
import 'screens.dart';
import 'tokens.dart';

/// A drop-down / context menu panel in Klara glass.
///
/// Mouse: hover highlights, click selects. Keyboard: ↑/↓ move the highlight
/// (skipping dividers and disabled items), Enter/Space select, Esc dismisses,
/// → opens a submenu; else ←/→ are forwarded so a menu bar can move to the
/// neighbouring menu. What does not fit on the screen scrolls.
class GlassMenuPanel extends StatefulWidget {
  const GlassMenuPanel({
    super.key,
    required this.items,
    required this.onSelected,
    this.onDismiss,
    this.onLeft,
    this.onRight,
    this.onSubmenu,
    this.onEnter,
    this.minWidth = 220,
    this.autofocus = true,
    this.selectFirst = false,
  });

  final List<MenuEntry> items;
  final ValueChanged<MenuAction> onSelected;
  final VoidCallback? onDismiss;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;

  /// A submenu opened or closed, by its id.
  final void Function(String id, bool open)? onSubmenu;

  /// The pointer came in.
  final VoidCallback? onEnter;
  final double minWidth;
  final bool autofocus;

  /// It was opened with the keyboard.
  final bool selectFirst;

  @override
  State<GlassMenuPanel> createState() => _GlassMenuPanelState();
}

class _GlassMenuPanelState extends State<GlassMenuPanel> {
  int? _highlight;

  /// `autofocus` alone gives way to the menu this one replaces.
  final FocusNode _focus = FocusNode();

  // ── submenus ─────────────────────────────────────────────────────────────

  String? _sub;

  /// It was opened with the keyboard, which it then has.
  bool _subHasKeys = false;
  Timer? _subTimer;
  final OverlayPortalController _portal = OverlayPortalController();
  final Map<String, GlobalKey> _rows = {};

  void _openSub(MenuSub s, {bool keys = false}) {
    _subTimer?.cancel();
    if (!s.enabled) return;
    if (_sub == s.id) {
      if (keys && !_subHasKeys) setState(() => _subHasKeys = true);
      return;
    }
    _tellClosed();
    setState(() {
      _sub = s.id;
      _subHasKeys = keys;
    });
    _portal.show();
    widget.onSubmenu?.call(s.id, true);
  }

  void _tellClosed() {
    final id = _sub;
    _sub = null;
    if (id != null) widget.onSubmenu?.call(id, false);
  }

  void _closeSub() {
    _subTimer?.cancel();
    if (_sub == null) return;
    setState(_tellClosed);
    _portal.hide();
    _focus.requestFocus();
  }

  /// On the way to an open submenu the pointer crosses other entries.
  void _pointAt(int i, MenuEntry e) {
    setState(() => _highlight = _selectable(i) ? i : null);
    _subTimer?.cancel();
    if (e is MenuSub ? _sub == e.id : _sub == null) return;
    _subTimer = Timer(Duration(milliseconds: _sub == null ? 120 : 220), () {
      if (mounted) e is MenuSub && e.enabled ? _openSub(e) : _closeSub();
    });
  }

  Widget _submenu(BuildContext context) {
    final i = widget.items.indexWhere((e) => e is MenuSub && e.id == _sub);
    final box = _rows[_sub]?.currentContext?.findRenderObject() as RenderBox?;
    if (i < 0 || box == null || !box.attached || !box.hasSize) return const SizedBox();
    final row = box.localToGlobal(Offset.zero) & box.size;
    final s = widget.items[i] as MenuSub;
    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _SubmenuLayoutDelegate(row: row, screen: ScreensScope.at(context, row.center)),
        child: GlassMenuPanel(
          key: ValueKey(s.id),
          items: s.items,
          onSelected: widget.onSelected,
          onDismiss: widget.onDismiss,
          onLeft: _closeSub,
          onRight: widget.onRight,
          onSubmenu: widget.onSubmenu,
          onEnter: () {
            _subTimer?.cancel();
            widget.onEnter?.call();
            if (_highlight != i) setState(() => _highlight = i);
          },
          minWidth: 180,
          autofocus: _subHasKeys,
          selectFirst: _subHasKeys,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (!widget.autofocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      if (widget.selectFirst) _move(1);
    });
  }

  @override
  void didUpdateWidget(GlassMenuPanel old) {
    super.didUpdateWidget(old);
    if (widget.autofocus && !old.autofocus) {
      _focus.requestFocus();
      if (_highlight == null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _move(1) : null);
    }
    if ((_highlight ?? 0) >= widget.items.length) _highlight = null;
  }

  @override
  void dispose() {
    _subTimer?.cancel();
    _tellClosed();
    _focus.dispose();
    super.dispose();
  }

  bool _selectable(int i) {
    final e = widget.items[i];
    return switch (e) { MenuAction(:final enabled) || MenuSub(:final enabled) => enabled, MenuDivider() => false };
  }

  void _move(int dir) {
    final n = widget.items.length;
    if (n == 0) return;
    var i = _highlight ?? (dir > 0 ? -1 : n);
    for (var step = 0; step < n; step++) {
      i = (i + dir) % n;
      if (i < 0) i += n;
      if (_selectable(i)) {
        setState(() => _highlight = i);
        final row = _rowAt(i).currentContext;
        if (row != null) Scrollable.ensureVisible(row, alignmentPolicy: ScrollPositionAlignmentPolicy.explicit, alignment: 0.5);
        return;
      }
    }
  }

  final Map<int, GlobalKey> _keys = {};
  GlobalKey _rowAt(int i) => switch (widget.items[i]) {
        MenuSub(:final id) => _rows.putIfAbsent(id, GlobalKey.new),
        _ => _keys.putIfAbsent(i, GlobalKey.new),
      };

  MenuEntry? get _current => switch (_highlight) { final i? => widget.items.elementAtOrNull(i), null => null };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (key == LogicalKeyboardKey.arrowLeft && widget.onLeft != null) {
      widget.onLeft!();
    } else if (_current case final MenuSub s when s.enabled && _opens.contains(key)) {
      _openSub(s, keys: true);
    } else if (key == LogicalKeyboardKey.arrowRight && widget.onRight != null) {
      widget.onRight!();
    } else if (key == LogicalKeyboardKey.escape) {
      widget.onDismiss?.call();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      final h = _highlight;
      if (h != null && _selectable(h)) widget.onSelected(widget.items[h] as MenuAction);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static final _opens = {LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter, LogicalKeyboardKey.space};

  @override
  Widget build(BuildContext context) {
    final s = GlassSettings.of(context);
    final fg = s.dark ? const Color(0xEBFFFFFF) : const Color(0xE0000000);
    final secondary = fg.withValues(alpha: 0.45);
    final disabled = fg.withValues(alpha: 0.28);

    final rows = <Widget>[];
    for (var i = 0; i < widget.items.length; i++) {
      final entry = widget.items[i];
      switch (entry) {
        case MenuDivider():
          rows.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
            child: Container(height: 1, color: fg.withValues(alpha: 0.10)),
          ));
        case MenuAction() || MenuSub():
          final (label, enabled, checked, shortcut) = switch (entry) {
            MenuAction() => (entry.label, entry.enabled, entry.checked, entry.shortcut),
            MenuSub() => (entry.label, entry.enabled, false, null),
            MenuDivider() => ('', false, false, null),
          };
          final hl = _highlight == i && enabled;
          final color = !enabled ? disabled : (hl ? const Color(0xFFFFFFFF) : fg);
          rows.add(MouseRegion(
            key: _rowAt(i),
            onEnter: (_) => _pointAt(i, entry),
            onExit: (_) => setState(() => _highlight = _highlight == i && !(entry is MenuSub && _sub == entry.id) ? null : _highlight),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: !enabled ? null : () => entry is MenuSub ? _openSub(entry) : widget.onSelected(entry as MenuAction),
              child: Container(
                height: KlaraTokens.menuItemHeight,
                padding: const EdgeInsets.only(left: 6, right: 10),
                decoration: BoxDecoration(
                  color: hl ? KlaraTokens.accent : null,
                  borderRadius: BorderRadius.circular(KlaraTokens.menuItemRadius),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      child: checked ? Text('✓', style: TextStyle(fontSize: 12, color: color)) : null,
                    ),
                    Text.rich(symbolText(label), style: TextStyle(color: color)),
                    const SizedBox(width: 28),
                    const Spacer(),
                    if (entry is MenuSub) Text('›', style: TextStyle(fontSize: 16, height: 1, color: hl ? const Color(0xD9FFFFFF) : (enabled ? secondary : disabled))),
                    if (shortcut != null)
                      Text.rich(
                        symbolText(shortcut),
                        style: TextStyle(
                          fontSize: 13,
                          color: hl ? const Color(0xD9FFFFFF) : (enabled ? secondary : disabled),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ));
      }
    }

    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _submenu,
      child: MouseRegion(
        onEnter: (_) => widget.onEnter?.call(),
        child: Focus(
          focusNode: _focus,
          onKeyEvent: _onKey,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(KlaraTokens.menuRadius),
            padding: const EdgeInsets.all(5),
            blurSigma: 30,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: widget.minWidth),
              child: IntrinsicWidth(
                child: DefaultTextStyle(
                  style: KlaraTokens.text.copyWith(color: fg),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: rows,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Handle to an open glass menu.
class GlassMenuHandle {
  GlassMenuHandle._(this._completer);

  final Completer<MenuAction?> _completer;
  late final OverlayEntry _entry;

  /// Completes with the chosen action, or null when dismissed.
  Future<MenuAction?> get result => _completer.future;

  bool get isOpen => !_completer.isCompleted;

  void close([MenuAction? action]) {
    if (_completer.isCompleted) return;
    _entry.remove();
    _completer.complete(action);
  }
}

/// How a menu sits relative to its anchor point.
enum GlassMenuAlign { start, center, end }

/// Opens a glass menu in the root overlay.
///
/// [anchor] is in global coordinates. With [above] the menu grows upward
/// (Dock); [align] picks which edge of the menu meets anchor.dx.
/// [barrierInsets] leaves a band uncovered by the dismiss barrier so the
/// Pane can switch menus on hover while one is open. After each of [changes]
/// the open menu shows what [current] returns.
GlassMenuHandle showGlassMenu({
  required BuildContext context,
  required Offset anchor,
  required List<MenuEntry> items,
  bool above = false,
  GlassMenuAlign align = GlassMenuAlign.start,
  EdgeInsets barrierInsets = EdgeInsets.zero,
  VoidCallback? onLeft,
  VoidCallback? onRight,
  Listenable? changes,
  List<MenuEntry> Function()? current,
  void Function(String id, bool open)? onSubmenu,
}) {
  final handle = GlassMenuHandle._(Completer<MenuAction?>());
  final glass = GlassSettings.of(context);
  handle._entry = OverlayEntry(
    builder: (_) => GlassSettings(
      data: glass,
      child: _GlassMenuLayer(
        anchor: anchor,
        items: items,
        changes: changes,
        current: current,
        onSubmenu: onSubmenu,
        above: above,
        align: align,
        barrierInsets: barrierInsets,
        onClose: handle.close,
        onLeft: onLeft,
        onRight: onRight,
      ),
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(handle._entry);
  return handle;
}

/// Opens a panel with any content where [showGlassMenu] would open a menu.
/// [builder] gets a way to close it. ←/→ go to [onLeft]/[onRight] unless a
/// text field wants them.
GlassMenuHandle showGlassPanel({
  required BuildContext context,
  required Offset anchor,
  required Widget Function(BuildContext context, VoidCallback close) builder,
  GlassMenuAlign align = GlassMenuAlign.start,
  EdgeInsets barrierInsets = EdgeInsets.zero,
  VoidCallback? onLeft,
  VoidCallback? onRight,
}) {
  final handle = GlassMenuHandle._(Completer<MenuAction?>());
  final scope = FocusScopeNode();
  handle.result.whenComplete(() => WidgetsBinding.instance.addPostFrameCallback((_) => scope.dispose()));
  handle._entry = OverlayEntry(
    builder: (context) => _GlassMenuLayer(
      anchor: anchor,
      items: const [],
      above: false,
      align: align,
      barrierInsets: barrierInsets,
      onClose: handle.close,
      child: FocusScope(
        node: scope,
        onKeyEvent: (_, e) {
          if (e is KeyUpEvent) return KeyEventResult.ignored;
          final typing = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
          if (e.logicalKey == LogicalKeyboardKey.escape) {
            handle.close();
          } else if (!typing && e.logicalKey == LogicalKeyboardKey.arrowLeft && onLeft != null) {
            onLeft();
          } else if (!typing && e.logicalKey == LogicalKeyboardKey.arrowRight && onRight != null) {
            onRight();
          } else {
            return KeyEventResult.ignored;
          }
          return KeyEventResult.handled;
        },
        child: GlassSurface(
          borderRadius: BorderRadius.circular(KlaraTokens.menuRadius + 4),
          padding: const EdgeInsets.all(7),
          blurSigma: 30,
          child: DefaultTextStyle(style: KlaraTokens.text, child: Builder(builder: (context) => builder(context, handle.close))),
        ),
      ),
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(handle._entry);
  // `autofocus` alone gives way to the panel this one replaces.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (handle.isOpen) scope.requestFocus();
  });
  return handle;
}

class _GlassMenuLayer extends StatelessWidget {
  const _GlassMenuLayer({
    required this.anchor,
    required this.items,
    required this.above,
    required this.align,
    required this.barrierInsets,
    required this.onClose,
    this.onLeft,
    this.onRight,
    this.changes,
    this.current,
    this.onSubmenu,
    this.child,
  });

  final Listenable? changes;
  final List<MenuEntry> Function()? current;
  final void Function(String id, bool open)? onSubmenu;

  /// Instead of a menu of [items].
  final Widget? child;
  final Offset anchor;
  final List<MenuEntry> items;
  final bool above;
  final GlassMenuAlign align;
  final EdgeInsets barrierInsets;
  final void Function([MenuAction?]) onClose;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          left: barrierInsets.left,
          top: barrierInsets.top,
          right: barrierInsets.right,
          bottom: barrierInsets.bottom,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => onClose(),
            onSecondaryTapDown: (_) => onClose(),
            // Not quite invisible: Klara gives clicks on fully transparent
            // pixels to the client window below.
            child: const ColoredBox(color: Color(0x01000000)),
          ),
        ),
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _MenuLayoutDelegate(anchor: anchor, above: above, align: align, below: child != null || changes != null, screen: ScreensScope.at(context, anchor)),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: KlaraTokens.fast,
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(offset: Offset(0, (1 - t) * (above ? 4 : -4)), child: child),
              ),
              child: child ??
                  ListenableBuilder(
                    listenable: Listenable.merge([changes]),
                    builder: (_, __) => GlassMenuPanel(
                      items: changes == null ? items : current?.call() ?? items,
                      onSelected: onClose,
                      onDismiss: onClose,
                      onLeft: onLeft,
                      onRight: onRight,
                      onSubmenu: onSubmenu,
                    ),
                  ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuLayoutDelegate extends SingleChildLayoutDelegate {
  _MenuLayoutDelegate({required this.anchor, required this.above, required this.align, this.below = false, this.screen});

  /// The monitor to stay on; null = all there is.
  final Rect? screen;

  /// Stays under the anchor and scrolls instead of moving up.
  final bool below;
  final Offset anchor;
  final bool above;
  final GlassMenuAlign align;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final s = screen ?? Offset.zero & constraints.biggest;
    return BoxConstraints(maxWidth: s.width, maxHeight: below ? math.max(0, s.bottom - anchor.dy - 8) : s.height);
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    var x = switch (align) {
      GlassMenuAlign.start => anchor.dx,
      GlassMenuAlign.center => anchor.dx - child.width / 2,
      GlassMenuAlign.end => anchor.dx - child.width,
    };
    var y = above ? anchor.dy - child.height : anchor.dy;
    final s = screen ?? Offset.zero & size;
    x = x.clamp(s.left + 6, math.max(s.left + 6, s.right - child.width - 6));
    y = y.clamp(s.top, math.max(s.top, s.bottom - child.height));
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_MenuLayoutDelegate old) =>
      old.anchor != anchor || old.above != above || old.align != align || old.screen != screen;
}

/// Beside the entry it belongs to: on the right, or the left where that is
/// off the screen.
class _SubmenuLayoutDelegate extends SingleChildLayoutDelegate {
  _SubmenuLayoutDelegate({required this.row, this.screen});

  final Rect row;
  final Rect? screen;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final s = screen ?? Offset.zero & constraints.biggest;
    return BoxConstraints(maxWidth: s.width, maxHeight: math.max(0, s.height - KlaraTokens.paneHeight - 12));
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final s = screen ?? Offset.zero & size;
    final right = row.right + 3, left = row.left - child.width - 3;
    final x = right + child.width <= s.right - 6 || left < s.left + 6 ? right : left;
    final top = s.top + KlaraTokens.paneHeight + 4;
    return Offset(x, (row.top - 5).clamp(top, math.max(top, s.bottom - child.height - 8)));
  }

  @override
  bool shouldRelayout(_SubmenuLayoutDelegate old) => old.row != row || old.screen != screen;
}
