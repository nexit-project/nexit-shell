import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_applets/klara_applets.dart';

void main() {
  late Directory dir;
  late File file;
  late DateTime now;
  late List<(double, double, double)> sent;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('klara_night');
    file = File('${dir.path}/nightlight.json');
    now = DateTime(2026, 12, 29, 12);
    sent = [];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  NightLightService make({bool can = true}) => NightLightService(
        file: file,
        now: () => now,
        fade: Duration.zero,
        configure: (r, g, b) async {
          sent.add((r, g, b));
          return can;
        },
      );

  test('6500 K is plain white, less is warmer', () {
    expect(NightLightService.colours(6500), (1.0, 1.0, 1.0));
    final (r, g, b) = NightLightService.colours(3500);
    expect(r, 1);
    expect(g, inInclusiveRange(0.7, 0.8));
    expect(b, inInclusiveRange(0.5, 0.6));
  });

  test('switched by hand, remembered', () async {
    final s = make();
    await pumpEventQueue();
    expect(s.available, isTrue);
    expect(sent.single, (1.0, 1.0, 1.0));
    s.on = true;
    expect(sent.last.$3, lessThan(0.8));
    s.dispose();
    final again = make();
    expect(again.on, isTrue);
    expect(sent.last.$3, lessThan(0.8));
    again.dispose();
  });

  testWidgets('follows the clock over midnight; by hand counts until it turns', (tester) async {
    final s = make()..scheduled = true;
    expect(s.on, isFalse);
    now = DateTime(2026, 12, 29, 20);
    await tester.pump(const Duration(seconds: 21));
    expect(s.on, isTrue);
    s.on = false;
    now = DateTime(2026, 12, 30, 2);
    await tester.pump(const Duration(seconds: 21));
    expect(s.on, isFalse);
    now = DateTime(2026, 12, 30, 7);
    await tester.pump(const Duration(seconds: 21));
    expect(s.on, isFalse);
    now = DateTime(2026, 12, 30, 20, 1);
    await tester.pump(const Duration(seconds: 21));
    expect(s.on, isTrue);
    s.dispose();
    // Off since the morning: the schedule turned while nobody looked.
    now = DateTime(2026, 12, 31, 10);
    final again = make();
    expect(again.on, isFalse);
    again.dispose();
  });

  test('a screen that cannot', () async {
    final s = make(can: false);
    await pumpEventQueue();
    expect(s.available, isFalse);
    s.dispose();
  });
}
