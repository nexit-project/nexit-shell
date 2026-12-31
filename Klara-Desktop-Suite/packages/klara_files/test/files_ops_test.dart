import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_files/klara_files.dart';

/// Klara Files operations end to end on a real temporary home folder.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String home;
  late SimulatedShell shell;
  late FilesService fileManager;

  // The system clipboard is not available in tests.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);

  setUp(() {
    root = Directory.systemTemp.createTempSync('klara_files_');
    home = '${root.path}/home';
    for (final d in ['Desktop', 'Documents', 'Downloads']) {
      Directory('$home/$d').createSync(recursive: true);
    }
    File('$home/Documents/report.txt').writeAsStringSync('hello');
    shell = SimulatedShell(catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'folder', persistent: true)], pinned: const [filesAppId]);
    fileManager = FilesService(
      shell: shell,
      files: LocalFileProvider(home: home, environment: {'HOME': home, 'XDG_CONFIG_HOME': '${root.path}/cfg'}),
      ops: FileOps(trashDir: '${root.path}/Trash'),
      apps: DesktopApps(environment: {'HOME': home, 'XDG_DATA_DIRS': '${root.path}/none', 'XDG_CONFIG_HOME': '${root.path}/cfg', 'XDG_DATA_HOME': '${root.path}/none'}),
    );
  });

  tearDown(() {
    fileManager.dispose();
    shell.dispose();
    root.deleteSync(recursive: true);
  });

  bool exists(String p) => FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound;
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

  FileEntry entry(String path) => FileEntry(path: path, name: path.split('/').last, isDir: FileSystemEntity.isDirectorySync(path));

  test('new folder starts renaming; rename and undo', () async {
    final id = fileManager.openFolder('$home/Documents');
    final s = fileManager.stateFor(id);
    await settle();
    await fileManager.newFolder('$home/Documents');
    for (var i = 0; i < 100 && s.renaming == null; i++) {
      await settle();
    }
    expect(exists('$home/Documents/untitled folder'), isTrue);
    expect(s.renaming, '$home/Documents/untitled folder');
    expect(await fileManager.rename(entry('$home/Documents/untitled folder'), 'Work'), isTrue);
    expect(exists('$home/Documents/Work'), isTrue);
    await fileManager.undo();
    expect(exists('$home/Documents/untitled folder'), isTrue);
    await fileManager.redo();
    expect(exists('$home/Documents/Work'), isTrue);
  });

  test('copy / paste keeps both, cut / paste moves', () async {
    fileManager.copyItems([entry('$home/Documents/report.txt')]);
    await fileManager.paste('$home/Documents');
    expect(exists('$home/Documents/report copy.txt'), isTrue);
    fileManager.copyItems([entry('$home/Documents/report copy.txt')], cut: true);
    await fileManager.paste('$home/Desktop');
    expect(exists('$home/Desktop/report copy.txt'), isTrue);
    expect(exists('$home/Documents/report copy.txt'), isFalse);
    await fileManager.undo(); // move back
    expect(exists('$home/Documents/report copy.txt'), isTrue);
  });

  test('drag-drop moves; Trash and undo puts back', () async {
    await fileManager.drop(['$home/Documents/report.txt'], '$home/Downloads');
    expect(exists('$home/Downloads/report.txt'), isTrue);
    await fileManager.moveToTrash([entry('$home/Downloads/report.txt')]);
    expect(exists('${root.path}/Trash/files/report.txt'), isTrue);
    expect(fileManager.trashFull.value, isTrue);
    await fileManager.undo();
    expect(exists('$home/Downloads/report.txt'), isTrue);
    // Dropping on the Trash place trashes.
    await fileManager.drop(['$home/Downloads/report.txt'], fileManager.ops.trashFiles);
    expect(exists('$home/Downloads/report.txt'), isFalse);
    await fileManager.putBack([entry('${root.path}/Trash/files/report.txt')]);
    expect(exists('$home/Downloads/report.txt'), isTrue);
  });

  test('conflicts ask: Replace', () async {
    File('$home/Downloads/report.txt').writeAsStringSync('old');
    final done = fileManager.drop(['$home/Documents/report.txt'], '$home/Downloads', copy: true);
    await settle();
    final d = fileManager.dialog!;
    expect(d.buttons, ['Stop', 'Keep Both', 'Replace']);
    d.answer(2);
    await done;
    expect(File('$home/Downloads/report.txt').readAsStringSync(), 'hello');
    expect(exists('$home/Documents/report.txt'), isTrue); // copy kept the original
  });

  test('empty trash asks first', () async {
    await fileManager.moveToTrash([entry('$home/Documents/report.txt')]);
    final done = fileManager.emptyTrash();
    await settle();
    fileManager.dialog!.answer(1);
    await done;
    expect(fileManager.ops.trashIsEmpty(), isTrue);
  });

  test('context menu adapts to Trash and selection', () {
    final items = fileManager.contextMenu([entry('$home/Documents/report.txt')], '$home/Documents');
    final ids = [for (final i in items) if (i is MenuAction) i.id];
    expect(ids, containsAll(['open', 'move_to_trash', 'rename', 'duplicate', 'copy', 'properties']));
    final bg = [for (final i in fileManager.contextMenu(const [], '$home/Documents')) if (i is MenuAction) i.id];
    expect(bg, containsAll(['new_folder', 'paste', 'properties']));
    final trash = [for (final i in fileManager.contextMenu(const [], fileManager.ops.trashFiles)) if (i is MenuAction) i.id];
    expect(trash, contains('empty_trash'));
  });

  test('search finds items below the folder', () async {
    Directory('$home/Documents/deep/er').createSync(recursive: true);
    File('$home/Documents/deep/er/Report-final.md').writeAsStringSync('x');
    final s = fileManager.stateFor(fileManager.openFolder('$home/Documents'));
    s.search('report');
    for (var i = 0; i < 500 && s.searching; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(s.entries.map((e) => e.name).toSet(), {'report.txt', 'Report-final.md'});
    s.search('');
    expect(s.isSearching, isFalse);
  });
}
