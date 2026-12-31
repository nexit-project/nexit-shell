import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'app_entry.dart';
import 'shell_controller.dart';

/// In-process stand-in for the compositor: fakes launch latency and windows
/// so Dock and Pane behaviour can be developed on any desktop OS.
class SimulatedShell extends ShellController {
  SimulatedShell({
    required List<AppEntry> catalog,
    required List<String> pinned,
    this.launchDelay = const Duration(milliseconds: 1500),
  })  : _catalog = [...catalog],
        _pinned = [...pinned] {
    _running[filesAppId] = AppRunState.running;
    _openWindow(filesAppId);
  }

  final Duration launchDelay;
  final List<AppEntry> _catalog;
  final List<String> _pinned;
  final Map<String, AppRunState> _running = {};
  final List<ShellWindow> _windows = [];
  final Map<String, Timer> _launchTimers = {};
  String _focused = filesAppId;

  /// The window chosen last, while a dialog of it may lie above.
  int? _chosen;
  String? _spreadApp;
  bool _spreadActive = false;
  int _nextWindowId = 1;
  int _workspaceCount = 2;
  int _workspace = 0;

  @override
  List<AppEntry> get catalog => List.unmodifiable(_catalog);
  @override
  AppEntry? appById(String id) {
    for (final a in _catalog) {
      if (a.id == id) return a;
    }
    return null;
  }

  @override
  List<String> get pinnedAppIds => List.unmodifiable(_pinned);
  @override
  Map<String, AppRunState> get runningApps => Map.unmodifiable(_running);
  @override
  List<ShellWindow> get windows => List.unmodifiable(_windows);
  @override
  String get focusedAppId => _focused;
  @override
  ShellWindow? get focusedWindow {
    final w = _chosen == null ? null : _byId(_chosen!);
    if (w != null && w.appId == _focused && !w.minimized && w.workspace == _workspace) return w;
    return _topWindowOf(_focused);
  }

  @override
  String? get spreadAppId => _spreadApp;
  @override
  bool get spreadActive => _spreadActive;
  @override
  int get workspaceCount => _workspaceCount;
  @override
  int get currentWorkspace => _workspace;

  // ── Workspaces ───────────────────────────────────────────────────────────────

  @override
  void switchWorkspace(int index) {
    final i = index.clamp(0, _workspaceCount - 1);
    final changed = i != _workspace;
    _workspace = i;
    _spreadActive = false;
    _spreadApp = null;
    if (changed) _focusTopmost();
    notifyListeners();
  }

  @override
  void addWorkspace() {
    if (_workspaceCount >= 16) return;
    _workspaceCount++;
    notifyListeners();
  }

  @override
  void removeWorkspace(int index) {
    if (_workspaceCount <= 1 || index < 0 || index >= _workspaceCount) return;
    final target = index == 0 ? 0 : index - 1;
    for (var k = 0; k < _windows.length; k++) {
      final w = _windows[k];
      if (w.workspace == index) {
        _windows[k] = w.copyWith(workspace: target);
      } else if (w.workspace > index) {
        _windows[k] = w.copyWith(workspace: w.workspace - 1);
      }
    }
    _workspaceCount--;
    if (_workspace > index || _workspace >= _workspaceCount) _workspace = (_workspace - 1).clamp(0, _workspaceCount - 1);
    _focusTopmost();
    notifyListeners();
  }

  @override
  void moveWindowToWorkspace(int windowId, int workspace) {
    final w = _byId(windowId);
    if (w == null || workspace < 0 || workspace >= _workspaceCount || w.workspace == workspace) return;
    _replace(w.copyWith(workspace: workspace));
    if (w.appId == _focused) _focusTopmost();
    notifyListeners();
  }

  @override
  int openWindow(String appId, {String? title, Rect? rect}) {
    if (!_running.containsKey(appId)) _running[appId] = AppRunState.running;
    final id = _openWindow(appId, title: title, rect: rect);
    _focused = appId;
    notifyListeners();
    return id;
  }

  @override
  void setWindowTitle(int windowId, String title) {
    final w = _byId(windowId);
    if (w == null || w.title == title) return;
    _replace(w.copyWith(title: title));
    notifyListeners();
  }

  @override
  void focusDesktop() {
    if (_focused == filesAppId) return;
    _focused = filesAppId;
    notifyListeners();
  }

  @override
  void launch(String appId) {
    if (appId == launcherAppId) return setAppGrid(true);
    if (_running.containsKey(appId)) {
      activate(appId);
      return;
    }
    if (appById(appId) == null) return;
    _running[appId] = AppRunState.launching;
    notifyListeners();
    _launchTimers[appId] = Timer(launchDelay, () {
      _launchTimers.remove(appId);
      if (!_running.containsKey(appId)) return;
      _running[appId] = AppRunState.running;
      _openWindow(appId);
      _focused = appId;
      notifyListeners();
    });
  }

  @override
  void activate(String appId) {
    if (!_running.containsKey(appId)) {
      launch(appId);
      return;
    }
    if (_running[appId] == AppRunState.launching) return;
    bool here(ShellWindow w) => w.appId == appId && w.workspace == _workspace;
    if (!_windows.any((w) => here(w) && !w.minimized)) {
      final elsewhere = _windows.where((w) => w.appId == appId && !w.minimized).toList();
      final minimized = _windows.where((w) => w.appId == appId && w.minimized).toList();
      if (elsewhere.isNotEmpty) {
        // Activating an app jumps to the Workspace of its window.
        _workspace = elsewhere.last.workspace;
      } else if (minimized.isNotEmpty) {
        _replace(minimized.last.copyWith(minimized: false, workspace: _workspace));
      } else {
        _openWindow(appId);
      }
    }
    _spreadActive = false;
    _spreadApp = null;
    _chosen = null;
    // Raise all of the app's windows, keeping their relative order.
    final raised = _windows.where((w) => w.appId == appId).toList();
    _windows
      ..removeWhere((w) => w.appId == appId)
      ..addAll(raised);
    _focused = appId;
    notifyListeners();
  }

  @override
  void quit(String appId) {
    final app = appById(appId);
    if (app == null) return;
    if (closeHeldBack(appId, [for (final w in _windows) if (w.appId == appId) w.id])) return;
    _end(app);
  }

  @override
  void forceQuit(String appId) {
    if (appById(appId) case final app?) _end(app);
  }

  void _end(AppEntry app) {
    final appId = app.id;
    _windows.removeWhere((w) => w.appId == appId);
    if (!app.persistent) {
      _launchTimers.remove(appId)?.cancel();
      _running.remove(appId);
    }
    if (_focused == appId && !app.persistent) _focusTopmost();
    notifyListeners();
  }

  @override
  void focusWindow(int windowId) {
    final w = _byId(windowId);
    if (w == null) return;
    _putOnTop(w);
    _focused = w.appId;
    _workspace = w.workspace;
    _spreadActive = false;
    _spreadApp = null;
    notifyListeners();
  }

  @override
  void minimizeWindow(int windowId) {
    final w = _byId(windowId);
    if (w == null || w.minimized) return;
    _hidden.remove(windowId);
    // The app stays active after minimizing its window.
    _replace(w.copyWith(minimized: true));
    // Its dialogs wait in the Dock too, and come back with it.
    for (final d in _windows.where((d) => parentOf(d.id) == windowId && !d.minimized).toList()) {
      minimizeWindow(d.id);
    }
    notifyListeners();
  }

  @override
  void restoreWindow(int windowId) {
    final w = _byId(windowId);
    if (w == null) return;
    _windows.remove(w);
    // A minimized window comes back on the Workspace you are looking at.
    _windows.add(w.copyWith(minimized: false, workspace: w.minimized ? _workspace : w.workspace));
    for (final d in _windows.where((d) => parentOf(d.id) == windowId && d.minimized).toList()) {
      restoreWindow(d.id);
    }
    if (!w.minimized) _workspace = w.workspace;
    _focused = w.appId;
    _chosen = w.id;
    _spreadActive = false;
    _spreadApp = null;
    notifyListeners();
  }

  @override
  void closeWindow(int windowId) {
    final w = _byId(windowId);
    if (w != null && closeHeldBack(w.appId, [windowId])) return;
    _windows.removeWhere((w) => w.id == windowId);
    if (w != null && w.appId == _focused && _topWindowOf(w.appId) == null) _focusTopmost();
    notifyListeners();
  }

  @override
  void moveWindow(int windowId, Offset delta, {Offset? at}) {
    final w = _byId(windowId);
    if (w == null || w.fullscreen) return;
    final fitted = w.zoomed || w.snap != null;
    var r = w.rect.shift(delta);
    final size = w.restoreRect?.size;
    if (fitted && at != null && size != null) {
      final along = ((at.dx - r.left) / r.width).clamp(0.0, 1.0);
      r = Offset(at.dx - along * size.width, r.top) & size;
    }
    // The title bar may not slide under the Pane.
    final top = topLimit(r);
    if (r.top < top) r = r.shift(Offset(0, top - r.top));
    _replace(w.copyWith(rect: r, zoomed: false, clearSnap: true, clearRestoreRect: fitted));
    notifyListeners();
  }

  @override
  void resizeWindow(int windowId, Rect rect) {
    final w = _byId(windowId);
    if (w == null || w.fullscreen) return;
    // A real client would answer the configure with a commit; here we
    // "commit" immediately.
    _replace(w.copyWith(rect: rect, zoomed: false, clearSnap: true, clearRestoreRect: w.zoomed || w.snap != null));
    notifyListeners();
  }

  @override
  void toggleZoom(int windowId) {
    final w = _byId(windowId);
    if (w == null || w.fullscreen) return;
    if (w.zoomed) {
      _replace(w.copyWith(rect: _reachable(w.restoreRect ?? w.rect), zoomed: false, clearRestoreRect: true));
    } else {
      _replace(w.copyWith(rect: workAreaOf(w.rect), zoomed: true, clearSnap: true, restoreRect: w.snap != null ? w.restoreRect : w.rect));
    }
    _raise(windowId);
    notifyListeners();
  }

  @override
  void snapWindow(int windowId, SnapZone? zone, {Rect? on}) {
    final w = _byId(windowId);
    if (w == null || w.fullscreen) return;
    final fitted = w.zoomed || w.snap != null;
    if (zone == null) {
      if (!fitted) return;
      _replace(w.copyWith(rect: _reachable(w.restoreRect ?? w.rect), zoomed: false, clearSnap: true, clearRestoreRect: true));
    } else {
      if (sizeLimits(windowId).fixed) return;
      _replace(w.copyWith(
        rect: zone.within(workAreaOf(on ?? w.rect), sizeLimits(windowId)),
        snap: zone,
        zoomed: false,
        restoreRect: fitted ? w.restoreRect : w.rect,
      ));
    }
    _raise(windowId);
    notifyListeners();
  }

  @override
  void toggleFullscreen(int windowId) {
    final w = _byId(windowId);
    if (w == null) return;
    if (w.fullscreen) {
      _replace(w.copyWith(rect: _reachable(w.restoreRect ?? w.rect), fullscreen: false, clearRestoreRect: true));
    } else {
      // A zoomed or snapped window leaves fullscreen back to its former rect.
      final back = w.zoomed || w.snap != null ? (w.restoreRect ?? w.rect) : w.rect;
      _replace(w.copyWith(
        rect: screenOf(w.rect).rect,
        fullscreen: true,
        zoomed: false,
        clearSnap: true,
        restoreRect: back,
      ));
    }
    _raise(windowId);
    notifyListeners();
  }

  Size _screen = const Size(1440, 900);
  Rect _workArea = const Rect.fromLTWH(0, 30, 1440, 780);

  @override
  Size get screenSize => _screen;
  @override
  Rect get workArea => _workArea;

  @override
  void setScreen(Size screen, Rect workArea) {
    if (screen == _screen && workArea == _workArea) return;
    _screen = screen;
    _workArea = workArea;
    _refit();
    notifyListeners();
  }

  /// Keeps zoomed, snapped and fullscreen windows fitted to their screen.
  void _refit() {
    for (final w in _windows.toList()) {
      if (w.fullscreen) _replace(w.copyWith(rect: screenOf(w.rect).rect));
      if (w.zoomed) _replace(w.copyWith(rect: workAreaOf(w.rect)));
      if (w.snap case final zone?) _replace(w.copyWith(rect: zone.within(workAreaOf(w.rect), sizeLimits(w.id))));
    }
  }

  List<ShellScreen> _screens = const [];

  @override
  List<ShellScreen> get screens => _screens.isEmpty ? super.screens : _screens;

  /// Monitors came, went or moved. Windows stay on theirs; those of one that
  /// is gone come to the primary.
  @protected
  void setScreens(List<ShellScreen> list) {
    if (list.isEmpty || listEquals(list, _screens)) return;
    final before = {for (final w in _windows) w.id: screenOf(w.rect)};
    final oldPrimary = primaryScreen;
    final had = _screens.isNotEmpty;
    _screens = List.unmodifiable(list);
    _workArea = _workArea.shift(primaryScreen.topLeft - oldPrimary.topLeft);
    for (final w in had ? _windows.toList() : const <ShellWindow>[]) {
      final was = before[w.id]!;
      final now = _screens.where((s) => s.name == was.name).firstOrNull?.rect ?? primaryScreen;
      final by = now.topLeft - was.rect.topLeft;
      final r = w.rect.shift(by);
      // One that fills its screen is measured again below.
      _replace(w.copyWith(rect: w.fullscreen || w.zoomed || w.snap != null ? now : _reachable(r), restoreRect: w.restoreRect?.shift(by)));
    }
    _refit();
    notifyListeners();
  }

  /// [r], or as near as its title bar can be got hold of.
  Rect _reachable(Rect r) {
    if (_screens.isEmpty) return r;
    final seen = _screens.any((s) {
      final bar = Rect.fromLTWH(r.left, r.top, r.width, 30).intersect(s.rect);
      return bar.width >= 60 && bar.height >= 20;
    });
    if (seen && r.top >= topLimit(r)) return r;
    final area = workAreaOf(r);
    double fit(double v, double lo, double hi) => hi < lo ? lo : v.clamp(lo, hi);
    return Offset(fit(r.left, area.left, area.right - r.width), fit(r.top, area.top, area.bottom - r.height)) & r.size;
  }

  @override
  void setPinned(String appId, bool pinned) {
    if (pinned && !_pinned.contains(appId)) {
      _pinned.add(appId);
    } else if (!pinned) {
      _pinned.remove(appId);
    }
    notifyListeners();
  }

  @override
  void movePinned(String appId, int toIndex) {
    final from = _pinned.indexOf(appId);
    if (from < 0) return;
    // [toIndex] counts what the Dock shows; an app that is not there (yet)
    // keeps its place next to the one before it.
    final shown = [for (final id in _pinned) if (id != appId && appById(id) != null) id];
    final i = toIndex.clamp(0, shown.length);
    final rest = [..._pinned]..removeAt(from);
    final to = i == 0 ? 0 : rest.indexOf(shown[i - 1]) + 1;
    if (from == to) return;
    _pinned
      ..removeAt(from)
      ..insert(to, appId);
    notifyListeners();
  }

  /// Windows that Hide put away; Show All brings these back, not the ones
  /// minimized one by one.
  final Set<int> _hidden = {};

  void _hide(bool Function(ShellWindow) which) {
    for (final w in _windows.where((w) => !w.minimized && which(w)).toList()) {
      _hidden.add(w.id);
      _replace(w.copyWith(minimized: true));
    }
  }

  @override
  void performMenuAction(String appId, String actionId) {
    if (dispatchToInProcessApp(appId, actionId)) return;
    final top = appId == _focused ? focusedWindow : _topWindowOf(appId);
    switch (actionId) {
      case 'quit':
        quit(appId);
      case 'new_window':
        _openWindow(appId);
        _focused = appId;
        notifyListeners();
      case 'close_window':
        if (top != null) closeWindow(top.id);
      case 'minimize':
        if (top != null) minimizeWindow(top.id);
      case 'zoom':
        if (top != null) toggleZoom(top.id);
      case 'snap_left':
        if (top != null) snapTowards(top.id, AxisDirection.left);
      case 'snap_right':
        if (top != null) snapTowards(top.id, AxisDirection.right);
      case 'enter_fullscreen':
        if (top != null) toggleFullscreen(top.id);
      case 'hide':
        _hide((w) => w.appId == appId);
        _focusTopmost();
        notifyListeners();
      case 'hide_others':
        _hide((w) => w.appId != appId);
        notifyListeners();
      case 'show_all':
        for (final w in _windows.where((w) => w.minimized && _hidden.contains(w.id)).toList()) {
          _replace(w.copyWith(minimized: false));
        }
        _hidden.clear();
        notifyListeners();
      case 'bring_all_to_front':
        activate(appId);
      case 'klara_settings':
        launch('settings');
      case 'pod_store':
        launch('store');
      default:
        if (onAppAction?.call(appId, actionId) ?? false) return;
        debugPrint('[SimulatedShell] menu action "$actionId" for $appId (not simulated)');
    }
  }

  @override
  void requestSpread(String? appId) {
    _spreadApp = appId;
    _spreadActive = true;
    notifyListeners();
  }

  @override
  void dismissSpread() {
    if (!_spreadActive) return;
    _spreadApp = null;
    _spreadActive = false;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final t in _launchTimers.values) {
      t.cancel();
    }
    super.dispose();
  }

  // ── hooks for real backends (WaylandShell) ──────────────────────────────

  /// Id the next window will get (lets a backend map ids before listeners run).
  @protected
  int get nextWindowId => _nextWindowId;

  /// Add an app discovered at runtime (a client with an unknown app id).
  @protected
  void registerApp(AppEntry app) {
    if (appById(app.id) == null) _catalog.add(app);
  }

  /// Add an app or replace its entry (installed, updated).
  @protected
  void putApp(AppEntry app) {
    final i = _catalog.indexWhere((a) => a.id == app.id);
    i < 0 ? _catalog.add(app) : _catalog[i] = app;
    notifyListeners();
  }

  /// Forget an app (uninstalled), also in the Dock.
  @protected
  void removeApp(String appId) {
    _catalog.removeWhere((a) => a.id == appId);
    _pinned.remove(appId);
    notifyListeners();
  }

  /// Set (or clear, with null) an app's run state without opening windows.
  @protected
  void setRunState(String appId, AppRunState? state) {
    if (state == null) {
      if (appById(appId)?.persistent ?? false) return;
      _launchTimers.remove(appId)?.cancel();
      _running.remove(appId);
      if (_focused == appId) _focusTopmost();
    } else {
      _running[appId] = state;
    }
    notifyListeners();
  }

  /// Replace a window's state (e.g. the size a client committed).
  @protected
  void updateWindow(ShellWindow w) {
    _replace(w);
    notifyListeners();
  }

  // ── helpers ──────────────────────────────────────────────────────────────

  int _openWindow(String appId, {String? title, Rect? rect}) {
    final n = _nextWindowId++;
    _chosen = null;
    final cascade = (n % 8) * 30.0;
    _windows.add(ShellWindow(
      id: n,
      appId: appId,
      title: title ?? appById(appId)?.name ?? appId,
      rect: rect == null ? primaryScreen.topLeft + Offset(180 + cascade, 90 + cascade) & (appById(appId)?.windowSize ?? const Size(760, 470)) : _reachable(rect),
      workspace: _workspace,
    ));
    return n;
  }

  ShellWindow? _byId(int id) {
    for (final w in _windows) {
      if (w.id == id) return w;
    }
    return null;
  }

  ShellWindow? _topWindowOf(String appId) {
    for (final w in _windows.reversed) {
      if (w.appId == appId && !w.minimized && w.workspace == _workspace) return w;
    }
    return null;
  }

  void _raise(int windowId) {
    final w = _byId(windowId);
    if (w == null) return;
    _putOnTop(w);
    _focused = w.appId;
  }

  void _putOnTop(ShellWindow w) {
    _chosen = w.id;
    final seen = {w.id};
    void up(ShellWindow w) {
      _windows
        ..remove(w)
        ..add(w);
      // Its dialogs come along and stay above it.
      for (final d in _windows.where((d) => parentOf(d.id) == w.id).toList()) {
        if (seen.add(d.id)) up(d);
      }
    }

    up(w);
  }

  void _replace(ShellWindow w) {
    final i = _windows.indexWhere((x) => x.id == w.id);
    if (i >= 0) _windows[i] = w;
  }

  void _focusTopmost() {
    for (final w in _windows.reversed) {
      if (!w.minimized && w.workspace == _workspace) {
        _focused = w.appId;
        return;
      }
    }
    _focused = filesAppId;
  }
}
