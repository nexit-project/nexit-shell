import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_files/klara_files.dart';
import 'package:klara_freedesktop/klara_freedesktop.dart';
import 'package:klara_pod/klara_pod.dart';
import 'package:klara_session/klara_session.dart';
import 'package:klara_skal/klara_skal.dart';
import 'package:klara_ui/klara_ui.dart';
import 'package:klara_wayland/klara_wayland.dart';

import 'src/catalog.dart';
import 'src/clipboard_history.dart';
import 'src/desktop.dart';
import 'src/dev_driver.dart';
import 'src/dock_pins.dart';
import 'src/keyboard_text.dart';
import 'src/screenshots.dart';
import 'src/search.dart';
import 'src/session/greeter.dart';
import 'src/session/session_controller.dart';
import 'src/session/session_overlay.dart';
import 'src/session/settings_view.dart';
import 'src/shell_panels.dart';
import 'src/wallpapers.dart';
import 'src/window_switcher.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await IconLookup.instance.init();
  registerDevDriver();
  if (Platform.environment['KLARA_COMPOSITOR'] == '1') KeyboardTextInput.install();
  runApp(Platform.environment['KLARA_GREETER'] == '1' ? const GreeterApp() : const SoraApp());
}

class SoraApp extends StatefulWidget {
  const SoraApp({super.key});

  @override
  State<SoraApp> createState() => _SoraAppState();
}

class _SoraAppState extends State<SoraApp> {
  final PodService _pods = PodService();
  final SessionService _sessionService = SessionService();
  final DesktopApps _programs = DesktopApps();
  final DockPins _pins = DockPins();
  late final SimulatedShell _shell = _createShell();

  // Programs that need a terminal are started in one by the `skal` command.
  static final List<String> _terminal = switch (Platform.environment['KLARA_TERMINAL']) {
    final t? when t.trim().isNotEmpty => t.trim().split(RegExp(' +')),
    _ => [findSkal() ?? 'skal'],
  };

  /// Inside the Klara compositor (it sets `KLARA_COMPOSITOR=1`) windows are
  /// real Wayland clients; anywhere else they are simulated.
  SimulatedShell _createShell() {
    final env = Platform.environment;
    if (env['KLARA_COMPOSITOR'] == '1') {
      final shell = WaylandShell(
        catalog: klaraCatalog(env),
        pinned: _pins.load() ?? klaraPinned(env, _programs),
        pods: _pods,
        programs: _programs,
        terminal: _terminal,
      );
      _pins.follow(shell);
      return shell;
    }
    return SimulatedShell(catalog: demoCatalog, pinned: demoPinned);
  }
  late final SkalService _skal = SkalService(shell: _shell);
  late final FilesService _files = FilesService(
    shell: _shell,
    files: LocalFileProvider()
      ..ensurePlaces()
      ..disks = _applets.disks
      ..appInfo = (path) {
        final app = _pods.appAt(path);
        return app == null ? null : (name: app.name, icon: app.iconPath);
      },
    pods: _pods,
    apps: _programs,
    terminal: _terminal,
    onOpenTerminal: (dir) => _skal.open(directory: dir),
    onChangeWallpaper: () => _openSettings('wallpaper'),
    disks: _applets.disks,
    prefs: FilesPrefs(FilesPrefs.defaultFile()),
  );
  late final ShellPanels _panels = ShellPanels(_shell);
  late final WindowSwitcher _switcher = WindowSwitcher(_shell);
  late final Search _search = Search(
    shell: _shell,
    pods: _pods,
    files: FileIndex(_files.pathOf(Place.home)),
    onSetting: _openSettings,
    onFile: _openFound,
  );

  late final ClipboardHistory _clipboard = ClipboardHistory(shell: _shell, copyPicture: switch (_shell) { final WaylandShell s => s.copyPicture, _ => null });

  Future<void> _openFound(FoundFile f, bool reveal) async {
    final entry = reveal ? null : await _files.files.stat(f.path);
    entry == null ? _files.reveal(f.path) : await _files.openEntry(entry);
  }
  late final Autostart _autostart = Autostart(_programs);
  late final Screenshots _screenshots = Screenshots(
    shell: _shell,
    capture: () async => switch (_shell) { final WaylandShell s => s.screenshot(), _ => null },
    folder: () => '${_files.pathOf(Place.pictures)}/Screenshots',
    copy: (path) async {
      if (_shell case final WaylandShell s) await s.copyPicture(path);
    },
    onSaved: (path) => _tell('Screenshot saved', 'It is on the clipboard, too.', picture: path, onOpen: () => _files.reveal(path)),
    onError: (message) => _tell('The screenshot could not be saved', message),
  );

  /// A notification of the desktop itself.
  void _tell(String summary, String body, {String? picture, VoidCallback? onOpen}) => _freedesktop.notifications.post(
        (id) => AppNotification(
          id: id,
          appName: 'Klara',
          icon: 'system-file-manager',
          imagePath: picture,
          summary: summary,
          body: body,
          onOpen: onOpen,
          silent: true, // the user is at it
          time: DateTime.now(),
        ),
      );
  late final FileChooser _chooser = FileChooser(_files);
  late final SessionController _session = SessionController(
    shell: _shell,
    fileManager: _files,
    service: _sessionService,
    pods: _pods,
    endSession: () {
      final s = _shell;
      s is WaylandShell ? s.shutdown() : exit(0);
    },
  );
  late final KlaraApplets _applets = KlaraApplets(
    pickVpnFile: () async => (await _chooser.choose(ChooserRequest(
      kind: ChooserKind.openFile,
      appId: 'klara-vpn',
      title: 'Add a VPN',
      accept: 'Add',
      filters: [
        FileFilter('VPN files', globs: const ['*.conf', '*.ovpn']),
        FileFilter('All files', globs: const ['*']),
      ],
    )))
        ?.paths
        .firstOrNull,
    displays: switch (_shell) {
      final WaylandShell s => DisplayService(configure: s.configureScreens),
      _ => null,
    },
    nightLight: NightLightService(configure: switch (_shell) { final WaylandShell s => s.tint, _ => null }),
    pointer: PointerService(configure: switch (_shell) { final WaylandShell s => s.configurePointer, _ => null }),
    keyboard: switch (_shell) {
      final WaylandShell s => KeyboardService(configure: s.configureKeyboard, select: s.selectKeyboardGroup),
      // In a window the host's layout types.
      _ => KeyboardService(configure: ({required layouts, required variants, required options, required rate, required delay}) async => false, select: (_) async {}),
    },
  );

  late final Wallpapers _wallpapers = Wallpapers(chosen: _applets.appearance.wallpaper, onChosen: (id) => _applets.appearance.wallpaper = id);

  /// What other programs find on the session D-Bus.
  late final FreedesktopServices _freedesktop = FreedesktopServices(
    applets: _applets.host,
    notifications: NotificationService(activationToken: () async => switch (_shell) { final WaylandShell s => s.activationToken(), _ => null }, playSound: () => unawaited(_applets.audio.playChime()))
      ..onOpen = (n) {
        if (_sender(n) case final app?) _shell.activate(app.id);
      }
      ..onLink = _openLink,
    iconOf: (n) => n.icon.isNotEmpty ? n.icon : _sender(n)?.iconName ?? n.desktopEntry ?? '',
    files: FileManagerService(
      showFolder: _files.openFolder,
      showItems: (folder, items) => _files.openFolder(folder, select: items),
      showInfo: _files.showInfoOf,
    ),
    screenSaver: ScreenSaverService(lock: _session.lock, onActivity: _session.userActive),
    portal: PortalService(choose: _chooser.choose, look: _look),
  );

  /// A link in a notification: the browser, the mail program or Klara Files.
  /// A file is shown, not opened: it may be a program.
  Future<void> _openLink(Uri link) async {
    if (link.scheme == 'file') {
      final path = Uri(path: link.path).toFilePath();
      final entry = await _files.files.stat(path);
      if (entry == null) return _tell('“${path.split('/').last}” is not there', path);
      entry.isDir ? _files.openFolder(path) : _files.reveal(path);
      return;
    }
    final mime = 'x-scheme-handler/${link.scheme}';
    final app = _programs.mainAppFor(mime);
    if (app == null) {
      final pod = _pods.apps.where((a) => a.mimeTypes.contains(mime)).firstOrNull;
      if (pod == null) return _tell(link.scheme == 'mailto' ? 'There is no mail program' : 'There is no browser', '$link');
      await _pods.launch(pod.packageId, uri: '$link');
      return;
    }
    final token = switch (_shell) { final WaylandShell s => await s.activationToken(), _ => null };
    try {
      await _programs.launch(app, ['$link'], terminal: _terminal, environment: {
        if (token != null) ...{'XDG_ACTIVATION_TOKEN': token, 'DESKTOP_STARTUP_ID': token},
      });
    } on ProcessException catch (e) {
      _tell('${app.name} could not be started', e.message);
    }
  }

  /// The app behind a notification, by its desktop file or its name.
  AppEntry? _sender(AppNotification n) {
    final entry = n.desktopEntry?.toLowerCase(), name = n.appName.toLowerCase();
    return _shell.catalog.where((a) => a.id.toLowerCase() == entry).firstOrNull ?? _shell.catalog.where((a) => name.isNotEmpty && a.name.toLowerCase() == name).firstOrNull;
  }

  PortalLook get _look => (dark: _applets.appearance.dark, accent: KlaraTokens.accent.toARGB32());
  void _lookChanged() => _freedesktop.portal.look = _look;
  void _screenNeeded() => _session.awake = _freedesktop.screenSaver.inhibited;
  void _lockChanged() {
    if (_session.locked) {
      _switcher.cancel();
      _search.close();
      _clipboard.close();
    }
    _freedesktop.screenSaver.active = _session.locked;
    if (_onKlara) _applets.disks.paused = _session.locked;
  }

  static final bool _onKlara = Platform.environment['KLARA_COMPOSITOR'] == '1';

  /// Started by `klara-session`, not to try something out.
  static final bool _realSession = _onKlara && (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').split(':').contains('Klara');

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _switcher.follow();
    _session.restore();
    _freedesktop.screenSaver.addListener(_screenNeeded);
    _session.addListener(_lockChanged);
    _applets.appearance.glass.addListener(_lookChanged);
    // In a window on another desktop these are that desktop's.
    if (_onKlara) {
      // The programs look for the services when they start.
      _freedesktop.start().then((_) {
        if (_realSession && mounted) _autostart.start(terminal: _terminal);
      });
      _applets.disks
        ..onMounted = ((v) => _tell('“${v.name}” is ready', 'Click to see what is on it.', onOpen: () => _files.openFolder(v.path)))
        ..paused = _session.locked;
    }
    _skal.listen();
    _applets.host.onOpenSettings = _openSettings;
    _shell.onAppAction = _onAppAction;
    if (_shell case final WaylandShell s) {
      s.onKeyboardGroup = _applets.keyboard.groupChanged;
      s.followScreens((screens) {
        _applets.displays!.screensChanged(screens);
        _applets.nightLight.screensChanged();
      });
      s.followDevices(_applets.pointer.devicesChanged);
      s.onSwipe = _onSwipe;
      s.onCopied = _clipboard.add;
      s.onCopiedPicture = _clipboard.addPicture;
      s.addListener(_windowKeyboard);
    }
  }

  void _openSettings(String page) {
    settingsPage.value = page;
    _shell.activate(settingsAppId);
  }

  void _windowKeyboard() {
    if (_shell case final WaylandShell s) _freedesktop.programMenus.sync(s.programWindows, s.focusedWindow?.id);
    if (!_shell.shellTakesKeyboard) _applets.keyboard.windowFocused(_shell.focusedWindow?.id);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _shell.removeListener(_windowKeyboard);
    _session.removeListener(_lockChanged);
    _applets.appearance.glass.removeListener(_lookChanged);
    _freedesktop.dispose();
    _wallpapers.dispose();
    _applets.dispose();
    _session.dispose();
    _sessionService.dispose();
    _chooser.dispose();
    _panels.dispose();
    _switcher.dispose();
    _search.dispose();
    _clipboard.dispose();
    _screenshots.dispose();
    _files.dispose();
    _autostart.dispose();
    _skal.dispose();
    _pins.dispose();
    _shell.dispose();
    _pods.dispose();
    super.dispose();
  }

  /// What every app's menus have in common.
  bool _onAppAction(String appId, String action) {
    final app = _shell.appById(appId);
    if (app == null) return false;
    switch (action) {
      case 'about':
        _panels.open(AboutPanel(app, _pods.apps.where((p) => podAppId(p.packageId) == appId).firstOrNull?.version));
      case 'help':
        _panels.open(HelpPanel(app));
      case 'settings' when appId == filesAppId:
        _openSettings('files');
      default:
        return appId == settingsAppId && _editText(action);
    }
    return true;
  }

  /// The Edit menu in the text field that has the keyboard.
  bool _editText(String action) {
    final Intent? intent = switch (action) {
      'undo' => const UndoTextIntent(SelectionChangedCause.toolbar),
      'redo' => const RedoTextIntent(SelectionChangedCause.toolbar),
      'cut' => const CopySelectionTextIntent.cut(SelectionChangedCause.toolbar),
      'copy' => CopySelectionTextIntent.copy,
      'paste' => const PasteTextIntent(SelectionChangedCause.toolbar),
      'select_all' => const SelectAllTextIntent(SelectionChangedCause.toolbar),
      _ => null,
    };
    if (intent == null) return false;
    // The menu has the keyboard until it is gone.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final at = FocusManager.instance.primaryFocus?.context;
        if (at != null) Actions.maybeInvoke(at, intent);
      })
      ..scheduleFrame();
    return true;
  }

  /// Shortcuts that work the same in every app: Super for the window, Ctrl for
  /// what is in it.
  String? _appShortcut(HardwareKeyboard kb, LogicalKeyboardKey key) {
    if (kb.isShiftPressed) return null;
    if (!kb.isMetaPressed) {
      if (!kb.isControlPressed || kb.isAltPressed) return null;
      return switch (key) {
        LogicalKeyboardKey.comma when _shell.focusedApp.hasSettings => 'settings',
        LogicalKeyboardKey.keyW when _shell.focusedAppId == settingsAppId => 'close_window',
        _ => null,
      };
    }
    return switch ((key, kb.isControlPressed, kb.isAltPressed)) {
      (LogicalKeyboardKey.keyH, false, false) => 'hide',
      (LogicalKeyboardKey.keyH, false, true) => 'hide_others',
      (LogicalKeyboardKey.keyM, false, false) => 'minimize',
      (LogicalKeyboardKey.keyF, true, false) => 'enter_fullscreen',
      (LogicalKeyboardKey.keyS, true, false) => 'toggle_sidebar',
      (LogicalKeyboardKey.keyQ, false, false) when !_shell.focusedApp.persistent => 'quit',
      (LogicalKeyboardKey.comma, false, false) when _shell.focusedApp.hasSettings => 'settings',
      (LogicalKeyboardKey.keyW, false, false) when _shell.focusedAppId == settingsAppId => 'close_window',
      _ => null,
    };
  }

  void _onSystemAction(String id) {
    switch (id) {
      case 'about_klara':
        _panels.open(const AboutPanel());
      case 'search':
        _search.open();
      case 'clipboard':
        _clipboard.open();
      case 'force_quit':
        _panels.open(const ForceQuitPanel());
      case 'lock':
        _session.lock();
      case 'logout':
        _session.leave(Leave.logout);
      case 'restart':
        _session.leave(Leave.restart);
      case 'shutdown':
        _session.leave(Leave.shutdown);
      case 'sleep':
        _session.sleep();
      default:
        debugPrint('[Sora] system action: $id');
    }
  }

  /// Global shell keys. On Klara the compositor delivers these before any
  /// client; here they come from the host window. Ctrl stands in for the
  /// Control key (Workspaces, Overview) on a development host.
  bool _onKey(KeyEvent event) {
    if (_applets.handleKey(event) || _freedesktop.mediaApplet.handleKey(event)) return true; // also on the lock screen
    if (_switcher.handleKey(event)) return true;
    if (event is KeyUpEvent) return false;
    // The lock screen and session dialogs have the keyboard to themselves.
    if (_session.locked || _session.dialog != null || _sessionService.authRequests.isNotEmpty) return false;
    final kb = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final down = event is KeyDownEvent;
    final ctrl = kb.isControlPressed && !kb.isAltPressed;
    if (kb.isMetaPressed && key == LogicalKeyboardKey.keyQ && (ctrl || kb.isShiftPressed)) {
      if (down) _onSystemAction(ctrl ? 'lock' : 'logout');
      return true;
    }
    if (kb.isMetaPressed && kb.isAltPressed && key == LogicalKeyboardKey.escape) {
      if (down) _onSystemAction('force_quit');
      return true;
    }
    if (_screenshots.choosing != null) return false;
    // By its place: with Alt it is another key.
    if (event.physicalKey == PhysicalKeyboardKey.printScreen || (kb.isMetaPressed && kb.isShiftPressed && !ctrl && key == LogicalKeyboardKey.keyS)) {
      if (down) {
        kb.isAltPressed
            ? _screenshots.window()
            : kb.isShiftPressed
                ? _screenshots.choose()
                : _screenshots.everything();
      }
      return true;
    }
    if (_panels.current != null) return false;
    // So does the file chooser, through the focus; the file manager's questions are above it.
    if (_chooser.current != null && _files.dialog == null) return false;
    if (kb.isMetaPressed && !kb.isControlPressed && !kb.isAltPressed && !kb.isShiftPressed && key == LogicalKeyboardKey.keyS && _files.dialog == null) {
      _clipboard.close();
      if (down) _search.isOpen ? _search.close() : _search.open();
      return true;
    }
    if (kb.isMetaPressed && kb.isShiftPressed && !kb.isControlPressed && !kb.isAltPressed && key == LogicalKeyboardKey.keyV && _files.dialog == null) {
      _search.close();
      if (down) _clipboard.isOpen ? _clipboard.close() : _clipboard.open();
      return true;
    }
    if (_search.isOpen || _clipboard.isOpen) return false; // their field has them
    if (key == LogicalKeyboardKey.f4 && !kb.isAltPressed && _files.dialog == null) {
      if (down) _shell.setAppGrid(!_shell.appGridOpen);
      return true;
    }
    if (_files.dialog == null) {
      if (_switcher.opens(event)) return true;
      if (_snapKey(kb, key) case final to?) {
        final w = _shell.focusedWindow;
        if (down && w != null && !_shell.spreadActive && !_shell.appGridOpen) _shell.snapTowards(w.id, to);
        return true;
      }
    }
    // Modal Klara Files sheets and text fields (rename, search) get keys first.
    if (_files.dialog != null) return _files.handleKey(event);
    if (FilesService.textInputActive && key != LogicalKeyboardKey.f3) return false;

    final inTerminal = _skal.focused;
    if (ctrl && kb.isMetaPressed && !kb.isShiftPressed) {
      if (key == LogicalKeyboardKey.keyT) {
        if (down) _applets.appearance.reduceTransparency = !_applets.appearance.reduceTransparency;
        return true;
      }
      if (key == LogicalKeyboardKey.keyD) {
        if (down) _applets.appearance.dark = !_applets.appearance.dark;
        return true;
      }
    }
    if (ctrl && !kb.isShiftPressed) {
      if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
        final d = key == LogicalKeyboardKey.arrowLeft ? -1 : 1;
        final target = _shell.currentWorkspace + d;
        if (target >= 0 && target < _shell.workspaceCount) _shell.switchWorkspace(target);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        if (down) _toggleSpread(null);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        if (down) _toggleSpread(_shell.focusedAppId);
        return true;
      }
    }
    if (key == LogicalKeyboardKey.f3) {
      if (down) _toggleSpread(null);
      return true;
    }
    if (_shell.appGridOpen) return false; // its search field has them
    // Preview and Properties may be up; else a terminal gets every key.
    if (inTerminal && !_files.overlayOpen) return false;
    if (_appShortcut(kb, key) case final action?) {
      if (down) _shell.performMenuAction(_shell.focusedAppId, action);
      return true;
    }
    if (_files.handleKey(event)) return true;
    if (key == LogicalKeyboardKey.escape && _shell.spreadActive) {
      _shell.dismissSpread();
      return true;
    }
    return false;
  }

  /// Super and an arrow, nothing else.
  AxisDirection? _snapKey(HardwareKeyboard kb, LogicalKeyboardKey key) {
    if (!kb.isMetaPressed || kb.isControlPressed || kb.isAltPressed || kb.isShiftPressed) return null;
    return switch (key) {
      LogicalKeyboardKey.arrowLeft => AxisDirection.left,
      LogicalKeyboardKey.arrowRight => AxisDirection.right,
      LogicalKeyboardKey.arrowUp => AxisDirection.up,
      LogicalKeyboardKey.arrowDown => AxisDirection.down,
      _ => null,
    };
  }

  /// Three fingers on the touchpad: the desktop goes with them.
  void _onSwipe(int x, int y) {
    if (_session.locked || _session.dialog != null || _panels.current != null || _search.isOpen || _clipboard.isOpen || _screenshots.choosing != null) return;
    if (x != 0) {
      final target = _shell.currentWorkspace - x;
      if (target >= 0 && target < _shell.workspaceCount) _shell.switchWorkspace(target);
    } else if (_shell.spreadActive) {
      if (y > 0) _shell.dismissSpread();
    } else if (_shell.appGridOpen) {
      if (y > 0) _shell.setAppGrid(false);
    } else {
      _shell.requestSpread(y < 0 ? null : _shell.focusedAppId);
    }
  }

  void _toggleSpread(String? appId) {
    if (_shell.spreadActive && _shell.spreadAppId == appId) {
      _shell.dismissSpread();
    } else {
      _shell.requestSpread(appId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Klara',
      debugShowCheckedModeBanner: false,
      color: const Color(0xFF000000),
      // GlassSettings / text style wrap the Navigator so overlay menus see them too.
      builder: (context, child) => ValueListenableBuilder(
        valueListenable: _applets.appearance.glass,
        builder: (_, glass, child) => GlassSettings(data: glass, child: child!),
        child: DefaultTextStyle(
          style: KlaraTokens.text,
          child: WallpaperScope(
            wallpapers: _wallpapers,
            child: ListenableBuilder(
              listenable: _shell,
              builder: (_, child) => ScreensScope(
                screens: [for (final s in _shell.screens) s.rect],
                primary: _shell.primaryScreen,
                child: child!,
              ),
              child: SessionOverlay(
                controller: _session,
                keyboard: _applets.keyboard,
                child: Stack(fit: StackFit.expand, children: [child!, ScreenshotLayer(screenshots: _screenshots)]),
              ),
            ),
          ),
        ),
      ),
      home: Desktop(shell: _shell, fileManager: _files, chooser: _chooser, pods: _pods, session: _session, autostart: _autostart, skal: _skal, applets: _applets, freedesktop: _freedesktop, panels: _panels, switcher: _switcher, search: _search, clipboard: _clipboard, onSystemAction: _onSystemAction),
    );
  }
}
