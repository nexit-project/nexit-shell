import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';

void main() {
  late GlassMenuHandle menu;
  final changes = ValueNotifier(0);
  final told = <(String, bool)>[];
  var items = <MenuEntry>[];

  Future<void> open(WidgetTester tester) async {
    told.clear();
    items = const [
      MenuAction('open', 'Open'),
      MenuSub('recent', 'Recent', [MenuAction('off', 'Off', enabled: false), MenuAction('one', 'One')]),
      MenuDivider(),
      MenuAction('quit', 'Quit'),
    ];
    await tester.pumpWidget(WidgetsApp(
      color: const Color(0xFF000000),
      onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox.expand()),
    ));
    menu = showGlassMenu(
      context: tester.element(find.byType(SizedBox).last),
      anchor: const Offset(20, 30),
      items: items,
      changes: changes,
      current: () => items,
      onSubmenu: (id, open) => told.add((id, open)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  testWidgets('Esc closes, also after the program changed the menu', (tester) async {
    await open(tester);
    items = [...items, const MenuAction('new', 'New')];
    changes.value++;
    await tester.pumpAndSettle();
    expect(find.text('New'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(menu.isOpen, isFalse);
    expect(await menu.result, isNull);
  });

  testWidgets('keyboard: into the submenu, over what is off, back and choose', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('One'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('One'), findsNothing);
    expect(told, [('recent', true), ('recent', false)]);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect((await menu.result)?.id, 'one');
  });

  testWidgets('mouse: the submenu opens on hover and takes the click', (tester) async {
    await open(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Recent')));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('One'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('One')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect((await menu.result)?.id, 'one');
    await mouse.removePointer();
  });
}
