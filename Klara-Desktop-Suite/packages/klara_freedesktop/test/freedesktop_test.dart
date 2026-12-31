import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_applets/fakes.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_freedesktop/klara_freedesktop.dart';

/// A real, private `dbus-daemon`. The bus of package:dbus will not do: it does
/// not tell when a program leaves, and shows signals to others.
class Bus {
  Bus._(this._daemon, this._address);

  final Process _daemon;
  final DBusAddress _address;
  final List<DBusClient> _clients = [];

  static Future<Bus> start(Directory dir) async {
    final p = await Process.start('dbus-daemon', ['--session', '--nofork', '--nopidfile', '--print-address', '--address=unix:path=${dir.path}/bus']);
    return Bus._(p, DBusAddress((await p.stdout.transform(utf8.decoder).transform(const LineSplitter()).first).trim()));
  }

  DBusClient client() {
    final c = DBusClient(_address);
    _clients.add(c);
    return c;
  }

  Future<DBusClient> service(String name, List<FakeObject> objects) async {
    final c = client();
    for (final o in objects) {
      await c.registerObject(o);
    }
    await c.requestName(name);
    return c;
  }

  Future<void> close() async {
    for (final c in _clients) {
      await c.close();
    }
    _daemon.kill();
    await _daemon.exitCode;
  }
}

/// Klara on a private session bus, and what it was asked to do.
class Desk {
  Desk._(this.dir, this.bus);

  static Future<Desk> start({Future<void> Function(Desk d)? before}) async {
    final dir = Directory.systemTemp.createTempSync('klara_fd_');
    final d = Desk._(dir, await Bus.start(dir));
    await before?.call(d);
    d.host = AppletHost([QuickSettingsApplet()], file: File('${dir.path}/applets.json'));
    d.all = FreedesktopServices(
      applets: d.host,
      notifications: NotificationService(bannerTime: const Duration(milliseconds: 150), activationToken: () async => 'token')..onOpen = (n) => d.did.add('open ${n.summary}'),
      files: FileManagerService(
        showFolder: (f) => d.did.add('folder $f'),
        showItems: (f, i) => d.did.add('items $f ${i.map((p) => p.substring(f.length + 1)).join(',')}'),
        showInfo: (p) => d.did.add('info $p'),
      ),
      screenSaver: ScreenSaverService(lock: () => d.did.add('lock'), onActivity: () => d.did.add('activity')),
      portal: PortalService(choose: (r, {required cancelled}) {
        d.asked.add(r);
        cancelled.then((_) => d.answer.isCompleted ? null : d.answer.complete(null));
        return d.answer.future;
      }),
      connect: d.bus.client,
    );
    await d.all.start();
    return d;
  }

  final Directory dir;
  final Bus bus;
  final List<String> did = [];
  final List<ChooserRequest> asked = [];
  Completer<ChooserResult?> answer = Completer();
  late final AppletHost host;
  late final FreedesktopServices all;
  NotificationService get notes => all.notifications;

  Future<void> close() async {
    await all.dispose();
    host.dispose();
    await bus.close();
    dir.deleteSync(recursive: true);
  }
}

Future<void> until(bool Function() test, [String? what]) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!test()) {
    if (DateTime.now().isAfter(end)) fail('timed out: ${what ?? 'until'}');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A program on the bus.
class Program {
  Program(this.client);
  final DBusClient client;

  Future<List<DBusValue>> call(String name, String path, String method, [List<DBusValue> args = const [], String? interface]) async =>
      (await client.callMethod(destination: name, path: DBusObjectPath(path), interface: interface ?? name, name: method, values: args)).returnValues;

  Future<int> notify(String summary, {String body = '', int replaces = 0, List<String> actions = const [], Map<String, DBusValue> hints = const {}, int timeout = -1}) async => (await call(
        'org.freedesktop.Notifications',
        '/org/freedesktop/Notifications',
        'Notify',
        [const DBusString('test'), DBusUint32(replaces), const DBusString(''), DBusString(summary), DBusString(body), DBusArray.string(actions), DBusDict.stringVariant(hints), DBusInt32(timeout)],
      ))
          .first
          .asUint32();

  /// Signals of the notification service, as `Name(args)`.
  List<String> listen() {
    final out = <String>[];
    DBusSignalStream(client, interface: 'org.freedesktop.Notifications').listen((s) => out.add('${s.name}(${s.values.map((v) => v.toNative()).join(',')})'));
    return out;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Desk d;

  group('notifications', () {
    late Program p;
    late List<String> heard;
    setUp(() async {
      d = await Desk.start();
      p = Program(d.bus.client());
      heard = p.listen();
      await p.client.ping();
    });
    tearDown(() => d.close());

    test('a banner that leaves stays in the list; the id is kept for a new version', () async {
      final id = await p.notify('Hello');
      expect(d.notes.banners.single.summary, 'Hello');
      expect(d.notes.unread, 1);
      expect(await p.notify('Hello again', replaces: id), id);
      expect(d.notes.all.single.summary, 'Hello again');
      await until(() => d.notes.banners.isEmpty);
      expect(d.notes.all, hasLength(1));
      expect(heard, isEmpty);
    });

    test('transient ones are gone with their banner; critical ones wait', () async {
      final id = await p.notify('Volume', hints: {'transient': const DBusBoolean(true)});
      await p.notify('Battery', hints: {'urgency': const DBusByte(2)});
      await until(() => heard.isNotEmpty);
      expect(heard, ['NotificationClosed($id,1)']);
      expect(d.notes.banners.single.summary, 'Battery');
    });

    test('the pointer holds a banner', () async {
      final id = await p.notify('Read me');
      d.notes.hold(id, true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(d.notes.banners, hasLength(1));
      d.notes.hold(id, false);
      await until(() => d.notes.banners.isEmpty);
    });

    test('actions reach the program, with a token to come to the front', () async {
      final id = await p.notify('Call', actions: ['default', 'Open', 'answer', 'Answer', 'odd']);
      final n = d.notes.all.single;
      expect(n.buttons, [('answer', 'Answer')]);
      await d.notes.invoke(n, 'answer');
      await until(() => heard.length == 3);
      expect(heard, ['ActivationToken($id,token)', 'ActionInvoked($id,answer)', 'NotificationClosed($id,2)']);
      expect(d.notes.all, isEmpty);

      await p.notify('Plain');
      await d.notes.invoke(d.notes.all.single, 'default');
      expect(d.did, ['open Plain']);
    });

    test('programs cannot touch or overhear those of others', () async {
      final other = Program(d.bus.client());
      final overheard = other.listen();
      await other.client.ping();
      final id = await p.notify('Mine');
      expect(await other.notify('Fake', replaces: id), isNot(id));
      await other.call('org.freedesktop.Notifications', '/org/freedesktop/Notifications', 'CloseNotification', [DBusUint32(id)]);
      expect(d.notes.all.map((n) => n.summary), ['Fake', 'Mine']);
      await p.call('org.freedesktop.Notifications', '/org/freedesktop/Notifications', 'CloseNotification', [DBusUint32(id)]);
      await until(() => heard.isNotEmpty);
      expect(heard, ['NotificationClosed($id,3)']);
      await other.client.ping();
      expect(overheard, isEmpty);
    });

    test('Do Not Disturb keeps banners away, not notifications; it is remembered', () async {
      final a = d.all.notificationsApplet..quiet = true;
      await p.notify('Later');
      expect(d.notes.banners, isEmpty);
      expect(d.notes.all, hasLength(1));
      await p.notify('Fire', hints: {'urgency': const DBusByte(2)});
      expect(d.notes.banners.single.summary, 'Fire');
      expect(a.pref('quiet', false), isTrue);
    });

    test('a sound for a new one, not for all that come together or want none', () async {
      var played = 0;
      final s = NotificationService(playSound: () => played++);
      addTearDown(s.dispose);
      AppNotification make(int id, {Urgency urgency = Urgency.normal, bool silent = false}) =>
          AppNotification(id: id, summary: 'x', urgency: urgency, silent: silent, time: DateTime.now());
      s
        ..post((id) => make(id, silent: true))
        ..post((id) => make(id, urgency: Urgency.low))
        ..quiet = true
        ..post(make)
        ..quiet = false
        ..sounds = false
        ..post(make)
        ..sounds = true;
      expect(played, 0);
      final id = s.post(make);
      expect(played, 1);
      s.post(make);
      expect(played, 1);
      await Future<void>.delayed(const Duration(milliseconds: 1050));
      s.post(make, replaces: id);
      expect(played, 1);
      s
        ..quiet = true
        ..post((id) => make(id, urgency: Urgency.critical));
      expect(played, 2);

      await p.notify('Own sound', hints: {'suppress-sound': const DBusBoolean(true)});
      expect(d.notes.all.single.silent, isTrue);
      d.all.notificationsApplet.sounds = false;
      expect((d.notes.sounds, d.all.notificationsApplet.pref('sounds', true)), (false, false));
    });

    test('nonsense in the hints is ignored, a wrong call is refused', () async {
      await p.notify('x', timeout: 0, hints: {
        'urgency': const DBusString('high'),
        'value': const DBusInt32(250),
        'image-data': DBusStruct([const DBusInt32(9000), const DBusInt32(9000), const DBusInt32(1), const DBusBoolean(true), const DBusInt32(8), const DBusInt32(4), DBusArray.byte(const [1, 2])]),
        'image-path': const DBusString('file://%zz'),
      });
      final n = d.notes.all.single;
      expect((n.urgency, n.progress, n.image, n.imagePath), (Urgency.normal, 100, null, null));
      await expectLater(p.call('org.freedesktop.Notifications', '/org/freedesktop/Notifications', 'Notify', [const DBusString('x')]), throwsA(isA<DBusInvalidArgsException>()));
      await expectLater(p.call('org.freedesktop.Notifications', '/org/freedesktop/Notifications', 'Nope'), throwsA(isA<DBusUnknownMethodException>()));
    });

    test('opening the list takes the banners away and counts as reading', () async {
      await p.notify('Seen', timeout: 0);
      d.all.notificationsApplet.onOpened();
      expect((d.notes.banners.length, d.notes.all.length, d.notes.unread), (0, 1, 0));
    });

    test('at most 100 are kept', () async {
      for (var i = 0; i < 103; i++) {
        d.notes.post((id) => AppNotification(id: id, summary: '$i', time: DateTime.now()));
      }
      expect(d.notes.all, hasLength(100));
      expect(d.notes.banners.map((n) => n.summary), ['102', '101', '100']);
    });
  });

  test('pictures: rows with padding, transparency, the right size of an icon', () {
    final p = Pixels.fromHint(DBusStruct([const DBusInt32(1), const DBusInt32(2), const DBusInt32(8), const DBusBoolean(false), const DBusInt32(8), const DBusInt32(3), DBusArray.byte(const [1, 2, 3, 0, 0, 0, 0, 0, 4, 5, 6])]))!;
    expect(p.rgba, [1, 2, 3, 255, 4, 5, 6, 255]);
    DBusValue icon(int side, int a) => DBusStruct([DBusInt32(side), DBusInt32(side), DBusArray.byte([for (var i = 0; i < side * side; i++) ...[a, 255, 0, 0]])]);
    final icons = DBusArray(DBusSignature('(iiay)'), [icon(16, 51), icon(48, 255), icon(32, 51), icon(64, 255)]);
    final i = Pixels.fromIcons(icons, size: 32)!;
    expect(i.width, 32);
    expect(i.rgba.sublist(0, 4), [51, 0, 0, 51]);
    expect(Pixels.fromIcons(icons, size: 100)!.width, 64);
  });

  test('markup shows, the rest stays as written', () {
    String plain(String s) => notificationText(s).map((x) => (x as TextSpan).text).join();
    expect(plain('a &lt; b &amp;&#33; <b>bold</b> <a href="x">link</a><img src="y"/>'), 'a < b &! bold link');
    expect(plain('if 1 < 2 && 3 > 2 </u> &nope; &#1114112;'), 'if 1 < 2 && 3 > 2  &nope; &#1114112;');
    expect((notificationText('x <b>y</b>')[1] as TextSpan).style!.fontWeight, FontWeight.w700);
  });

  test('links: marked or written out, only to places that are safe', () {
    String links(String s) => notificationText(s, link: (text, _, to) => TextSpan(text: '[$text|$to]')).map((x) => (x as TextSpan).text).join();
    expect(links('<a href="https://x.org/?a=1&amp;b=2">here</a> &amp; there'), '[here|https://x.org/?a=1&b=2] & there');
    expect(links("<A class='c' HREF='mailto:a@x.org'>a <b>b</b></A> c"), '[a |mailto:a@x.org][b|mailto:a@x.org] c');
    expect(links('(see https://x.org/a), or http://y.org/a_(b).'), '(see [https://x.org/a|https://x.org/a]), or [http://y.org/a_(b)|http://y.org/a_(b)].');
    expect(links('<a href="file:///tmp/a%20b">file</a>'), '[file|file:///tmp/a%20b]');
    for (final bad in ['javascript:x()', 'ssh://-oProxy=x', 'file://elsewhere/x', 'https://', 'x', '']) {
      expect(links('<a href="$bad">t</a>'), 't');
    }
    expect(links('cut https://x.org/lon…'), 'cut https://x.org/lon…');
  });

  test('files: folders, items together, properties, and nothing that is not there', () async {
    d = await Desk.start();
    final p = Program(d.bus.client());
    final dir = '${d.dir.path}/a b';
    Directory(dir).createSync();
    for (final f in ['ю.txt', '2']) {
      File('$dir/$f').createSync();
    }
    Future<void> call(String m, List<String> uris) => p.call('org.freedesktop.FileManager1', '/org/freedesktop/FileManager1', m, [DBusArray.string(uris), const DBusString('')]);
    await call('ShowItems', [Uri.file('$dir/ю.txt').toString(), 'file://localhost${Uri.file('$dir/2').path}', 'file:///nope', 'http://x/y']);
    await call('ShowFolders', ['${Uri.file(dir)}/']);
    await call('ShowItemProperties', [Uri.file('$dir/2').toString()]);
    expect(d.did, ['items $dir ю.txt,2', 'folder $dir', 'info $dir/2']);
    await expectLater(call('ShowItems', ['file://elsewhere/etc/passwd']), throwsA(isA<DBusMethodResponseException>()));
    await d.close();
  });

  test('screen: inhibitors end with their program, nobody unlocks', () async {
    d = await Desk.start();
    final s = d.all.screenSaver;
    const name = 'org.freedesktop.ScreenSaver', path = '/org/freedesktop/ScreenSaver';
    final film = Program(d.bus.client()), call = Program(d.bus.client());
    final a = (await film.call(name, path, 'Inhibit', const [DBusString('mpv'), DBusString('film')])).first;
    await call.call(name, '/ScreenSaver', 'Inhibit', const [DBusString('chat'), DBusString('call')]);
    expect(s.inhibitors, [('mpv', 'film'), ('chat', 'call')]);
    await call.call(name, path, 'UnInhibit', [a]); // not its own
    expect(s.inhibitors, hasLength(2));
    await film.call(name, path, 'UnInhibit', [a]);
    expect(s.inhibited, isTrue);
    await call.client.close();
    await until(() => !s.inhibited, 'inhibitor gone');

    final heard = <DBusValue>[];
    DBusSignalStream(film.client, interface: name, name: 'ActiveChanged', path: DBusObjectPath(path)).listen((x) => heard.add(x.values.single));
    await film.client.ping();
    await film.call(name, path, 'Lock');
    s.active = true;
    expect(await film.call(name, path, 'GetActive'), [const DBusBoolean(true)]);
    expect(await film.call(name, path, 'SetActive', const [DBusBoolean(false)]), [const DBusBoolean(false)]);
    expect(s.active, isTrue);
    await until(() => heard.isNotEmpty);
    expect(heard, [const DBusBoolean(true)]);
    expect(d.did, ['lock']);
    await d.close();
  });

  group('status items', () {
    const sni = 'org.kde.StatusNotifierItem';
    late FakeObject item, menu;
    late DBusClient program;
    DBusValue node(int id, Map<String, DBusValue> p, [List<DBusValue> children = const []]) =>
        DBusStruct([DBusInt32(id), DBusDict.stringVariant(p), DBusArray.variant(children)]);

    Future<void> appear() async {
      program = d.bus.client();
      item = FakeObject('/StatusNotifierItem', {
        sni: {'Id': const DBusString('sync'), 'Title': const DBusString('File Sync'), 'Status': const DBusString('Active'), 'IconName': const DBusString('sync'), 'Menu': DBusObjectPath('/menu')},
      });
      menu = FakeObject('/menu', {}, onCall: (c) => switch (c.name) {
            'GetLayout' => Future.value(DBusMethodSuccessResponse([
                const DBusUint32(1),
                node(0, {'children-display': const DBusString('submenu')}, [
                  node(1, {'label': const DBusString('_Pause')}),
                  node(2, {'type': const DBusString('separator')}),
                  node(3, {'label': const DBusString('Secret'), 'visible': const DBusBoolean(false)}),
                  node(4, {'label': const DBusString('Start__up'), 'toggle-type': const DBusString('checkmark'), 'toggle-state': const DBusInt32(1)}),
                  node(5, {'label': const DBusString('More'), 'children-display': const DBusString('submenu')}, [node(6, {'label': const DBusString('Deep'), 'enabled': const DBusBoolean(false)})]),
                ]),
              ])),
            _ => null,
          });
      await program.registerObject(item);
      await program.registerObject(menu);
      await program.callMethod(destination: StatusItemsService.busName, path: DBusObjectPath('/StatusNotifierWatcher'), interface: StatusItemsService.busName, name: 'RegisterStatusNotifierItem', values: const [DBusString('/StatusNotifierItem')]);
    }

    setUp(() async => d = await Desk.start());
    tearDown(() => d.close());

    test('come, change, keep their place and go with their program', () async {
      await appear();
      await until(() => d.host.byId('item.sync') != null);
      expect(d.host.visible.first.name, 'File Sync');
      d.host.move('item.sync');
      expect(d.host.applets.last.id, 'item.sync');

      item.props[sni]!['Status'] = const DBusString('Passive');
      await item.emitSignal(sni, 'NewStatus', const [DBusString('Passive')]);
      await until(() => !d.host.visible.any((a) => a.id == 'item.sync'), 'hidden while passive');
      await program.close();
      await until(() => d.host.byId('item.sync') == null);

      await appear();
      await until(() => d.host.byId('item.sync') != null);
      expect(d.host.applets.last.id, 'item.sync');
      final names = await Program(program).call(StatusItemsService.busName, '/StatusNotifierWatcher', 'Get', const [DBusString(StatusItemsService.busName), DBusString('RegisteredStatusNotifierItems')], 'org.freedesktop.DBus.Properties');
      expect(names.single.asVariant().asStringArray().single, endsWith('/StatusNotifierItem'));
    });

    test('the menu is read, and a click goes back', () async {
      await appear();
      await until(() => d.host.byId('item.sync') != null);
      final a = d.host.byId('item.sync')! as StatusItemApplet;
      expect(a.onPressed(), isFalse);
      a.onOpened();
      await until(() => a.item.menu != null);
      final m = a.item.menu!.children;
      expect(m.map((n) => (n.id, n.label, n.separator, n.checked)), [(1, 'Pause', false, null), (2, '', true, null), (4, 'Start_up', false, true), (5, 'More', false, null)]);
      expect(m.last.children.single.enabled, isFalse);
      await a.item.click(m.first);
      // "opened" may come after it: nobody waits for the answers.
      bool clicked(DBusMethodCall c) => c.name == 'Event' && c.values[1] == const DBusString('clicked');
      await until(() => menu.calls.any(clicked));
      final e = menu.calls.singleWhere(clicked);
      expect((e.signature.value, e.values[0], e.values[1]), ('isvu', const DBusInt32(1), const DBusString('clicked')));
    });

    test('one without an object is not shown', () async {
      final p = Program(d.bus.client());
      await p.call(StatusItemsService.busName, '/StatusNotifierWatcher', 'RegisterStatusNotifierItem', const [DBusString('/nothing')]);
      await expectLater(p.call(StatusItemsService.busName, '/StatusNotifierWatcher', 'RegisterStatusNotifierItem', const [DBusString('/not a path')]), throwsA(isA<DBusInvalidArgsException>()));
      await until(() => d.all.statusItems.items.isEmpty);
      expect(d.host.applets.where((a) => a.id.startsWith('item.')), isEmpty);
    });
  });

  group('menus of the programs', () {
    const registrar = ProgramMenusService.busName;
    late DBusClient program;
    late List<ProgramWindow> windows;
    ProgramMenus menus() => d.all.programMenus;
    ProgramWindow window(int id, {int xid = 0, int? parent, Map<String, String>? menu, int? at}) => (id: id, pid: at ?? pid, xid: xid, parent: parent, menu: menu);
    DBusValue node(int id, Map<String, DBusValue> p, [List<DBusValue> children = const []]) =>
        DBusStruct([DBusInt32(id), DBusDict.stringVariant(p), DBusArray.variant(children)]);

    Future<FakeObject> menuAt(String path, String title) async {
      final o = FakeObject(path, {}, onCall: (c) => switch (c.name) {
            'GetLayout' => Future.value(DBusMethodSuccessResponse([
                const DBusUint32(1),
                node(0, {}, [
                  node(1, {'label': DBusString(title), 'children-display': const DBusString('submenu')}, [
                    node(2, {'label': const DBusString('_New'), 'shortcut': DBusArray(DBusSignature('as'), [DBusArray.string(const ['Control', 'Shift', 'n'])])}),
                    node(3, {'type': const DBusString('separator')}),
                    node(4, {'label': const DBusString('Recent'), 'children-display': const DBusString('submenu')}, [node(5, {'label': const DBusString('one')})]),
                  ]),
                ]),
              ])),
            _ => null,
          });
      await program.registerObject(o);
      return o;
    }

    Future<void> register(int id, String path) =>
        Program(program).call(registrar, '/com/canonical/AppMenu/Registrar', 'RegisterWindow', [DBusUint32(id), DBusObjectPath(path)]);
    String? title() => menus().menus?.firstOrNull?.title;

    setUp(() async {
      d = await Desk.start();
      program = d.bus.client();
      windows = [window(1)];
    });
    tearDown(() => d.close());

    test('dbusmenu: read, choose in a submenu, gone with the program', () async {
      final o = await menuAt('/m', '_File');
      d.all.programMenus.sync([window(1, at: 1, menu: {'bus': program.uniqueName, 'path': '/m'})], 1);
      await until(() => title() == 'File');
      final file = menus().menus!.single;
      expect(file.items, hasLength(3));
      expect(((file.items[0] as MenuAction).label, (file.items[0] as MenuAction).shortcut), ('New', 'Ctrl+Shift+N'));
      final recent = file.items[2] as MenuSub;
      menus().opened(file.id);
      menus().activate((recent.items.single as MenuAction).id);
      await until(() => o.calls.any((c) => c.name == 'Event'));
      expect(o.calls.where((c) => c.name == 'AboutToShow').single.values.single, const DBusInt32(1));
      // Not "opened": Firefox shows its own bar then.
      expect(o.calls.where((c) => c.name == 'Event').map((c) => (c.values[0], c.values[1])), [(const DBusInt32(5), const DBusString('clicked'))]);
      d.all.programMenus.sync(const [], null);
      expect(menus().menus, isNull);
    });

    test('registrar: by the number of the window on X11, in turn on Wayland', () async {
      await menuAt('/a', 'A');
      await menuAt('/b', 'B');
      await register(70, '/a');
      await register(71, '/b');
      windows = [window(1, xid: 71), window(2, xid: 70), window(3, xid: 9)];
      d.all.programMenus.sync(windows, 1);
      await until(() => title() == 'B');
      d.all.programMenus.sync(windows, 2);
      await until(() => title() == 'A');
      d.all.programMenus.sync(windows, 3);
      expect(menus().menus, isNull);

      windows = [window(1), window(2), window(3, parent: 2)];
      d.all.programMenus.sync(windows, 1);
      await until(() => title() == 'A');
      d.all.programMenus.sync(windows, 3); // a dialog has those of its window
      await until(() => title() == 'B');
      await program.close();
      await until(() => menus().menus == null, 'gone');
    });

    test('GTK: sections, submenus, what is off or checked, and the action', () async {
      DBusValue link(int g, int m) => DBusStruct([DBusUint32(g), DBusUint32(m)]);
      DBusValue menu(int g, int m, List<Map<String, DBusValue>> items) =>
          DBusStruct([DBusUint32(g), DBusUint32(m), DBusArray(DBusSignature('a{sv}'), [for (final i in items) DBusDict.stringVariant(i)])]);
      final all = {
        0: [menu(0, 0, [{'label': const DBusString('_View'), ':submenu': link(1, 0)}])],
        1: [
          menu(1, 0, [{':section': link(1, 1)}, {':section': link(1, 2)}]),
          menu(1, 1, [{'label': const DBusString('_Big'), 'action': const DBusString('win.size'), 'target': const DBusString('big'), 'accel': const DBusString('<Primary>b')}, {'label': const DBusString('Off'), 'action': const DBusString('win.off')}]),
          menu(1, 2, [{'label': const DBusString('Bar'), 'action': const DBusString('win.bar')}]),
        ],
      };
      final bar = FakeObject('/bar', {}, onCall: (c) => c.name != 'Start'
          ? null
          : Future.value(DBusMethodSuccessResponse([
              DBusArray(DBusSignature('(uuaa{sv})'), [for (final g in c.values.single.asUint32Array()) ...?all[g]]),
            ])));
      DBusValue action(bool on, [DBusValue? state]) => DBusStruct([DBusBoolean(on), DBusSignature(''), DBusArray.variant([?state])]);
      final win = FakeObject('/win', {}, onCall: (c) => c.name != 'DescribeAll'
          ? null
          : Future.value(DBusMethodSuccessResponse([
              DBusDict(DBusSignature('s'), DBusSignature('(bgav)'), {
                const DBusString('size'): action(true, const DBusString('big')),
                const DBusString('off'): action(false),
                const DBusString('bar'): action(true, const DBusBoolean(false)),
              }),
            ])));
      await program.registerObject(bar);
      await program.registerObject(win);
      d.all.programMenus.sync([window(1, menu: {'bus': program.uniqueName, 'menubar': '/bar', 'window': '/win', 'app': ''})], 1);
      await until(() => (menus().menus?.firstOrNull?.items.length ?? 0) == 4 && (menus().menus!.first.items.first as MenuAction).enabled);
      final items = menus().menus!.single.items;
      expect([for (final i in items) if (i is MenuAction) (i.label, i.enabled, i.checked, i.shortcut) else null],
          [('Big', true, true, 'Ctrl+B'), ('Off', false, false, null), null, ('Bar', true, false, null)]);
      menus().activate((items.first as MenuAction).id);
      await until(() => win.calls.any((c) => c.name == 'Activate'));
      expect(win.calls.last.values.take(2), [const DBusString('size'), DBusArray.variant(const [DBusString('big')])]);
    });
  });

  test('players: found when already there, the playing one first, media keys', () async {
    const root = 'org.mpris.MediaPlayer2', player = '$root.Player';
    FakeObject make(String name, String status, String title) => FakeObject('/org/mpris/MediaPlayer2', {
          root: {'Identity': DBusString(name)},
          player: {
            'PlaybackStatus': DBusString(status),
            'CanGoNext': const DBusBoolean(true),
            'Metadata': DBusDict.stringVariant({'xesam:title': DBusString(title), 'xesam:artist': DBusArray.string(const ['A', 'B']), 'mpris:artUrl': const DBusString('https://x/y.png')}),
          },
        });
    final one = make('One', 'Paused', 'First'), two = make('Two', 'Paused', 'Second');
    d = await Desk.start(before: (d) async {
      await d.bus.service('$root.one', [one]);
    });
    final m = d.all.media;
    await until(() => m.current != null);
    expect((m.current!.title, m.current!.artist, m.current!.cover), ('First', 'A, B', null));
    expect(d.all.mediaApplet.active, isFalse);

    final c = await d.bus.service('$root.two.instance7', [two]);
    await until(() => m.players.length == 2);
    await two.change(player, {'PlaybackStatus': const DBusString('Playing')});
    await until(() => m.current!.name == 'Two');
    const key = KeyDownEvent(physicalKey: PhysicalKeyboardKey.mediaTrackNext, logicalKey: LogicalKeyboardKey.mediaTrackNext, timeStamp: Duration.zero);
    expect(d.all.mediaApplet.handleKey(key), isTrue);
    await until(() => two.calls.any((c) => c.name == 'Next'));
    await c.close();
    await until(() => m.current!.name == 'One');
    await d.close();
  });

  test('another desktop has the names: Klara leaves them and says so', () async {
    d = await Desk.start(before: (d) => d.bus.service('org.freedesktop.Notifications', []));
    expect(d.all.names, isNot(contains('org.freedesktop.Notifications')));
    expect(d.all.names, contains('org.freedesktop.ScreenSaver'));
    expect(d.all.notificationsApplet.available, isFalse);
    expect(d.all.notificationsApplet.unavailableReason, contains('Another program'));
    await d.close();
  });

  testWidgets('a banner: text, button, close', (t) async {
    final s = NotificationService();
    var used = '';
    s.onOpen = (n) => used = n.summary;
    await t.pumpWidget(WidgetsApp(color: const Color(0xFFFFFFFF), builder: (_, _) => Overlay.wrap(child: Align(alignment: Alignment.topRight, child: NotificationBanners(service: s)))));
    s.post((id) => AppNotification(id: id, summary: 'Mail', body: 'From <b>Ana</b>', actions: const [('reply', 'Reply')], time: DateTime.now()));
    await t.pumpAndSettle();
    expect(find.text('From Ana', findRichText: true), findsOneWidget);
    expect(find.text('Reply'), findsOneWidget);
    await t.tap(find.text('Mail'));
    await t.pumpAndSettle();
    expect(used, 'Mail');
    expect(find.text('Mail'), findsNothing);
    s.dispose();
  });

  testWidgets('a link in a banner: shows where it leads, opens, stays in the list', (t) async {
    final s = NotificationService();
    final did = <String>[];
    s
      ..onOpen = ((n) => did.add('open'))
      ..onLink = (u) => did.add('$u');
    await t.pumpWidget(WidgetsApp(color: const Color(0xFFFFFFFF), builder: (_, _) => Overlay.wrap(child: Align(alignment: Alignment.topRight, child: NotificationBanners(service: s)))));
    s.post((id) => AppNotification(id: id, summary: 'Mail', body: '<a href="https://evil.org/">https://bank.org</a>', time: DateTime.now()));
    await t.pumpAndSettle();
    final at = t.getTopLeft(find.text('https://bank.org', findRichText: true)) + const Offset(20, 8);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(at);
    await t.pumpAndSettle();
    expect(find.text('https://evil.org/'), findsOneWidget);
    await mouse.down(at);
    await mouse.up();
    await t.pumpAndSettle();
    expect(did, ['https://evil.org/']);
    expect(s.banners, isEmpty);
    expect(s.all, hasLength(1));
    await mouse.removePointer();
    s.dispose();
  });

  group('portal', () {
    const path = '/org/freedesktop/portal/desktop', settings = 'org.freedesktop.impl.portal.Settings', files = 'org.freedesktop.impl.portal.FileChooser';
    late Program p;
    setUp(() async {
      d = await Desk.start();
      p = Program(d.bus.client());
    });
    tearDown(() => d.close());

    DBusValue filter(String name, List<(int, String)> rules) => DBusStruct([
          DBusString(name),
          DBusArray(DBusSignature('(us)'), [for (final (t, v) in rules) DBusStruct([DBusUint32(t), DBusString(v)])]),
        ]);
    Future<List<DBusValue>> ask(Program p, String method, [Map<String, DBusValue> options = const {}, String id = 'r1']) => p.call(PortalService.busName, path, method,
        [DBusObjectPath('$path/request/x/$id'), const DBusString('editor'), const DBusString(''), const DBusString('Pick'), DBusDict.stringVariant(options)], files);

    test('dark mode: read, and heard when it changes', () async {
      Future<DBusValue> read(String key) async => (await p.call(PortalService.busName, path, 'Read', [const DBusString('org.freedesktop.appearance'), DBusString(key)], settings)).single.asVariant();
      expect(await read('color-scheme'), const DBusUint32(2));
      final heard = <String>[];
      DBusSignalStream(p.client, interface: settings, name: 'SettingChanged').listen((s) => heard.add('${s.values[1].asString()}=${s.values[2].asVariant().toNative()}'));
      await p.client.ping();
      d.all.portal.look = (dark: true, accent: 0xFF0A84FF);
      await until(() => heard.length == 3);
      expect(heard, ['color-scheme=1', 'color-scheme=prefer-dark', 'gtk-theme=Klara-dark']);
      expect(await read('color-scheme'), const DBusUint32(1));
      await expectLater(read('nothing'), throwsA(isA<DBusMethodResponseException>()));
      final all = (await p.call(PortalService.busName, path, 'ReadAll', [DBusArray.string(['org.freedesktop.*'])], settings)).single;
      expect(all.asDict().keys, [const DBusString('org.freedesktop.appearance')]);
    });

    test('the settings of GTK come along, ours win', () async {
      const gnome = 'org.gnome.desktop.interface';
      final gtk = BusObject(path, settings, methods: {
        'ReadAll': BusMethod('as', 'a{sa{sv}}', (_) => [
              DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
                const DBusString(gnome): DBusDict.stringVariant(const {'cursor-size': DBusInt32(48), 'gtk-theme': DBusString('Other')}),
                const DBusString('org.freedesktop.appearance'): DBusDict.stringVariant(const {'color-scheme': DBusUint32(0)}),
              }),
            ]),
      });
      final c = d.bus.client();
      await c.registerObject(gtk);
      await c.requestName('org.freedesktop.impl.portal.desktop.gtk');
      Future<Map<Object?, Object?>> all() async => (await p.call(PortalService.busName, path, 'ReadAll', [DBusArray.string([])], settings)).single.toNative() as Map;
      final v = await all();
      expect(v[gnome], containsPair('cursor-size', 48));
      expect(v[gnome], containsPair('gtk-theme', 'Klara'));
      expect((v['org.freedesktop.appearance']! as Map)['color-scheme'], 2);
      final heard = <String>[];
      DBusSignalStream(p.client, interface: settings, sender: PortalService.busName).listen((s) => heard.add(s.values[1].asString()));
      await p.client.ping();
      gtk.emit('SettingChanged', const [DBusString(gnome), DBusString('gtk-theme'), DBusVariant(DBusString('Third'))]);
      gtk.emit('SettingChanged', const [DBusString(gnome), DBusString('cursor-size'), DBusVariant(DBusInt32(24))]);
      await until(() => heard.isNotEmpty);
      expect(heard, ['cursor-size']);
      expect((await all())[gnome], containsPair('cursor-size', 24));
    });

    test('open: the question arrives whole, the answer names the filter', () async {
      final images = filter('Images', [(0, '*.png'), (1, 'image/*')]), any = filter('All', [(0, '*')]);
      final r = ask(p, 'OpenFile', {
        'multiple': const DBusBoolean(true),
        'accept_label': const DBusString('_Import'),
        'filters': DBusArray(DBusSignature('(sa(us))'), [images, any]),
        'current_filter': any,
        'current_folder': DBusArray.byte([...utf8.encode('/tmp/снимки'), 0]),
        'choices': DBusArray(DBusSignature('(ssa(ss)s)'), [
          DBusStruct([const DBusString('ro'), const DBusString('Read only'), DBusArray(DBusSignature('(ss)')), const DBusString('')]),
        ]),
      });
      await until(() => d.asked.isNotEmpty);
      final q = d.asked.single;
      expect((q.kind, q.appId, q.title, q.multiple, q.filter, q.folder), (ChooserKind.openFile, 'editor', 'Pick', true, 1, '/tmp/снимки'));
      expect(q.filters.first.matches('A.PNG', (_) => false), isTrue);
      expect(q.choices.single.value, 'false');
      d.answer.complete(const ChooserResult(['/tmp/a b#1.png'], filter: 0, choices: {'ro': 'true'}));
      final [code, results] = await r;
      expect(code, const DBusUint32(0));
      final m = results.asStringVariantDict();
      expect(m['uris']!.asStringArray(), ['file:///tmp/a%20b%231.png']);
      expect(m['current_filter'], images);
      expect(m['choices']!.toNative(), [['ro', 'true']]);
    });

    test('save: a proposed name cannot leave the folder', () async {
      d.answer.complete(null);
      expect((await ask(p, 'SaveFile', {'current_name': const DBusString('../../.bashrc')})).first, const DBusUint32(1));
      expect(d.asked.single.name, '.bashrc');
    });

    test('the program takes its question back, or ends', () async {
      final r = ask(p, 'OpenFile');
      await until(() => d.asked.isNotEmpty);
      await p.call(PortalService.busName, '$path/request/x/r1', 'Close', const [], 'org.freedesktop.impl.portal.Request');
      expect((await r).first, const DBusUint32(1));

      d.answer = Completer();
      final other = Program(d.bus.client());
      ask(other, 'OpenFile', const {}, 'r2').ignore();
      await until(() => d.asked.length == 2);
      await other.client.close();
      await until(() => d.answer.isCompleted);
    });
  });
}
