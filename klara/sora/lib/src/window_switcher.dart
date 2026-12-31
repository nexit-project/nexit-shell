import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';

/// Alt+Tab: the windows of all Workspaces, last used first. It stays open while
/// Alt (or Super) is held; letting go shows the chosen window.
class WindowSwitcher extends ChangeNotifier {
  WindowSwitcher(this.shell);

  final ShellController shell;

  /// Ids of windows in the order they were last used, latest first.
  List<int> _recent = [];
  bool _following = false;

  List<int> _ids = const [];
  int _index = 0;
  bool _bySuper = false;
  bool _shown = false;
  Timer? _show;

  bool get isOpen => _ids.isNotEmpty;

  /// A quick Alt+Tab changes the window without showing anything.
  bool get visible => isOpen && _shown;

  /// What there is to choose from; empty when closed.
  List<ShellWindow> get windows => [for (final id in _ids) ?shell.windowById(id)];

  int? get selected => isOpen ? _ids[_index] : null;

  /// Starts to remember which windows are used.
  void follow() {
    if (_following) return;
    _following = true;
    shell.addListener(_changed);
    _changed();
  }

  void _changed() {
    final there = {for (final w in shell.windows) w.id};
    _recent.removeWhere((id) => !there.contains(id));
    final now = shell.focusedWindow?.id;
    if (!isOpen && now != null && _recent.firstOrNull != now) _recent = [now, ..._recent.where((id) => id != now)];
    if (!isOpen || _ids.every(there.contains)) return;
    // A window closed meanwhile.
    final chosen = selected;
    final left = _ids.where(there.contains).toList();
    if (left.isEmpty) return cancel();
    _index = left.contains(chosen) ? left.indexOf(chosen!) : _index.clamp(0, left.length - 1);
    _ids = left;
    notifyListeners();
  }

  /// A dialog goes with the window it belongs to.
  int _root(int id) {
    final seen = {id};
    for (var at = id;;) {
      final p = shell.parentOf(at);
      if (p == null || !seen.add(p)) return at;
      at = p;
    }
  }

  List<int> _candidates() {
    final all = [..._recent, for (final w in shell.windows.reversed) if (!_recent.contains(w.id)) w.id];
    final roots = {for (final id in all) _root(id)};
    bool minimized(int id) => shell.windowById(id)?.minimized ?? true;
    return [...roots.where((id) => !minimized(id)), ...roots.where(minimized)];
  }

  bool get _held {
    final down = HardwareKeyboard.instance.physicalKeysPressed;
    return _bySuper
        ? down.contains(PhysicalKeyboardKey.metaLeft) || down.contains(PhysicalKeyboardKey.metaRight)
        : down.contains(PhysicalKeyboardKey.altLeft) || down.contains(PhysicalKeyboardKey.altRight);
  }

  /// Whether [event] is Alt+Tab or Super+Tab; opens the switcher then. By their
  /// places: with Shift they are other keys.
  bool opens(KeyEvent event) {
    final kb = HardwareKeyboard.instance;
    if (isOpen || event is KeyUpEvent || event.physicalKey != PhysicalKeyboardKey.tab || kb.isControlPressed) return false;
    _bySuper = false;
    if (!_held) {
      _bySuper = true;
      if (!_held) return false;
    }
    if (event is KeyDownEvent) _open(back: kb.isShiftPressed);
    return true;
  }

  void _open({required bool back}) {
    final ids = _candidates();
    if (ids.isEmpty) return;
    final focused = shell.focusedWindow;
    // On an empty desktop the first one is already another window.
    final onFirst = focused != null && _root(focused.id) == ids.first;
    _ids = ids;
    _index = back ? ids.length - 1 : (onFirst && ids.length > 1 ? 1 : 0);
    _shown = false;
    _show = Timer(const Duration(milliseconds: 120), () {
      _shown = true;
      notifyListeners();
    });
    shell.setAppGrid(false);
    shell.setModal(this, true);
    notifyListeners();
  }

  /// While it is open every key is for it.
  bool handleKey(KeyEvent event) {
    if (!isOpen) return false;
    if (!_held) {
      commit();
      return event is! KeyUpEvent;
    }
    if (event is KeyUpEvent) return false;
    final back = HardwareKeyboard.instance.isShiftPressed;
    if (event.physicalKey == PhysicalKeyboardKey.tab) {
      _step(back ? -1 : 1);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _step(1);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _step(-1);
    } else if (event.logicalKey == LogicalKeyboardKey.escape) {
      cancel();
    } else if (event.logicalKey == LogicalKeyboardKey.enter) {
      commit();
    }
    return true;
  }

  void _step(int by) {
    _index = (_index + by) % _ids.length;
    notifyListeners();
  }

  void select(int windowId) {
    final i = _ids.indexOf(windowId);
    if (i < 0 || i == _index) return;
    _index = i;
    notifyListeners();
  }

  /// Shows the chosen window.
  void commit() {
    final id = selected;
    cancel();
    final w = id == null ? null : shell.windowById(id);
    if (w == null) return;
    // The dialog used last has the keyboard again, above its window.
    final last = _recent.where((r) => _root(r) == id).firstOrNull ?? w.id;
    w.minimized ? shell.restoreWindow(w.id) : shell.focusWindow(w.id);
    if (last != w.id) shell.focusWindow(last);
  }

  void cancel() {
    if (!isOpen) return;
    _show?.cancel();
    _ids = const [];
    _index = 0;
    _shown = false;
    shell.setModal(this, false);
    notifyListeners();
  }

  @override
  void dispose() {
    _show?.cancel();
    if (_following) shell.removeListener(_changed);
    super.dispose();
  }
}

/// The row of windows in the middle of the screen.
class WindowSwitcherLayer extends StatelessWidget {
  const WindowSwitcherLayer({super.key, required this.switcher});

  final WindowSwitcher switcher;

  static const _tile = 124.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: switcher,
        builder: (context, _) {
          if (!switcher.visible) return const SizedBox.shrink();
          final windows = switcher.windows;
          return LayoutBuilder(builder: (context, room) {
            final perRow = ((room.maxWidth - 120) / _tile).floor().clamp(1, 9);
            final columns = windows.length < perRow ? windows.length : perRow;
            return Stack(fit: StackFit.expand, children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: switcher.cancel,
                // Not a hole: the click must not reach a program.
                child: const ColoredBox(color: Color(0x01000000)),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(40),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: GlassSurface(
                      borderRadius: BorderRadius.circular(24),
                      padding: const EdgeInsets.all(14),
                      child: SizedBox(
                        width: columns * _tile,
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          children: [for (final w in windows) _tileOf(context, w)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]);
          });
        },
      );

  Widget _tileOf(BuildContext context, ShellWindow w) {
    final chosen = w.id == switcher.selected;
    return MouseRegion(
      // Only when the pointer moves, not when the row appears below it.
      onHover: (_) => switcher.select(w.id),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          switcher
            ..select(w.id)
            ..commit();
        },
        child: Container(
          width: _tile,
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
          decoration: BoxDecoration(
            color: chosen ? KlaraTokens.accent.withValues(alpha: 0.3) : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Opacity(
              opacity: w.minimized ? 0.5 : 1,
              child: AppIcon(iconName: switcher.shell.appById(w.appId)?.iconName ?? 'application-x-executable', size: 64),
            ),
            const SizedBox(height: 8),
            Text(
              w.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: uiText(context, size: 12.5, weight: chosen ? FontWeight.w600 : FontWeight.w400),
            ),
          ]),
        ),
      ),
    );
  }
}
