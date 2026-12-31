import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:sora/src/dock_pins.dart';

void main() {
  test('the Dock stays as the person left it', () {
    final dir = Directory.systemTemp.createTempSync('klara_pins_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pins = DockPins(stateDir: dir);
    expect(pins.load(), isNull);
    final shell = SimulatedShell(catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true)], pinned: const [filesAppId, 'a']);
    pins.follow(shell);
    shell.setPinned('b', true);
    pins.dispose();
    expect(DockPins(stateDir: dir).load(), [filesAppId, 'a', 'b']);
    // Saved before the file manager got its name.
    File('${dir.path}/dock.json').writeAsStringSync('{"pinned":["a","finder","b"]}');
    expect(DockPins(stateDir: dir).load(), ['a', filesAppId, 'b']);
    File('${dir.path}/dock.json').writeAsStringSync('{broken');
    expect(DockPins(stateDir: dir).load(), isNull);
    shell.dispose();
  });
}
