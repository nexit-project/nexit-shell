import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';

void main() {
  late Directory root;
  late DesktopApps apps;

  File write(String path, String text) => File('${root.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  String entry(String name, String exec, [String more = '']) => '[Desktop Entry]\nType=Application\nName=$name\nExec=$exec\n$more';

  setUp(() {
    root = Directory.systemTemp.createTempSync('klara_autostart_');
    write('share/applications/mail.desktop', entry('Mail', 'mail'));
    apps = DesktopApps(environment: {
      'HOME': root.path,
      'XDG_DATA_DIRS': '${root.path}/share',
      'XDG_CONFIG_DIRS': '${root.path}/etc',
      'XDG_CURRENT_DESKTOP': 'Klara',
      'PATH': '/usr/bin:/bin',
    });
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('only what is for Klara; the person\'s file hides the system\'s', () {
    write('etc/autostart/a.desktop', entry('A', 'a'));
    write('etc/autostart/b.desktop', entry('B', 'b'));
    write('.config/autostart/b.desktop', '[Desktop Entry]\nHidden=true\n');
    write('etc/autostart/gnome.desktop', entry('Gnome', 'g', 'OnlyShowIn=GNOME;'));
    write('etc/autostart/not.desktop', entry('Not', 'n', 'NotShowIn=Klara;'));
    write('etc/autostart/gone.desktop', entry('Gone', 'x', 'TryExec=/no/such/program'));
    write('etc/autostart/off.desktop', entry('Off', 'o', 'X-GNOME-Autostart-enabled=false'));
    final a = Autostart(apps);
    expect([for (final e in a.entries) (e.app.name, e.enabled, e.added)], [('A', true, false), ('B', false, false), ('Off', false, false)]);
  });

  test('add, switch off, switch on, remove', () {
    write('etc/autostart/a.desktop', entry('A', 'a'));
    final a = Autostart(apps);
    a.add(apps.byId('mail')!);
    expect(a.entries.last.added, isTrue);
    a.setEnabled(a.entries.last, false);
    expect(a.entries.last.enabled, isFalse);
    a.setEnabled(a.entries.last, true);
    expect(a.entries.last.enabled, isTrue);
    a.remove(a.entries.last);
    expect(a.entries.single.app.name, 'A');

    a.setEnabled(a.entries.single, false);
    expect((a.entries.single.enabled, a.entries.single.added), (false, false));
    a.setEnabled(a.entries.single, true);
    expect(a.entries.single.enabled, isTrue);
    expect(File('${root.path}/etc/autostart/a.desktop').readAsStringSync(), entry('A', 'a'));
  });

  test('starts those that are on', () async {
    write('.config/autostart/on.desktop', entry('On', '/bin/sh -c "echo > ${root.path}/on"'));
    write('.config/autostart/off.desktop', entry('Off', '/bin/sh -c "echo > ${root.path}/off"', 'Hidden=true'));
    write('.config/autostart/broken.desktop', entry('Broken', '/no/such/program'));
    await Autostart(apps).start();
    for (var i = 0; i < 100 && !File('${root.path}/on').existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(File('${root.path}/on').existsSync(), isTrue);
    expect(File('${root.path}/off').existsSync(), isFalse);
  }, testOn: 'linux');
}
