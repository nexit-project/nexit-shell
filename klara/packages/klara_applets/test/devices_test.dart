import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_applets/testing.dart';
import 'package:klara_core/klara_core.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('klara_devices_'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('pointer', () {
    test('settings are sent at the start and remembered', () {
      final sent = <Map<String, Object?>>[];
      final file = File('${dir.path}/pointer.json');
      final p = PointerService(configure: sent.add, file: file);
      expect((sent.single['touchpad']! as Map)['natural'], isTrue);
      expect((sent.single['mouse']! as Map)['natural'], isFalse);
      p.touchpad = p.touchpad.copyWith(tap: false, speed: 0.5);
      expect((sent.last['touchpad']! as Map)['tap'], isFalse);
      final again = PointerService(configure: sent.add, file: file);
      expect((again.touchpad.tap, again.touchpad.speed, again.touchpad.natural), (false, 0.5, true));
    });

    test('a broken file gives the defaults', () {
      final file = File('${dir.path}/pointer.json')..writeAsStringSync('{"mouse": {"speed": "fast", "flat": 3}, "touchpad": 1');
      expect(PointerService(configure: null, file: file).mouse.speed, 0);
    });
  });

  group('displays', () {
    Map<String, Object?> screen(String name, {double x = 0, double w = 1920, double h = 1080, bool primary = false, bool on = true, double scale = 1}) => {
          'name': name, 'monitor': 'Maker $name', 'on': on, 'primary': primary, 'x': x, 'y': 0, 'w': w / scale, 'h': h / scale, //
          'scale': scale, 'transform': 0, 'width': w, 'height': h, 'mhz': 60000,
          'modes': [[1280, 720, 60000], [1920, 1080, 60000], [1920, 1080, 144000]],
        };
    late List<Map<String, Object?>> sent;
    late DisplayService s;
    late File file;
    DisplayService service() => DisplayService(
          file: file,
          configure: (c) async {
            sent.add(c);
            return true;
          },
        );
    setUp(() {
      sent = [];
      file = File('${dir.path}/displays.json');
      s = service();
    });
    void two(DisplayService s, {double scale = 1}) => s.screensChanged({'mirror': false, 'screens': [screen('A', primary: true, scale: scale), screen('B', x: 1920 / scale)]});

    test('modes: largest and fastest first', () {
      two(s);
      expect(s.primary!.modes.first, const DisplayMode(1920, 1080, 144000));
      expect(const DisplayMode(1, 1, 59940).rate, '59.94 Hz');
      expect(const DisplayMode(1, 1, 59997).rate, '60 Hz');
    });

    test('a new scale moves the neighbour up; it is remembered per set of monitors', () async {
      two(s);
      expect(sent, isEmpty);
      await s.setScale(2);
      final b = (sent.single['screens']! as List).last as Map;
      expect(b['x'], 960);
      two(s, scale: 2); // as the compositor answers
      s.keep();

      final again = service();
      again.screensChanged({'screens': [screen('A', primary: true)]});
      expect(sent, hasLength(1)); // never seen alone
      two(again);
      expect(sent, hasLength(2));
      expect(((sent.last['screens']! as List).first as Map)['scale'], 2);
      two(again, scale: 2);
      expect(sent, hasLength(2)); // no loop
    });

    test('a scale from before the displays are known', () {
      s.setScale(1.5);
      expect(sent, isEmpty);
      two(s);
      expect(((sent.single['screens']! as List).first as Map)['scale'], 1.5);
    });

    test('switching off the main display gives another one the Dock', () {
      two(s);
      final next = s.replaced(s.primary!.copyWith(on: false, primary: false));
      expect([for (final d in next) (d.name, d.on, d.primary)], [('A', false, false), ('B', true, true)]);
    });

    test('displays touch and do not overlap', () {
      const a = Rect.fromLTWH(0, 0, 1000, 800);
      Rect at(double x, double y, [List<Rect> others = const [a]]) => DisplayService.beside(Rect.fromLTWH(x, y, 500, 400), others);
      expect(at(1200, 20), const Rect.fromLTWH(1000, 0, 500, 400));
      expect(at(-700, 390), const Rect.fromLTWH(-500, 400, 500, 400));
      expect(at(300, -300), const Rect.fromLTWH(300, -400, 500, 400));
      final far = at(5000, 5000); // near the corner, still along an edge
      expect(far.overlaps(a), isFalse);
      expect(far.inflate(1).intersect(a).longestSide, greaterThan(50));
      expect(at(1100, 0, const [a, Rect.fromLTWH(1000, 0, 500, 800)]).overlaps(a), isFalse);
    });

    testWidgets('settings: what is not confirmed goes back', (t) async {
      two(s);
      Widget? sheet;
      late StateSetter set;
      await t.pumpWidget(WidgetsApp(
        color: const Color(0xFFFFFFFF),
        builder: (_, _) => Overlay.wrap(
          child: StatefulBuilder(builder: (context, setState) {
            set = setState;
            return Stack(children: [
              SingleChildScrollView(child: DisplaysPage(service: s, openSheet: (w) => set(() => sheet = w), closeSheet: () => set(() => sheet = null))),
              if (sheet != null) Center(child: sheet),
            ]);
          }),
        ),
      ));
      await t.tap(find.text('1920 × 1080  ▾'));
      await t.pumpAndSettle();
      await t.tap(find.text('1280 × 720'));
      await t.pumpAndSettle();
      expect(((sent.last['screens']! as List).first as Map)['width'], 1280);
      expect(find.text('Keep these display settings?'), findsOneWidget);
      for (var i = 0; i < 16; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      expect(find.text('Keep these display settings?'), findsNothing);
      expect(((sent.last['screens']! as List).first as Map)['width'], 1920);
      expect(file.existsSync(), isFalse);
    });
  });

  group('disks', () {
    const root = '/org/freedesktop/UDisks2', name = 'org.freedesktop.UDisks2';
    late FakeSystem system;
    late DiskService disks;
    setUp(() async => system = await FakeSystem.start(dir));

    DBusArray points(List<String> paths) => DBusArray(DBusSignature('ay'), [for (final p in paths) DBusArray.byte([...p.codeUnits, 0])]);

    Future<void> until(bool Function() test) async {
      for (var i = 0; i < 200 && !test(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(test(), isTrue);
    }

    test('a stick is mounted when the screen is not locked, and ejected', () async {
      late final FakeObject stick, drive;
      var busy = true;
      stick = FakeObject('$root/block_devices/sdb1', {
        '$name.Block': {
          'Drive': DBusObjectPath('$root/drives/Stick'), 'IdLabel': const DBusString('PHOTOS'), 'HintAuto': const DBusBoolean(true), //
          'HintSystem': const DBusBoolean(false), 'HintIgnore': const DBusBoolean(false), 'Size': const DBusUint64(16000000000),
        },
        '$name.Filesystem': {'MountPoints': points([])},
      }, onCall: (c) => switch (c.name) {
            'Mount' => () async {
                await stick.change('$name.Filesystem', {'MountPoints': points(['/media/me/PHOTOS'])});
                return DBusMethodSuccessResponse([const DBusString('/media/me/PHOTOS')]);
              }(),
            'Unmount' => () async {
                if (busy) return DBusMethodErrorResponse('$name.Error.DeviceBusy', [const DBusString('target is busy')]);
                await stick.change('$name.Filesystem', {'MountPoints': points([])});
                return DBusMethodSuccessResponse();
              }(),
            _ => null,
          });
      drive = FakeObject('$root/drives/Stick', {'$name.Drive': {'Ejectable': const DBusBoolean(true), 'Vendor': const DBusString('ACME')}});
      final inside = FakeObject('$root/block_devices/sda1', {
        '$name.Block': {'Drive': DBusObjectPath('$root/drives/Stick'), 'HintSystem': const DBusBoolean(true), 'IdLabel': const DBusString('root')},
        '$name.Filesystem': {'MountPoints': points(['/'])},
      });
      await system.service(name, [FakeObject(root, {}, isObjectManager: true), stick, drive, inside]);

      disks = DiskService(system.client());
      final mounted = <Volume>[];
      disks.onMounted = mounted.add;
      await until(() => disks.volumes.isNotEmpty);
      expect(disks.volumes.single.name, 'PHOTOS');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(stick.calls, isEmpty);

      disks.paused = false;
      await until(() => mounted.isNotEmpty && disks.volumes.single.mounted);
      expect(mounted.single.path, '/media/me/PHOTOS');

      await expectLater(disks.eject(disks.volumes.single), throwsA(isA<AppletException>().having((e) => e.message, 'message', contains('in use'))));
      expect(drive.calls, isEmpty);
      busy = false;
      await disks.eject(disks.volumes.single);
      expect(drive.calls.single.name, 'Eject');
      await until(() => !disks.volumes.single.mounted);
      // Not again by itself.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(stick.calls.where((c) => c.name == 'Mount'), hasLength(1));
      disks.dispose();
      await system.close();
    });
  });
}
