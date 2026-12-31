import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:sora/src/window_layer.dart';
import 'package:sora/src/window_switcher.dart';

void main() {
  SimulatedShell make() => SimulatedShell(
        catalog: const [
          AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true),
          AppEntry(id: 'a', name: 'A', iconName: 'x'),
          AppEntry(id: 'b', name: 'B', iconName: 'x'),
        ],
        pinned: const [],
      );

  /// The switcher with its keys, as in Sora.
  Future<(SimulatedShell, WindowSwitcher)> start(WidgetTester tester) async {
    final shell = make();
    final switcher = WindowSwitcher(shell)..follow();
    bool onKey(KeyEvent e) => switcher.handleKey(e) || switcher.opens(e);
    HardwareKeyboard.instance.addHandler(onKey);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: WindowSwitcherLayer(switcher: switcher)));
    addTearDown(() {
      HardwareKeyboard.instance.removeHandler(onKey);
      switcher.dispose();
      shell.dispose();
    });
    return (shell, switcher);
  }

  testWidgets('a quick Alt+Tab goes back and forth without showing', (tester) async {
    final (shell, switcher) = await start(tester);
    final a = shell.openWindow('a'), b = shell.openWindow('b');
    for (final want in [a, b]) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(shell.shellTakesKeyboard, isTrue);
      expect(switcher.visible, isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(shell.focusedWindow?.id, want);
      expect(shell.shellTakesKeyboard, isFalse);
    }
  });

  testWidgets('steps in both directions, Esc leaves things as they were', (tester) async {
    final (shell, switcher) = await start(tester);
    final files = shell.windows.single.id;
    final a = shell.openWindow('a'), b = shell.openWindow('b');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Klara Files'), findsOneWidget);
    expect(switcher.selected, a);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(switcher.selected, files);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(switcher.selected, a);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(shell.focusedWindow?.id, b);
  });

  testWidgets('minimized windows are last and come back; other Workspaces count', (tester) async {
    final (shell, switcher) = await start(tester);
    final files = shell.windows.single.id;
    final a = shell.openWindow('a'), b = shell.openWindow('b');
    shell.minimizeWindow(a);
    shell.moveWindowToWorkspace(files, 1);
    shell.focusWindow(b);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect([for (final w in switcher.windows) w.id], [b, files, a]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(shell.currentWorkspace, 1);
    switcher.opens(const KeyDownEvent(physicalKey: PhysicalKeyboardKey.tab, logicalKey: LogicalKeyboardKey.tab, timeStamp: Duration.zero));
    expect(switcher.isOpen, isFalse, reason: 'Tab alone');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    switcher.select(a);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(shell.windowById(a)!.minimized, isFalse);
    expect(shell.focusedWindow?.id, a);
  });

  testWidgets('dragging a title bar to the edge shows where, then snaps', (tester) async {
    final shell = make()..setScreen(const Size(800, 600), const Rect.fromLTRB(0, 30, 800, 520));
    addTearDown(shell.dispose);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ListenableBuilder(listenable: shell, builder: (_, _) => WindowLayer(shell: shell)),
    ));
    await tester.pump(const Duration(seconds: 1));
    final id = shell.windows.single.id, before = shell.windows.single.rect.size;
    final hold = await tester.startGesture(shell.windows.single.rect.topLeft + const Offset(300, 26));
    await hold.moveBy(const Offset(-40, 0));
    await hold.moveTo(const Offset(2, 300));
    await tester.pump();
    expect(find.byKey(const ValueKey('snap-preview')), findsOneWidget);
    await hold.up();
    await tester.pump();
    expect(find.byKey(const ValueKey('snap-preview')), findsNothing);
    expect(shell.windowById(id)!.snap, SnapZone.left);
    expect(shell.windowById(id)!.rect, const Rect.fromLTRB(0, 30, 400, 520));
    await tester.pump(const Duration(seconds: 2));

    // Pulled away it has its size again, under the pointer.
    final away = await tester.startGesture(const Offset(300, 56));
    await away.moveBy(const Offset(40, 40));
    await away.moveBy(const Offset(10, 10));
    await away.up();
    final w = shell.windowById(id)!;
    expect(w.snap, isNull);
    expect(w.rect.size, before);
    expect(w.rect.contains(const Offset(350, 106)), isTrue);
    await tester.pump(const Duration(seconds: 2));
  });
}
