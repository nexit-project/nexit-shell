import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_wayland/klara_wayland.dart';

const _channel = MethodChannel('klara/shell', JSONMethodCodec());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> sent;
  late WaylandShell shell;

  Future<void> fromCompositor(String method, Object? args) async {
    final data = const JSONMethodCodec().encodeMethodCall(MethodCall(method, args));
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage('klara/shell', data, (_) {});
  }

  List<MethodCall> calls(String method) => sent.where((c) => c.method == method).toList();

  setUp(() {
    sent = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      sent.add(call);
      return call.method == 'hello' ? {'width': 1440, 'height': 900, 'scale': 1} : null;
    });
    shell = WaylandShell(
      catalog: const [
        AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'system-file-manager', persistent: true),
        AppEntry(id: 'demo', name: 'Demo', iconName: 'x', exec: ['/bin/true']),
      ],
      pinned: const [filesAppId],
    );
  });

  tearDown(() => shell.dispose());

  test('hello is sent on start', () {
    expect(calls('hello'), hasLength(1));
  });

  test('map creates a focused window sized for the client plus title bar', () async {
    await fromCompositor('map', {'id': 7, 'appId': 'demo', 'title': 'Hi', 'width': 400, 'height': 300, 'pid': 0});
    final w = shell.windows.last;
    expect(w.appId, 'demo');
    expect(w.title, 'Hi');
    expect(w.rect.size, const Size(400, 300 + kClientTitleBarHeight));
    expect(shell.clientIdOf(w.id), 7);
    expect(shell.focusedAppId, 'demo');
    expect(shell.runningApps['demo'], AppRunState.running);
    expect(calls('focus').last.arguments, {'id': 7});
    // The client already has the size it asked for: no configure.
    expect(calls('configure'), isEmpty);
  });

  test('unknown app id registers a new app', () async {
    await fromCompositor('map', {'id': 3, 'appId': 'org.example.Foo', 'title': '', 'width': 0, 'height': 0, 'pid': 0});
    expect(shell.appById('org.example.Foo')?.name, 'Foo');
    // No size from the client: the shell picks one and configures it.
    expect(calls('configure').single.arguments, {'id': 3, 'width': 760, 'height': 470});
  });

  test('resize sends configure, zoom sends state', () async {
    await fromCompositor('map', {'id': 1, 'appId': 'demo', 'title': 'a', 'width': 400, 'height': 300, 'pid': 0});
    final w = shell.windows.last;
    shell.resizeWindow(w.id, w.rect.topLeft & const Size(500, 400));
    expect(calls('configure').last.arguments, {'id': 1, 'width': 500, 'height': (400 - kClientTitleBarHeight).round()});
    shell.toggleZoom(w.id);
    expect(calls('state').last.arguments, {'id': 1, 'maximized': true, 'fullscreen': false});
  });

  test('close asks the client; unmap removes the window and the app', () async {
    await fromCompositor('map', {'id': 5, 'appId': 'org.example.Bar', 'title': 'b', 'width': 300, 'height': 200, 'pid': 0});
    final w = shell.windows.last;
    shell.closeWindow(w.id);
    expect(shell.windowById(w.id), isNotNull);
    expect(calls('close').single.arguments, {'id': 5});
    await fromCompositor('unmap', {'id': 5});
    expect(shell.windowById(w.id), isNull);
    expect(shell.runningApps.containsKey('org.example.Bar'), isFalse);
    expect(shell.focusedAppId, filesAppId);
    expect(calls('focus').last.arguments, {'id': null});
  });

  test('client requests map to shell actions', () async {
    await fromCompositor('map', {'id': 2, 'appId': 'demo', 'title': 'a', 'width': 400, 'height': 300, 'pid': 0});
    final id = shell.windows.last.id;
    await fromCompositor('requestFullscreen', {'id': 2});
    expect(shell.windowById(id)!.fullscreen, isTrue);
    await fromCompositor('title', {'id': 2, 'title': 'new', 'appId': 'demo'});
    expect(shell.windowById(id)!.title, 'new');
    await fromCompositor('requestMinimize', {'id': 2});
    expect(shell.windowById(id)!.minimized, isTrue);
    expect(calls('focus').last.arguments, {'id': null});
  });

  test('geometry the client chose on its own is adopted', () async {
    await fromCompositor('map', {'id': 9, 'appId': 'demo', 'title': 'a', 'width': 400, 'height': 300, 'pid': 0});
    final id = shell.windows.last.id;
    await fromCompositor('geometry', {'id': 9, 'width': 420, 'height': 310});
    expect(shell.windowById(id)!.rect.size, const Size(420, 310 + kClientTitleBarHeight));
  });

  test('a client with its own title bar gets the whole window', () async {
    await fromCompositor('map', {'id': 4, 'appId': 'demo', 'title': 'a', 'width': 500, 'height': 300, 'pid': 0, 'ownTitle': true});
    final id = shell.windows.last.id;
    expect(shell.hasOwnTitleBar(id), isTrue);
    expect(shell.windowById(id)!.rect.size, const Size(500, 300));
    expect(calls('configure'), isEmpty);
    // It leaves the title bar to the shell: same window, less content.
    await fromCompositor('frame', {'id': 4, 'ownTitle': false});
    expect(shell.windowById(id)!.rect.size, const Size(500, 300));
    expect(calls('configure').last.arguments, {'id': 4, 'width': 500, 'height': (300 - kClientTitleBarHeight).round()});
  });

  test('menus: where they are, who has the keys, and Edit for programs without', () async {
    const menu = {'bus': ':1.5', 'path': '/m'};
    await fromCompositor('map', {'id': 4, 'appId': 'demo', 'title': 'a', 'width': 500, 'height': 300, 'pid': 12, 'xid': 7});
    final id = shell.windows.last.id;
    expect(shell.programWindows.single, (id: id, pid: 12, xid: 7, parent: null, menu: null));
    await fromCompositor('menu', {'id': 4, 'menu': menu});
    expect(shell.programWindows.single.menu, menu);

    shell.menuOpen = true;
    expect(calls('menuOpen').last.arguments, {'open': true});
    expect(calls('focus').last.arguments, {'id': 4}); // it stays the active one
    shell.menuOpen = false;
    expect(calls('menuOpen').last.arguments, {'open': false});

    shell.performMenuAction('demo', 'redo');
    expect(calls('shortcut').single.arguments, {'id': 4, 'letter': 'z', 'shift': true});
  });

  test('fullscreen has no title bar; the client says on or off', () async {
    await fromCompositor('map', {'id': 4, 'appId': 'demo', 'title': 'a', 'width': 500, 'height': 300, 'pid': 0});
    final id = shell.windows.last.id;
    for (var i = 0; i < 2; i++) {
      await fromCompositor('requestFullscreen', {'id': 4, 'on': true});
      expect(shell.windowById(id)!.fullscreen, isTrue);
    }
    expect(calls('configure').last.arguments, {'id': 4, 'width': shell.screenSize.width.round(), 'height': shell.screenSize.height.round()});
    await fromCompositor('requestFullscreen', {'id': 4, 'on': false});
    expect(calls('configure').last.arguments, {'id': 4, 'width': 500, 'height': 300});
  });

  test('size limits of the client count, with the title bar', () async {
    await fromCompositor('map', {
      'id': 4, 'appId': 'demo', 'title': 'a', 'width': 500, 'height': 300, 'pid': 0, //
      'minWidth': 400, 'minHeight': 200, 'maxWidth': 0, 'maxHeight': 0,
    });
    final id = shell.windows.last.id;
    final l = shell.sizeLimits(id);
    expect(l.min, const Size(400, 200 + kClientTitleBarHeight));
    expect(l.fixed, isFalse);
    const r = Rect.fromLTWH(100, 100, 500, 400);
    expect(l.resize(r, Alignment.centerLeft, const Offset(300, 0)), const Rect.fromLTRB(200, 100, 600, 500));
    expect(l.resize(r, Alignment.topCenter, const Offset(0, -90), top: 30), const Rect.fromLTRB(100, 30, 600, 500));
    await fromCompositor('limits', {'id': 4, 'minWidth': 500, 'minHeight': 300, 'maxWidth': 500, 'maxHeight': 300});
    expect(shell.sizeLimits(id).fixed, isTrue);
  });

  test('a dialog appears over its window and stays above it', () async {
    await fromCompositor('map', {'id': 1, 'appId': 'demo', 'title': 'main', 'width': 600, 'height': 400, 'pid': 0});
    final main = shell.windows.last;
    await fromCompositor('map', {'id': 2, 'appId': 'demo', 'title': 'ask', 'width': 300, 'height': 100, 'pid': 0, 'parent': 1});
    final ask = shell.windows.last;
    expect(ask.rect.center.dx, main.rect.center.dx);
    expect(calls('focus').last.arguments, {'id': 2});
    shell.focusWindow(main.id);
    expect(shell.windows.last.id, ask.id);
    expect(shell.focusedWindow!.id, main.id);
    expect(calls('focus').last.arguments, {'id': 1});
    shell.minimizeWindow(main.id);
    expect(shell.windowById(ask.id)!.minimized, isTrue);
    shell.restoreWindow(main.id);
    expect(shell.windowById(ask.id)!.minimized, isFalse);
    expect(shell.windows.last.id, ask.id);
    shell.focusWindow(main.id);
    await fromCompositor('unmap', {'id': 1});
    expect(shell.focusedWindow!.id, ask.id);
  });

  testWidgets('the client hands over a drag of its title bar or edge', (tester) async {
    await fromCompositor('map', {'id': 1, 'appId': 'demo', 'title': 'a', 'width': 600, 'height': 400, 'pid': 0, 'ownTitle': true});
    final id = shell.windows.last.id;
    final at = shell.windowById(id)!.rect;
    await tester.pumpWidget(ClientDragArea(shell: shell, windowId: id, child: const ColoredBox(color: Color(0xFF000000))));
    var g = await tester.startGesture(const Offset(50, 50), kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(9, 9)); // nothing was asked for
    expect(shell.windowById(id)!.rect, at);
    await g.up();

    g = await tester.startGesture(const Offset(50, 50), kind: PointerDeviceKind.mouse);
    await fromCompositor('requestMove', {'id': 1});
    await g.moveBy(const Offset(40, 20));
    await g.moveBy(const Offset(10, 5));
    expect(shell.windowById(id)!.rect, at.shift(const Offset(50, 25)));
    await g.up();

    await fromCompositor('requestResize', {'id': 1, 'x': -1, 'y': 1});
    g = await tester.startGesture(const Offset(50, 50), kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(-30, 40));
    final r = shell.windowById(id)!.rect;
    expect(r.width, closeTo(630, 1e-6));
    expect(r.height, closeTo(440, 1e-6));
    expect(r.right, closeTo(at.right + 50, 1e-6));
    await g.up();
    expect(shell.clientDrag(1), isNull);
  });

  test('keyboard: layouts go to the compositor, its switches come back', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('klara/shell', JSONMethodCodec());
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return c.method == 'keyboard' ? {'ok': (c.arguments as Map)['layouts'] != 'nope', 'group': 0} : null;
    });
    final shell = WaylandShell(catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'f', persistent: true)], pinned: const []);
    Future<bool> set(String l) => shell.configureKeyboard(layouts: l, variants: ',', options: 'grp:win_space_toggle', rate: 25, delay: 500);
    expect(await set('us,bg'), isTrue);
    expect(await set('nope'), isFalse);
    await shell.selectKeyboardGroup(1);
    expect(calls.last.arguments, {'group': 1});
    int? group;
    shell.onKeyboardGroup = (g) => group = g;
    await messenger.handlePlatformMessage('klara/shell', const JSONMethodCodec().encodeMethodCall(const MethodCall('keyboardGroup', {'group': 1})), (_) {});
    expect(group, 1);
    shell.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('room reserved by panels shrinks the work area once', () async {
    const base = Rect.fromLTRB(0, 30, 1440, 800);
    shell.setScreen(const Size(1440, 900), base);
    expect(calls('workArea').single.arguments, {'x': 0, 'y': 30, 'w': 1440, 'h': 770, 'fullscreen': false});
    await fromCompositor('reserved', {'left': 0, 'top': 24, 'right': 0, 'bottom': 0});
    expect(shell.workArea, const Rect.fromLTRB(0, 54, 1440, 800));
    shell.setScreen(const Size(1440, 900), base); // the UI reports again on rebuild
    expect(shell.workArea, const Rect.fromLTRB(0, 54, 1440, 800));
    expect(calls('workArea'), hasLength(1));
  });

  test('attention marks a background app until it is focused', () async {
    await fromCompositor('map', {'id': 1, 'appId': 'demo', 'title': 'a', 'width': 400, 'height': 300, 'pid': 0});
    await fromCompositor('attention', {'id': 1});
    expect(shell.attentionApps, isEmpty); // already focused
    shell.focusDesktop();
    await fromCompositor('attention', {'id': 1});
    expect(shell.attentionApps, {'demo'});
    await fromCompositor('activate', {'id': 1});
    expect(shell.attentionApps, isEmpty);
  });

  Map<String, Object?> screen(String name, double x, double w, double h, {bool primary = false}) =>
      {'name': name, 'on': true, 'primary': primary, 'x': x, 'y': 0, 'w': w, 'h': h, 'scale': 1.5};

  test('windows stay on their monitor and come back when it is gone', () async {
    await Future<void>.delayed(Duration.zero);
    Map<String, Object?>? told;
    shell.followScreens((s) => told = s);
    await fromCompositor('screens', {
      'scale': 1.5,
      'screens': [screen('eDP-1', 0, 1440, 900, primary: true), screen('DP-1', 1440, 1920, 1080)],
    });
    expect(shell.scale, 1.5);
    expect(told!['scale'], 1.5);
    shell.setScreen(const Size(3360, 1080), const Rect.fromLTRB(0, 30, 1440, 800));

    final id = shell.openWindow('demo', rect: const Rect.fromLTWH(1500, 50, 500, 400));
    shell.toggleZoom(id);
    expect(shell.windowById(id)!.rect, const Rect.fromLTWH(1440, 0, 1920, 1080));
    shell.toggleZoom(id);
    shell.toggleFullscreen(id);
    expect(shell.windowById(id)!.rect, const Rect.fromLTWH(1440, 0, 1920, 1080));
    expect(shell.fullscreenWindow, isNull); // the Pane stays on the other one
    shell.toggleFullscreen(id);
    expect(shell.windowById(id)!.rect, const Rect.fromLTWH(1500, 50, 500, 400));

    // The other way around.
    await fromCompositor('screens', {
      'scale': 1,
      'screens': [screen('eDP-1', 1920, 1440, 900, primary: true), screen('DP-1', 0, 1920, 1080)],
    });
    expect(shell.windowById(id)!.rect, const Rect.fromLTWH(60, 50, 500, 400));
    expect(shell.workArea.left, 1920);

    await fromCompositor('screens', {
      'scale': 1,
      'screens': [screen('eDP-1', 0, 1440, 900, primary: true)],
    });
    expect(shell.windowById(id)!.rect, const Rect.fromLTWH(60, 50, 500, 400));
    expect(shell.primaryScreen, const Rect.fromLTWH(0, 0, 1440, 900));
  });

  test('a swipe and the kinds of devices are passed on', () async {
    await fromCompositor('devices', {'mouse': false, 'touchpad': true, 'touch': false});
    Map<String, Object?>? devices;
    shell.followDevices((d) => devices = d);
    expect(devices!['touchpad'], isTrue);
    (int, int)? swipe;
    shell.onSwipe = (x, y) => swipe = (x, y);
    await fromCompositor('swipe', {'x': -1, 'y': 0, 'fingers': 3});
    expect(swipe, (-1, 0));
  });
}
