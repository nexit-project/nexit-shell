import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_pod/testing.dart' show eventually;
import 'package:klara_wayland/klara_wayland.dart';
import 'package:sora/src/screenshots.dart';

/// Two screens side by side: a red one, and a green one with twice the pixels.
List<ScreenPicture> _two() {
  ScreenPicture one(Rect r, int scale, List<int> bgra) {
    final w = r.width.toInt() * scale, h = r.height.toInt() * scale;
    return ScreenPicture(r, w, h, Uint8List.fromList([for (var i = 0; i < w * h; i++) ...bgra]));
  }

  return [
    one(const Rect.fromLTWH(0, 0, 400, 300), 1, [0, 0, 255, 255]),
    one(const Rect.fromLTWH(400, 0, 400, 300), 2, [0, 255, 0, 255]),
  ];
}

Future<List<int>> _pixel(ui.Image i, int x, int y) async {
  final d = await i.toByteData();
  final at = (y * i.width + x) * 4;
  return [for (var k = 0; k < 4; k++) d!.getUint8(at + k)];
}

void main() {
  late Directory dir;
  late SimulatedShell shell;
  late Screenshots shots;
  late List<String> copied, saved;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('klara_shots_');
    shell = SimulatedShell(catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true)], pinned: const []);
    copied = [];
    saved = [];
    shots = Screenshots(
      shell: shell,
      capture: () async => _two(),
      folder: () => '${dir.path}/Screenshots',
      copy: (p) async => copied.add(p),
      onSaved: saved.add,
      onError: (m) => fail(m),
    );
  });
  tearDown(() {
    shots.dispose();
    shell.dispose();
    dir.deleteSync(recursive: true);
  });

  test('a picture as the compositor sends it', () {
    final d = ByteData(24 + 2 * 1 * 4);
    for (final (i, v) in [-5, 7, 2, 1, 2, 1].indexed) {
      d.setInt32(i * 4, v, Endian.host);
    }
    final p = ScreenPicture.read(d)!;
    expect(p.rect, const Rect.fromLTWH(-5, 7, 2, 1));
    expect(p.bgra, hasLength(8));
    expect(ScreenPicture.read(ByteData(30)), isNull);
  });

  testWidgets('everything, in the pixels of the sharpest screen', (t) async {
    await t.runAsync(() async {
      await shots.everything();
      final f = File(saved.single);
      expect(copied, saved);
      expect(f.path, contains('/Screenshots/Screenshot 20'));
      final i = await decodeImageFromList(f.readAsBytesSync());
      expect((i.width, i.height), (1600, 600));
      expect(await _pixel(i, 790, 300), [255, 0, 0, 255]);
      expect(await _pixel(i, 810, 300), [0, 255, 0, 255]);
    });
  });

  testWidgets('a part is dragged, a window is clicked, Esc leaves nothing', (t) async {
    shell.openWindow(filesAppId, rect: const Rect.fromLTWH(420, 20, 200, 100));
    await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: ScreenshotLayer(screenshots: shots)));

    await t.runAsync(shots.choose);
    await t.pump();
    expect(shell.shellTakesKeyboard, isTrue);
    final g = await t.startGesture(const Offset(350, 50));
    await g.moveTo(const Offset(450, 90));
    await t.pump();
    await t.runAsync(() async {
      await g.up();
      await eventually(() => saved.isNotEmpty);
      final i = await decodeImageFromList(File(saved.single).readAsBytesSync());
      expect((i.width, i.height), (200, 80));
    });
    await t.pump();
    expect(shell.shellTakesKeyboard, isFalse);

    await t.runAsync(shots.choose);
    await t.pump();
    await t.runAsync(() async {
      await t.tapAt(const Offset(500, 60));
      await eventually(() => saved.length == 2);
      final i = await decodeImageFromList(File(saved.last).readAsBytesSync());
      expect((i.width, i.height), (400, 200));
      expect((await _pixel(i, 0, 0)).last, 0); // round corners
    });
    await t.pump();

    await t.runAsync(shots.choose);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(shots.choosing, isNull);
    expect(saved, hasLength(2));
  });
}
