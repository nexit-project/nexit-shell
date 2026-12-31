import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_files/klara_files.dart';
import 'package:klara_pod/klara_pod.dart';
import 'package:klara_pod/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String home;
  late FakeServices appd;
  late PodService pods;
  late SimulatedShell shell;
  late FilesService fileManager;
  Map<String, Object?> app(String path) => {'package_id': 'paint', 'name': 'Paint', 'file_path': path, 'mime_types': ['text/plain']};

  setUp(() async {
    root = Directory.systemTemp.createTempSync('klara_install_');
    home = '${root.path}/home';
    for (final d in ['Desktop', 'Downloads', 'Applications']) {
      Directory('$home/$d').createSync(recursive: true);
    }
    File('$home/Downloads/Paint.AppImage').writeAsStringSync('x');
    File('$home/Downloads/a.txt').writeAsStringSync('x');
    appd = await FakeServices.start();
    pods = PodService(connect: appd.connect);
    await eventually(() => pods.available);
    shell = SimulatedShell(catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'f', persistent: true)], pinned: const []);
    final env = {'HOME': home, 'XDG_CONFIG_HOME': '${root.path}/cfg', 'XDG_DATA_DIRS': '${root.path}/none', 'XDG_DATA_HOME': '${root.path}/none'};
    fileManager = FilesService(
      shell: shell,
      files: LocalFileProvider(home: home, environment: env)
        ..appInfo = (p) => switch (pods.appAt(p)) { final a? => (name: a.name, icon: a.iconPath), null => null },
      ops: FileOps(trashDir: '${root.path}/Trash'),
      apps: DesktopApps(environment: env),
      pods: pods,
    );
  });
  tearDown(() async {
    fileManager.dispose();
    shell.dispose();
    pods.dispose();
    await appd.close();
    root.deleteSync(recursive: true);
  });

  FileEntry entry(String p) => FileEntry(path: p, name: p.split('/').last, isDir: false);
  final replies = <bool>[];

  test('opening an AppImage offers to install it; replacing asks', () async {
    replies.clear();
    final installed = '$home/Applications/Paint.AppImage';
    appd.onRequest = (topic, p) {
      replies.add(p['replace'] == true);
      if (p['replace'] != true) {
        throw const BusException('already_installed', 'there', {'name': 'Paint', 'installed_version': '1', 'new_version': '2'});
      }
      File(installed).writeAsStringSync('x');
      appd.emit('AppRegistered', [app(installed)]);
      return app(installed);
    };
    final opening = fileManager.openEntry(entry('$home/Downloads/Paint.AppImage'));
    await eventually(() => fileManager.dialog != null);
    expect(shell.shellTakesKeyboard, isTrue);
    expect(fileManager.dialog!.buttons.last, 'Install');
    fileManager.dialog!.answer(1);
    await eventually(() => fileManager.dialog?.buttons.last == 'Replace');
    expect(fileManager.dialog!.message, contains('version 1 with version 2'));
    fileManager.dialog!.answer(1);
    await opening;
    expect(replies, [false, true]);
    expect(shell.shellTakesKeyboard, isFalse);
    // Applications opens with the app's own name, and opening it launches it.
    final w = shell.topWindowOf(filesAppId)!;
    final s = fileManager.stateFor(w.id);
    expect(s.path, '$home/Applications');
    await eventually(() => s.entries.any((e) => e.displayName == 'Paint'));
    appd.onRequest = (_, _) => const <String, Object?>{};
    await fileManager.openEntry(entry(installed));
    expect(appd.requests.last.$1, 'Launch');
    // It opens its file types, too.
    await fileManager.openEntry(entry('$home/Downloads/a.txt'));
    expect(appd.requests.last.$2['uri'], 'file://$home/Downloads/a.txt');
    expect(fileManager.contextMenu([entry(installed)], '$home/Applications').whereType<MenuAction>().map((a) => a.id), contains('uninstall'));
  });

  test('dropping on Applications installs AppImages and moves the rest', () async {
    appd.onRequest = (_, _) => app('$home/Applications/Paint.AppImage');
    await fileManager.drop(['$home/Downloads/Paint.AppImage', '$home/Downloads/a.txt'], '$home/Applications');
    expect(appd.requests.single.$1, 'Install');
    expect(File('$home/Downloads/Paint.AppImage').existsSync(), isTrue, reason: 'like from a .dmg, the source stays');
    expect(File('$home/Applications/a.txt').existsSync(), isTrue);
  });

  test('a failed start is shown', () async {
    appd.emit('LaunchFailed', [{'package_id': 'paint', 'reason': 'exited', 'detail': 'missing libfoo'}]);
    await eventually(() => fileManager.dialog != null);
    expect(fileManager.dialog!.message, 'missing libfoo');
    fileManager.dialog!.answer(0);
    await Future<void>.delayed(Duration.zero);
  });
}
