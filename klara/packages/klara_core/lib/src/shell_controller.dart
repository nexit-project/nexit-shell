import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'app_entry.dart';

enum AppRunState { launching, running }

/// The half or quarter of a screen a window is snapped to.
enum SnapZone {
  left(-1, 0),
  right(1, 0),
  topLeft(-1, -1),
  topRight(1, -1),
  bottomLeft(-1, 1),
  bottomRight(1, 1);

  const SnapZone(this.x, this.y);

  /// Side of the screen: -1 left, 1 right.
  final int x;

  /// -1 top, 0 the full height, 1 bottom.
  final int y;

  static SnapZone at(int x, int y) => values.firstWhere((z) => z.x == x && z.y == y);

  /// This part of [area]. A window that cannot get so small, or so large,
  /// stays in the outer corner.
  Rect within(Rect area, [SizeLimits limits = const SizeLimits(min: Size.zero)]) {
    final w = math.max(limits.min.width, math.min(limits.max.width, x < 0 ? (area.width / 2).floorToDouble() : area.width - (area.width / 2).floorToDouble()));
    final half = (area.height / 2).floorToDouble();
    final h = math.max(limits.min.height, math.min(limits.max.height, y == 0 ? area.height : y < 0 ? half : area.height - half));
    // The title bar stays in reach, whatever the size.
    return Rect.fromLTWH(x < 0 ? area.left : math.max(area.left, area.right - w), y > 0 ? math.max(area.top, area.bottom - h) : area.top, w, h);
  }
}

/// Where a dragged window goes when it is let go: a [zone], or (null) all of
/// the work area.
typedef SnapPreview = ({int windowId, SnapZone? zone, Rect rect});

/// A top-level window (an `xdg_toplevel` once the Wayland backend exists).
///
/// The shell UI never animates by itself deciding state: it diffs the
/// previous and current [ShellWindow] and animates the transition
/// (appear, close, minimize ↔ restore, zoom, fullscreen, workspace change).
/// So a backend only has to report state; no separate animation events.
@immutable
class ShellWindow {
  const ShellWindow({
    required this.id,
    required this.appId,
    required this.title,
    required this.rect,
    this.workspace = 0,
    this.minimized = false,
    this.zoomed = false,
    this.fullscreen = false,
    this.restoreRect,
    this.snap,
  });

  final int id;
  final String appId;
  final String title;

  /// Last *committed* geometry, in desktop coordinates.
  final Rect rect;

  /// Index of the Workspace (virtual desktop) the window lives on.
  final int workspace;
  final bool minimized;

  /// Filling the work area (⌥ + green button / double-click title).
  final bool zoomed;

  /// Covering the whole screen; Pane and Dock hide.
  final bool fullscreen;

  /// Geometry to go back to when leaving zoom, fullscreen or [snap].
  final Rect? restoreRect;

  /// Snapped to a half or quarter of its screen.
  final SnapZone? snap;

  /// Geometry change that the UI should animate (vs. follow a drag 1:1).
  bool modeDiffers(ShellWindow other) => zoomed != other.zoomed || fullscreen != other.fullscreen || snap != other.snap;

  ShellWindow copyWith({
    String? title,
    Rect? rect,
    int? workspace,
    bool? minimized,
    bool? zoomed,
    bool? fullscreen,
    Rect? restoreRect,
    bool clearRestoreRect = false,
    SnapZone? snap,
    bool clearSnap = false,
  }) =>
      ShellWindow(
        id: id,
        appId: appId,
        title: title ?? this.title,
        rect: rect ?? this.rect,
        workspace: workspace ?? this.workspace,
        minimized: minimized ?? this.minimized,
        zoomed: zoomed ?? this.zoomed,
        fullscreen: fullscreen ?? this.fullscreen,
        restoreRect: clearRestoreRect ? null : (restoreRect ?? this.restoreRect),
        snap: clearSnap ? null : (snap ?? this.snap),
      );
}

/// How small and how large a window may get, its title bar included.
class SizeLimits {
  const SizeLimits({this.min = const Size(380, 260), this.max = Size.infinite});

  final Size min;
  final Size max;

  /// A window that cannot be resized: no grips, no zoom.
  bool get fixed => max.width <= min.width && max.height <= min.height;

  /// [r] with the edge or corner [side] dragged by [d]. The opposite edge
  /// stays where it is and the top not above [top].
  Rect resize(Rect r, Alignment side, Offset d, {double top = double.negativeInfinity}) {
    double fit(double v, double lo, double hi) => math.max(lo, math.min(hi, v));
    var Rect(left: l, top: t, right: rr, bottom: b) = r;
    if (side.x < 0) l = rr - fit(r.width - d.dx, min.width, max.width);
    if (side.x > 0) rr = l + fit(r.width + d.dx, min.width, max.width);
    if (side.y < 0) t = b - fit(r.height - d.dy, min.height, math.min(max.height, b - top));
    if (side.y > 0) b = t + fit(r.height + d.dy, min.height, max.height);
    return Rect.fromLTRB(l, t, rr, b);
  }
}

/// A monitor and its place on the desktop, which spans all of them.
class ShellScreen {
  const ShellScreen(this.name, this.rect, {this.primary = false});

  final String name;
  final Rect rect;

  /// Has Pane, Dock and dialogs.
  final bool primary;

  @override
  bool operator ==(Object o) => o is ShellScreen && o.name == name && o.rect == rect && o.primary == primary;
  @override
  int get hashCode => Object.hash(name, rect, primary);
}

/// Handles menu actions for an app that runs inside the shell process
/// (Klara Files today). Returns true when it handled the action.
typedef InProcessMenuHandler = bool Function(String actionId);

/// Asked before windows of an app drawn by the shell close. Return true to
/// keep them for now (the app asks the user and closes them itself).
typedef CloseGuard = bool Function(List<int> windowIds);

/// The contract between the shell UI (Dock, Pane, Sora) and whatever runs
/// the apps: [SimulatedShell] today, the Klara Wayland compositor later.
abstract class ShellController extends ChangeNotifier {
  /// Every installed app.
  List<AppEntry> get catalog;

  /// App ids kept in the Dock, in Dock order.
  List<String> get pinnedAppIds;

  /// Running apps in launch order.
  Map<String, AppRunState> get runningApps;

  /// Apps that ask for attention without having been used just now; their
  /// Dock icon bounces.
  Set<String> get attentionApps => const {};

  /// Windows of all Workspaces in stacking order: first is bottom, last is top.
  List<ShellWindow> get windows;

  /// The app whose menus the Pane shows. Never null: falls back to Klara Files.
  String get focusedAppId;

  // ── Workspaces ───────────────────────────────────────────────────────────────

  int get workspaceCount;
  int get currentWorkspace;

  /// Show Workspace [index]; its windows slide in, focus follows.
  void switchWorkspace(int index);
  void addWorkspace();

  /// Remove a Workspace; its windows move to the neighbouring one.
  void removeWorkspace(int index);
  void moveWindowToWorkspace(int windowId, int workspace);

  /// Windows of the current Workspace, bottom to top.
  List<ShellWindow> get workspaceWindows => [
        for (final w in windows)
          if (w.workspace == currentWorkspace) w,
      ];

  // ── Spread / Overview ─────────────────────────────────────────────

  /// Whether windows are currently spread out.
  bool get spreadActive;

  /// App whose windows are spread out; null while [spreadActive] means
  /// Overview (all windows of the current Workspace + Workspaces bar).
  String? get spreadAppId;

  /// [appId] null = Overview.
  void requestSpread(String? appId);
  void dismissSpread();

  // ── app grid and modal shell UI ─────────────────────────────────────────

  bool _appGrid = false;
  bool get appGridOpen => _appGrid;

  void setAppGrid(bool open) {
    if (open == _appGrid) return;
    _appGrid = open;
    if (open && spreadActive) dismissSpread();
    notifyListeners();
  }

  final Set<Object> _modal = {};

  /// A dialog (or the lock screen) of [owner] is up or gone.
  void setModal(Object owner, bool modal) {
    if (modal ? _modal.add(owner) : _modal.remove(owner)) notifyListeners();
  }

  bool _menuOpen = false;

  /// A menu of the Pane is open. The keys are the shell's, but the window
  /// below stays the active one: its program must not see it as left.
  bool get menuOpen => _menuOpen;
  set menuOpen(bool open) {
    if (open == _menuOpen) return;
    _menuOpen = open;
    notifyListeners();
  }

  /// The shell's own UI needs the keyboard, whatever window is on top.
  bool get shellTakesKeyboard => spreadActive || _appGrid || _modal.isNotEmpty;

  // ── apps & windows ───────────────────────────────────────────────────────

  AppEntry? appById(String id) {
    for (final app in catalog) {
      if (app.id == id) return app;
    }
    return null;
  }

  AppEntry get focusedApp => appById(focusedAppId)!;

  bool isPinned(String appId) => pinnedAppIds.contains(appId);

  ShellWindow? windowById(int id) {
    for (final w in windows) {
      if (w.id == id) return w;
    }
    return null;
  }

  /// Topmost visible window of [appId] on the current Workspace.
  ShellWindow? topWindowOf(String appId) {
    for (final w in windows.reversed) {
      if (w.appId == appId && !w.minimized && w.workspace == currentWorkspace) return w;
    }
    return null;
  }

  /// The window the keyboard belongs to: the one last chosen of the focused
  /// app. Mostly the topmost; a dialog stays above the window it belongs to.
  ShellWindow? get focusedWindow => topWindowOf(focusedAppId);

  /// A window that goes without the title bar of the shell (a splash screen);
  /// it has only corners, shadow and resize grips.
  bool hasOwnTitleBar(int windowId) => false;

  SizeLimits sizeLimits(int windowId) => const SizeLimits();

  /// The window a dialog belongs to; the dialog stays above it.
  int? parentOf(int windowId) => null;

  void launch(String appId);
  void activate(String appId);
  void quit(String appId);

  /// Ends [appId] without asking; what it has not saved is lost.
  void forceQuit(String appId);

  /// Open a new window for [appId] (in-process apps such as Klara Files use this
  /// to create windows) and return its id.
  int openWindow(String appId, {String? title, Rect? rect});
  void setWindowTitle(int windowId, String title);

  /// Clicking the empty desktop: Klara Files becomes the focused app without
  /// raising any window.
  void focusDesktop();

  void focusWindow(int windowId);
  void minimizeWindow(int windowId);
  void restoreWindow(int windowId);
  void closeWindow(int windowId);

  /// With [at], the pointer that drags it, a zoomed or snapped window gets its
  /// former size back and stays under the pointer.
  void moveWindow(int windowId, Offset delta, {Offset? at});

  /// Put a window into a half or quarter of its screen, or of the one [on] is
  /// on. Null brings back the previous rect.
  void snapWindow(int windowId, SnapZone? zone, {Rect? on});

  SnapPreview? _snapPreview;

  /// Set while a window is dragged to an edge of the screen.
  SnapPreview? get snapPreview => _snapPreview != null && windowById(_snapPreview!.windowId) != null ? _snapPreview : null;

  /// A window follows the pointer, which is now at [pointer]; see [endDrag].
  void dragWindow(int windowId, Offset delta, Offset pointer) {
    _snapPreview = _snapAt(windowId, pointer);
    moveWindow(windowId, delta, at: pointer);
  }

  /// The dragged window is let go: at an edge of the screen it snaps.
  void endDrag(int windowId, {bool cancelled = false}) {
    final p = snapPreview;
    if (_snapPreview == null) return;
    _snapPreview = null;
    if (cancelled || p == null || p.windowId != windowId) return notifyListeners();
    if (p.zone case final zone?) return snapWindow(windowId, zone, on: p.rect);
    if (!windowById(windowId)!.zoomed) toggleZoom(windowId);
  }

  SnapPreview? _snapAt(int windowId, Offset p) {
    final w = windowById(windowId);
    if (w == null || w.fullscreen || sizeLimits(windowId).fixed) return null;
    final here = Rect.fromCenter(center: p, width: 2, height: 2);
    final screen = screenOf(here).rect;
    const near = 8.0;
    // Only where the desktop ends: the pointer must get to the next monitor.
    bool ends(Offset by) => !screens.any((s) => s.rect != screen && s.rect.contains(p + by * near * 2));
    final left = p.dx < screen.left + near && ends(const Offset(-1, 0));
    final right = p.dx >= screen.right - near && ends(const Offset(1, 0));
    final area = workAreaOf(here);
    if (left || right) {
      final corner = screen.height / 6;
      final y = p.dy < screen.top + corner ? -1 : p.dy > screen.bottom - corner ? 1 : 0;
      final zone = SnapZone.at(left ? -1 : 1, y);
      return (windowId: windowId, zone: zone, rect: zone.within(area, sizeLimits(windowId)));
    }
    if (p.dy < screen.top + near && ends(const Offset(0, -1))) return (windowId: windowId, zone: null, rect: area);
    return null;
  }

  /// Super and an arrow: to the side, into a corner, all of the screen, and
  /// back. The same side twice brings back the previous rect.
  void snapTowards(int windowId, AxisDirection to) {
    final w = windowById(windowId);
    if (w == null || w.minimized || w.fullscreen || sizeLimits(windowId).fixed) return;
    final now = w.snap;
    switch (to) {
      case AxisDirection.left || AxisDirection.right:
        final x = to == AxisDirection.left ? -1 : 1;
        snapWindow(windowId, now?.x == x ? null : SnapZone.at(x, now?.y ?? 0));
      case AxisDirection.up:
        if (now == null || now.y < 0) {
          if (!w.zoomed) toggleZoom(windowId);
        } else {
          snapWindow(windowId, SnapZone.at(now.x, now.y - 1));
        }
      case AxisDirection.down:
        if (w.zoomed || now?.y == 1) {
          snapWindow(windowId, null);
        } else if (now != null) {
          snapWindow(windowId, SnapZone.at(now.x, now.y + 1));
        }
    }
  }

  /// Ask for a new geometry (interactive resize). On Wayland this sends
  /// `xdg_toplevel.configure`; [windows] only changes once the client has
  /// committed a buffer of the new size, so the UI never shows a stretched
  /// or black frame.
  void resizeWindow(int windowId, Rect rect);

  /// Toggle filling the [workAreaOf] its screen. Leaving restores the previous
  /// rect.
  void toggleZoom(int windowId);

  /// Toggle covering its whole screen. Leaving restores the previous rect.
  void toggleFullscreen(int windowId);

  /// Size of the desktop (all screens together) and the area left free by Pane
  /// and Dock on the primary one; reported by the shell UI whenever its layout
  /// changes. Used for zoom and fullscreen.
  void setScreen(Size screen, Rect workArea);
  Size get screenSize;
  Rect get workArea;

  /// Never empty.
  List<ShellScreen> get screens => [ShellScreen('', Offset.zero & screenSize, primary: true)];

  Rect get primaryScreen => screens.firstWhere((s) => s.primary, orElse: () => screens.first).rect;

  /// The screen most of [r] is on, else the nearest.
  ShellScreen screenOf(Rect r) {
    double area(Rect x) => x.width <= 0 || x.height <= 0 ? 0 : x.width * x.height;
    var best = screens.first;
    var most = 0.0, least = double.infinity;
    for (final s in screens) {
      final on = area(s.rect.intersect(r)), away = (s.rect.center - r.center).distance;
      if (on > most || (most == 0 && on == 0 && away < least)) best = s;
      most = math.max(most, on);
      least = math.min(least, away);
    }
    return best;
  }

  /// Where a window that is mostly at [r] may spread out.
  Rect workAreaOf(Rect r) {
    final s = screenOf(r);
    return s.rect == primaryScreen ? workArea : s.rect;
  }

  /// How far up the title bar of a window at [r] may go: not under the Pane
  /// and not off the screens.
  double topLimit(Rect r) {
    final primary = primaryScreen;
    var top = double.infinity;
    for (final s in screens) {
      if (s.rect.right <= r.left || s.rect.left >= r.right) continue;
      top = math.min(top, s.rect == primary ? workArea.top : s.rect.top);
    }
    return top.isFinite ? top : double.negativeInfinity;
  }

  /// Topmost visible window of the current Workspace on the primary screen, if
  /// it is fullscreen.
  ShellWindow? get fullscreenWindow {
    for (final w in windows.reversed) {
      if (w.minimized || w.workspace != currentWorkspace) continue;
      if (screens.length > 1 && screenOf(w.rect).rect != primaryScreen) continue;
      return w.fullscreen ? w : null;
    }
    return null;
  }

  void setPinned(String appId, bool pinned);

  /// Move a pinned app to [toIndex] within [pinnedAppIds] (Dock drag reorder).
  void movePinned(String appId, int toIndex);
  void performMenuAction(String appId, String actionId);

  // ── in-process apps ──────────────────────────────────────────────────────

  final Map<String, InProcessMenuHandler> _inProcess = {};

  /// Apps drawn by the shell itself (Klara Files) handle their own menu actions.
  void registerMenuHandler(String appId, InProcessMenuHandler handler) => _inProcess[appId] = handler;
  void unregisterMenuHandler(String appId) => _inProcess.remove(appId);

  /// Menu actions the shell UI answers for every app: About, Settings, Help.
  /// Returns true when it did.
  bool Function(String appId, String actionId)? onAppAction;

  final Map<String, CloseGuard> _closeGuards = {};

  void registerCloseGuard(String appId, CloseGuard guard) => _closeGuards[appId] = guard;
  void unregisterCloseGuard(String appId) => _closeGuards.remove(appId);

  /// Backends call this before closing windows of [appId] on request.
  @protected
  bool closeHeldBack(String appId, List<int> windowIds) =>
      windowIds.isNotEmpty && (_closeGuards[appId]?.call(windowIds) ?? false);

  /// Backends call this first from [performMenuAction].
  @protected
  bool dispatchToInProcessApp(String appId, String actionId) => _inProcess[appId]?.call(actionId) ?? false;

  /// What clicking an app icon in the Dock does:
  /// not running → launch (bounce); running in background → activate;
  /// already focused → restore a minimized window, else the app’s Spread.
  void dockActivate(String appId) {
    if (appId == launcherAppId) {
      setAppGrid(!_appGrid);
      return;
    }
    if (_appGrid) {
      // Choosing an app closes the app grid and shows the app.
      setAppGrid(false);
      activate(appId);
      return;
    }
    final state = runningApps[appId];
    if (state == null) {
      launch(appId);
    } else if (state == AppRunState.launching) {
      return;
    } else if (focusedAppId != appId) {
      activate(appId);
    } else {
      final minimized = windows.where((w) => w.appId == appId && w.minimized);
      if (minimized.isNotEmpty) {
        restoreWindow(minimized.last.id);
      } else {
        requestSpread(appId);
      }
    }
  }
}
