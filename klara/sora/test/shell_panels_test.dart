import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:sora/src/catalog.dart';
import 'package:sora/src/shell_panels.dart';

void main() {
  late SimulatedShell shell;
  late ShellPanels panels;

  Future<void> start(WidgetTester t) async {
    shell = SimulatedShell(catalog: demoCatalog, pinned: const [], launchDelay: Duration.zero);
    panels = ShellPanels(shell);
    addTearDown(shell.dispose);
    addTearDown(panels.dispose);
    await t.pumpWidget(WidgetsApp(
      color: const Color(0xFF000000),
      pageRouteBuilder: <T>(s, b) => PageRouteBuilder<T>(settings: s, pageBuilder: (c, _, _) => b(c)),
      home: ShellPanelsLayer(panels: panels),
    ));
  }

  test('the version is the one of Sora', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: ${KlaraInfo.version}'));
  });

  testWidgets('About names the author of our apps, not of others', (t) async {
    await start(t);
    for (final app in [null, shell.appById(filesAppId)]) {
      panels.open(AboutPanel(app));
      await t.pumpAndSettle();
      expect(find.text(app?.name ?? 'Klara Desktop Suite'), findsOneWidget);
      expect(find.text('Ivan Ivanov'), findsOneWidget);
      expect(find.text('me@ivanov.pro'), findsOneWidget);
    }
    expect(shell.shellTakesKeyboard, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(panels.current, isNull);
    expect(shell.shellTakesKeyboard, isFalse);

    panels.open(AboutPanel(shell.appById('mail'), '2.1'));
    await t.pumpAndSettle();
    expect(find.text('2.1'), findsOneWidget);
    expect(find.text('Ivan Ivanov'), findsNothing);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(panels.current, isNull);
  });

  testWidgets('Help lists the shortcuts of the app', (t) async {
    await start(t);
    panels.open(HelpPanel(shell.appById(filesAppId)!));
    await t.pumpAndSettle();
    expect(find.text('Everywhere'), findsOneWidget);
    await t.scrollUntilVisible(find.text('New Folder'), 100);
    expect(find.text('New Folder'), findsOneWidget);
  });

  testWidgets('Force Quit ends the chosen app', (t) async {
    await start(t);
    shell.launch('mail');
    await t.pump(const Duration(milliseconds: 10));
    panels.open(const ForceQuitPanel());
    await t.pumpAndSettle();
    expect(find.text('Klara Files'), findsNothing, reason: 'it always runs');
    await t.tap(find.text('Force Quit'));
    expect(shell.runningApps, contains('mail'), reason: 'nothing chosen');
    await t.tap(find.text('Mail'));
    await t.pump();
    await t.tap(find.text('Force Quit'));
    await t.pumpAndSettle();
    expect(shell.runningApps, isNot(contains('mail')));
    expect(find.text('No apps are running.'), findsOneWidget);
  });
}
