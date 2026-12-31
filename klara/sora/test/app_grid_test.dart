import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_pod/klara_pod.dart';
import 'package:klara_pod/testing.dart';
import 'package:klara_ui/klara_ui.dart';
import 'package:sora/src/app_grid.dart';

class _Shell extends SimulatedShell {
  _Shell()
      : super(catalog: const [
          AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true),
          AppEntry(id: launcherAppId, name: 'Apps', iconName: 'x'),
          AppEntry(id: 'mail', name: 'Mail', iconName: 'x'),
        ], pinned: const [filesAppId, launcherAppId]);
}

void main() {
  // Real sockets do not progress inside a widget test's fake time.
  Future<void> real(WidgetTester t, bool Function() ok) => t.runAsync(() => eventually(ok));

  testWidgets('indexes installed AppImages, installs, searches, launches', (t) async {
    final shell = _Shell();
    late FakeServices appd;
    late PodService pods;
    final uninstall = <String>[];
    await t.runAsync(() async {
      appd = await FakeServices.start();
      appd.apps = [
        {'package_id': 'krita', 'name': 'Krita', 'file_path': '/a/k.AppImage', 'categories': ['Graphics']},
      ];
      pods = PodService(connect: appd.connect);
      await eventually(() => pods.available);
    });
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: DefaultTextStyle(
          style: KlaraTokens.text,
          child: Overlay(initialEntries: [
            OverlayEntry(
              builder: (_) => AppGrid(
                  shell: shell, pods: pods, onUninstall: (a) => uninstall.add(a.packageId), onShowInFiles: (_) {}),
            ),
          ]),
        ),
      ),
    ));
    expect(find.text('Krita'), findsNothing);

    shell.dockActivate(launcherAppId);
    await t.pumpAndSettle();
    expect(find.text('Krita'), findsOneWidget);
    expect(find.text('Mail'), findsOneWidget);
    expect(find.text('Apps'), findsNothing);

    // A new install appears by itself: progress first, then the app.
    appd.emit('Installing', ['b', 'Blender', 1, 2]);
    await real(t, () => pods.installs.isNotEmpty);
    await t.pump();
    expect(find.text('Installing…'), findsOneWidget);
    appd.emit('AppRegistered', [{'package_id': 'b', 'name': 'Blender', 'file_path': '/a/b.AppImage'}]);
    appd.emit('InstallFinished', ['b', true]);
    await real(t, () => pods.installs.isEmpty);
    await t.pump();
    expect(find.text('Blender'), findsOneWidget);

    // Wiggle mode: only AppImages get an ✕.
    await t.longPress(find.text('Krita'));
    await t.pump();
    final cross = find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_CrossPainter');
    expect(cross, findsNWidgets(2));
    await t.tap(cross.first);
    await t.pump();
    expect(uninstall, ['b']);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(shell.appGridOpen, isTrue);

    // Search by category, Return launches it.
    await t.enterText(find.byType(EditableText), 'graph');
    await t.pump();
    expect(find.text('Krita'), findsOneWidget);
    expect(find.text('Mail'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(shell.appGridOpen, isFalse);
    await real(t, () => appd.requests.isNotEmpty);
    expect(appd.requests.single.$1, 'Launch');
    expect(appd.requests.single.$2['package_id'], 'krita');

    await t.runAsync(() async {
      pods.dispose();
      await appd.close();
    });
    shell.dispose();
  }, skip: !Platform.isLinux);

  test('search ranks prefixes first', () {
    AppGridItem i(String n) => AppGridItem(id: n, name: n, icon: '');
    expect([for (final x in appGridSearch([i('Photo Maker'), i('Remake'), i('Make')], 'mak')) x.name], ['Make', 'Photo Maker', 'Remake']);
  });
}
