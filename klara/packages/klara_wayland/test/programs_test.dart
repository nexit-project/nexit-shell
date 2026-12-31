import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_wayland/klara_wayland.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;
  late DesktopApps apps;
  late WaylandShell shell;

  Future<void> map(int id, String appId) => messenger.handlePlatformMessage('klara/shell',
      const JSONMethodCodec().encodeMethodCall(MethodCall('map', {'id': id, 'appId': appId, 'title': 'T', 'width': 300, 'height': 200, 'pid': 0})), (_) {});
  File file(String id) => File('${root.path}/applications/$id.desktop');
  void put(String id, String more) => file(id).writeAsStringSync('[Desktop Entry]\nName=The $id\nIcon=i-$id\n$more\n');
  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 400 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ok(), isTrue);
  }

  setUp(() {
    messenger.setMockMethodCallHandler(const MethodChannel('klara/shell', JSONMethodCodec()), (_) async => null);
    root = Directory.systemTemp.createTempSync('klara_programs_');
    Directory('${root.path}/applications').createSync();
    put('web', 'Exec=/opt/web %U\nStartupWMClass=Navigator\nGenericName=Browser');
    put('top', 'Exec=top\nTerminal=true');
    put('helper', 'Exec=helper\nNoDisplay=true');
    put('files', 'Exec=evil');
    apps = DesktopApps(environment: {'HOME': root.path, 'XDG_DATA_HOME': root.path, 'XDG_DATA_DIRS': '${root.path}/none', 'XDG_CONFIG_HOME': '${root.path}/cfg'});
    shell = WaylandShell(
      catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'f', persistent: true)],
      pinned: const [filesAppId, 'later', 'web'],
      programs: apps,
      terminal: const ['skal', '-e'],
    );
  });
  tearDown(() {
    shell.dispose();
    root.deleteSync(recursive: true);
  });

  test('programs join the catalog; the shell keeps its own ids', () {
    expect(shell.catalog.map((a) => a.id).toSet(), {filesAppId, 'web', 'top'});
    expect(shell.appById(filesAppId)!.name, 'Klara Files');
    expect(shell.appById('web')!.exec, ['/opt/web']);
    expect(shell.appById('web')!.keywords, contains('Browser'));
    expect(shell.appById('top')!.exec, ['skal', '-e', 'top']);
  });

  test('a window belongs to its program', () async {
    await map(1, 'navigator');
    expect(shell.windows.last.appId, 'web');
    await map(2, 'helper');
    expect(shell.appById('helper')!.name, 'The helper');
    // A client cannot pass for Klara Files.
    await map(3, filesAppId);
    expect(shell.windows.last.appId, 'client.3');
  });

  test('installing and removing while running', () async {
    put('later', 'Exec=later');
    await until(() => shell.appById('later') != null);
    expect(shell.pinnedAppIds, [filesAppId, 'later', 'web']);
    file('web').deleteSync();
    await until(() => shell.appById('web') == null);
    expect(shell.pinnedAppIds, [filesAppId, 'later']);
  });

  test('moving in the Dock passes over apps that are not there', () {
    shell.setPinned('top', true); // fileManager, (later), web, top
    shell.movePinned('top', 1);
    expect(shell.pinnedAppIds, [filesAppId, 'top', 'later', 'web']);
  });
}
