import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';

void main() {
  SimulatedShell make() {
    final s = SimulatedShell(catalog: const [
      AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true, hasSettings: true),
      AppEntry(id: 'a', name: 'A', iconName: 'x'),
      AppEntry(id: 'b', name: 'B', iconName: 'x'),
    ], pinned: const []);
    addTearDown(s.dispose);
    return s;
  }

  test('Hide Others and Show All leave alone what was minimized by hand', () {
    final s = make();
    final byHand = s.openWindow('b'), b = s.openWindow('b'), a = s.openWindow('a');
    s.minimizeWindow(byHand);
    s.performMenuAction('a', 'hide_others');
    expect([for (final w in s.windows) if (!w.minimized) w.id], [a]);
    s.performMenuAction('a', 'show_all');
    expect(s.windowById(b)!.minimized, isFalse);
    expect(s.windowById(byHand)!.minimized, isTrue);
    expect(s.focusedAppId, 'a');
  });

  test('Force Quit does not ask, Quit does', () {
    final s = make()..openWindow('a');
    s.registerCloseGuard('a', (_) => true);
    s.quit('a');
    expect(s.runningApps, contains('a'));
    s.forceQuit('a');
    expect(s.runningApps, isNot(contains('a')));
    expect(s.windows.any((w) => w.appId == 'a'), isFalse);
  });

  test('About and Settings reach the shell UI; only some apps have settings', () {
    final s = make();
    final asked = <String>[];
    s.onAppAction = (app, action) {
      asked.add('$app $action');
      return true;
    };
    s.performMenuAction(filesAppId, 'about');
    s.performMenuAction(filesAppId, 'settings');
    expect(asked, ['files about', 'files settings']);
    bool settings(String id) => s.appById(id)!.menus.first.items.any((e) => e is MenuAction && e.id == 'settings');
    expect(settings(filesAppId), isTrue);
    expect(settings('a'), isFalse);
  });
}
