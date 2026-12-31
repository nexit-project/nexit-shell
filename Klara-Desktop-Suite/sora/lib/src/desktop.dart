import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_dock/klara_dock.dart';
import 'package:klara_files/klara_files.dart';
import 'package:klara_freedesktop/klara_freedesktop.dart';
import 'package:klara_pane/klara_pane.dart';
import 'package:klara_pod/klara_pod.dart';
import 'package:klara_skal/klara_skal.dart';
import 'package:klara_ui/klara_ui.dart';
import 'package:klara_wayland/klara_wayland.dart';

import 'app_grid.dart';
import 'clipboard_history.dart';
import 'search.dart';
import 'search_panel.dart';
import 'session/session_controller.dart';
import 'session/settings_view.dart';
import 'shell_panels.dart';
import 'sim_window.dart';
import 'workspaces_bar.dart';
import 'wallpaper.dart';
import 'wallpapers.dart';
import 'window_layer.dart';
import 'window_switcher.dart';

/// The whole desktop as one Flutter tree. It spans all monitors: wallpaper and
/// windows are on each, the rest is on the primary one. Bottom to top:
/// wallpaper → desktop icons → (widgets, later) → windows (with Workspaces and
/// Spread) → Preview → the app grid → file chooser → Klara Files dialogs → Workspaces bar → Pane → Dock.
///
/// When the top window is fullscreen, Pane and Dock slide away and come
/// back while the pointer touches the top / bottom screen edge.
class Desktop extends StatefulWidget {
  const Desktop({super.key, required this.shell, required this.fileManager, required this.chooser, required this.pods, required this.session, required this.autostart, required this.skal, required this.applets, required this.freedesktop, required this.panels, required this.switcher, required this.search, required this.clipboard, required this.onSystemAction});

  final ShellController shell;
  final FilesService fileManager;
  final FileChooser chooser;
  final PodService pods;
  final SessionController session;
  final Autostart autostart;
  final SkalService skal;
  final KlaraApplets applets;
  final FreedesktopServices freedesktop;
  final ShellPanels panels;
  final WindowSwitcher switcher;
  final Search search;
  final ClipboardHistory clipboard;
  final ValueChanged<String> onSystemAction;

  @override
  State<Desktop> createState() => _DesktopState();
}

class _DesktopState extends State<Desktop> {
  final ShellAnchors _anchors = ShellAnchors();
  bool _revealPane = false;
  bool _revealDock = false;

  @override
  void initState() {
    super.initState();
    if (widget.shell case final WaylandShell s) s.layout.glass = GlassArea.onScreen;
  }

  @override
  void dispose() {
    _anchors.dispose();
    super.dispose();
  }

  void _reportScreen(Size size) {
    // Until it is reported the shell takes the old size for its only screen.
    final screens = widget.shell.screens;
    final on = screens.length > 1 ? widget.shell.primaryScreen : Offset.zero & size;
    final work = Rect.fromLTRB(
      on.left,
      on.top + KlaraTokens.paneHeight,
      on.right,
      on.bottom - Dock.reservedHeight(const DockMetrics()),
    );
    if (widget.shell.screenSize == size && widget.shell.workArea == work) return;
    // Not during build: the shell notifies listeners.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.shell.setScreen(size, work);
    });
  }

  late final Map<String, WindowContentBuilder> _contents = {
    filesAppId: (context, window, focused) => FilesView(service: widget.fileManager, window: window, focused: focused),
    settingsAppId: (context, window, focused) => SettingsView(controller: widget.session, autostart: widget.autostart, applets: widget.applets, window: window, focused: focused),
    skalAppId: (context, window, focused) => SkalView(service: widget.skal, window: window, focused: focused),
  };

  /// The fullscreen window has its title bar from the shell.
  bool get _shellTitle {
    final w = widget.shell.fullscreenWindow, shell = widget.shell;
    return w != null && shell is WaylandShell && shell.isClientWindow(w.id) && !shell.hasOwnTitleBar(w.id);
  }

  /// On Klara: where a Wayland client shows.
  Widget? _clientBody(ShellWindow window, ValueListenable<bool> live) {
    final shell = widget.shell;
    if (shell is! WaylandShell) return null;
    final id = shell.clientIdOf(window.id);
    if (id == null) return null;
    return ClientDragArea(
      shell: shell,
      windowId: window.id,
      child: ClientSurface(clientId: id, layout: shell.layout, live: live, rounded: !window.fullscreen),
    );
  }

  Future<void>? _prepareContent(Iterable<int> windowIds) {
    final shell = widget.shell;
    return shell is WaylandShell ? shell.prepareContent(windowIds) : null;
  }

  static EdgeInsets _spreadInsets(bool overview) => EdgeInsets.fromLTRB(
        56,
        KlaraTokens.paneHeight + (overview ? WorkspacesBar.thumbHeight + 64 : 36),
        56,
        Dock.reservedHeight(const DockMetrics()) + 40,
      );

  Place _folderPlace(DockFolder f) => switch (f.id) {
        'downloads' => Place.downloads,
        'documents' => Place.documents,
        _ => Place.home,
      };

  String _folderPath(DockFolder f) => widget.fileManager.files.pathOf(_folderPlace(f));

  void _openFolder(DockFolder f) => widget.fileManager.openPlace(_folderPlace(f));

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final fileManager = widget.fileManager;
    return ShellAnchorsScope(
      anchors: _anchors,
      child: LayoutBuilder(builder: (context, constraints) {
        return ListenableBuilder(
          listenable: shell,
          builder: (context, _) {
            _reportScreen(constraints.biggest);
            final fullscreen = shell.fullscreenWindow != null;
            final appGrid = shell.appGridOpen;
            final showPane = !appGrid && (!fullscreen || _revealPane);
            final showDock = appGrid || !fullscreen || _revealDock;
            return Stack(
              children: [
                const Positioned.fill(child: GlassBackdrop(child: ScreenWallpapers())),
                Positioned.fill(
                  child: PrimaryScreen(
                    child: DesktopIcons(
                      service: fileManager,
                      padding: EdgeInsets.only(
                        top: KlaraTokens.paneHeight + 6,
                        bottom: Dock.reservedHeight(const DockMetrics()) + 4,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: WindowLayer(
                    shell: shell,
                    contents: _contents,
                    spreadInsets: _spreadInsets,
                    clientBody: _clientBody,
                    prepareContent: _prepareContent,
                    revealTitle: _revealPane,
                  ),
                ),
                Positioned.fill(
                  child: PrimaryScreen(
                    child: ClipRect(
                      // What slides away must not appear on the next screen.
                      clipBehavior: shell.screens.length > 1 ? Clip.hardEdge : Clip.none,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                        Positioned.fill(child: PreviewOverlay(service: fileManager)),
                        Positioned.fill(
                          child: AppGrid(
                            shell: shell,
                            pods: widget.pods,
                            onUninstall: fileManager.uninstallApp,
                            onShowInFiles: fileManager.reveal,
                            bottomInset: Dock.reservedHeight(const DockMetrics()),
                          ),
                        ),
                        Positioned.fill(child: FileChooserLayer(chooser: widget.chooser, appName: (id) => id.isEmpty ? null : shell.appById(id)?.name)),
                        Positioned.fill(child: FilesPanels(service: fileManager)),
                        Positioned(
                          top: KlaraTokens.paneHeight + 18,
                          left: 0,
                          right: 0,
                          child: _Slide(
                            visible: shell.spreadActive && shell.spreadAppId == null,
                            hiddenOffset: const Offset(0, -1.6),
                            child: AnimatedOpacity(
                              opacity: shell.spreadActive && shell.spreadAppId == null ? 1 : 0,
                              duration: KlaraTokens.medium,
                              child: WorkspacesBar(shell: shell),
                            ),
                          ),
                        ),

                        // Edge triggers while fullscreen.
                        if (fullscreen) ...[
                          Positioned.fill(
                            child: MouseRegion(
                              opaque: false,
                              onHover: (e) {
                                // Both bars stay while the pointer is on either.
                                final y = e.localPosition.dy;
                                final show = y < 3 || (_revealPane && y < KlaraTokens.paneHeight + (_shellTitle ? kClientTitleBarHeight : 0));
                                if (show != _revealPane) setState(() => _revealPane = show);
                              },
                              child: const SizedBox.expand(),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            height: 3,
                            child: MouseRegion(
                              opaque: false,
                              onEnter: (_) => setState(() => _revealDock = true),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ],

                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: _Slide(
                            visible: showPane,
                            hiddenOffset: const Offset(0, -1.2),
                            child: Pane(
                              controller: shell,
                              // Over a fullscreen window the bar needs its own backdrop.
                              backdropBrightness: fullscreen ? Brightness.light : WallpaperScope.of(context)?.topBrightness ?? Brightness.dark,
                              solid: fullscreen,
                              applets: widget.applets.host,
                              programMenus: widget.freedesktop.programMenus,
                              onSystemAction: widget.onSystemAction,
                            ),
                          ),
                        ),
                        Positioned(
                          top: KlaraTokens.paneHeight + 14,
                          right: 14,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 10, children: [
                            AppletHud(host: widget.applets.host),
                            NotificationBanners(service: widget.freedesktop.notifications, iconOf: widget.freedesktop.notificationsApplet.iconOf),
                          ]),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: _Slide(
                            visible: showDock,
                            hiddenOffset: const Offset(0, 1),
                            child: MouseRegion(
                              opaque: false,
                              onExit: (_) {
                                if (_revealDock) setState(() => _revealDock = false);
                              },
                              child: ValueListenableBuilder<bool>(
                                valueListenable: fileManager.trashFull,
                                builder: (context, trashFull, _) => Dock(
                                  controller: shell,
                                  onOpenFolder: _openFolder,
                                  onOpenTrash: () => fileManager.openPlace(Place.trash),
                                  onShowAppInFiles: (_) => fileManager.openPlace(Place.applications),
                                  trashFull: trashFull,
                                  onDropToTrash: (paths) => fileManager.drop(paths, fileManager.pathOf(Place.trash)),
                                  onDropToFolder: (f, paths) => fileManager.drop(paths, _folderPath(f)),
                                  onEmptyTrash: fileManager.emptyTrash,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(child: SearchLayer(search: widget.search)),
                        Positioned.fill(child: ClipboardLayer(history: widget.clipboard)),
                        Positioned.fill(child: WindowSwitcherLayer(switcher: widget.switcher)),
                        Positioned.fill(child: ShellPanelsLayer(panels: widget.panels)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      }),
    );
  }
}

/// Spring-like slide used for hiding Pane / Dock.
class _Slide extends StatelessWidget {
  const _Slide({required this.visible, required this.hiddenOffset, required this.child});

  final bool visible;
  final Offset hiddenOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : hiddenOffset,
        duration: KlaraTokens.medium,
        curve: visible ? Curves.easeOutBack : Curves.easeInCubic,
        child: child,
      ),
    );
  }
}
