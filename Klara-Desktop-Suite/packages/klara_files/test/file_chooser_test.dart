import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_files/klara_files.dart';
import 'package:klara_ui/klara_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String docs;
  late SimulatedShell shell;
  late FilesService fileManager;
  late FileChooser chooser;

  setUp(() {
    root = Directory.systemTemp.createTempSync('klara_chooser_');
    final home = '${root.path}/home';
    docs = '$home/Documents';
    Directory('$docs/Work').createSync(recursive: true);
    for (final f in ['a.png', 'B.JPG', 'notes.txt', '.secret']) {
      File('$docs/$f').writeAsStringSync('x');
    }
    shell = SimulatedShell(catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'folder', persistent: true)], pinned: const [filesAppId]);
    fileManager = FilesService(
      shell: shell,
      files: LocalFileProvider(home: home, environment: {'HOME': home, 'XDG_CONFIG_HOME': '${root.path}/cfg'}),
      ops: FileOps(trashDir: '${root.path}/Trash'),
      apps: DesktopApps(environment: {'HOME': home, 'XDG_DATA_DIRS': '${root.path}/none', 'XDG_CONFIG_HOME': '${root.path}/cfg', 'XDG_DATA_HOME': '${root.path}/none'}),
    );
    chooser = FileChooser(fileManager);
  });
  tearDown(() {
    chooser.dispose();
    fileManager.dispose();
    shell.dispose();
    root.deleteSync(recursive: true);
  });

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 400 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(ok(), isTrue);
  }

  List<String> names(ChooserSession s) => [for (final e in s.state.entries) e.name];
  FileEntry entry(ChooserSession s, String name) => s.state.entries.firstWhere((e) => e.name == name);

  test('patterns', () {
    bool m(String glob, String name) => FileFilter('', globs: [glob]).matches(name, (_) => false);
    expect(m('*.png', 'X.PNG'), isTrue);
    expect(m('*.png', 'xpng'), isFalse);
    expect(m('*.[jJ][pP]g', 'a.jpg'), isTrue);
    expect(m('?.tx[!a]', 'a.txt'), isTrue);
    expect(m('a[', 'a['), isTrue);
    expect(m('*', '.x'), isTrue);
  });

  test('a filter hides files, not folders; one or many', () async {
    final r = chooser.choose(ChooserRequest(
      kind: ChooserKind.openFile,
      folder: docs,
      filters: [FileFilter('Images', globs: const ['*.png', '*.jpg']), FileFilter('All', globs: const ['*'])],
    ));
    final s = chooser.current!;
    expect(shell.shellTakesKeyboard, isTrue);
    await until(() => s.state.entries.length == 3);
    expect(names(s), containsAll(['Work', 'a.png', 'B.JPG']));
    s.setFilter(1);
    await until(() => s.state.entries.length == 4);
    s.pick(entry(s, 'a.png'));
    s.pick(entry(s, 'notes.txt'), toggle: true); // only one is wanted
    await s.accept();
    final got = (await r)!;
    expect(got.paths, ['$docs/notes.txt']);
    expect(got.filter, 1);
    expect(shell.shellTakesKeyboard, isFalse);
  });

  test('a folder: the one shown, or the selected one', () async {
    var r = chooser.choose(ChooserRequest(kind: ChooserKind.openFolder, folder: docs));
    var s = chooser.current!;
    await until(() => s.state.entries.isNotEmpty);
    expect(names(s), ['Work']);
    await s.accept();
    expect((await r)!.paths, [docs]);
    r = chooser.choose(ChooserRequest(kind: ChooserKind.openFolder, folder: docs));
    s = chooser.current!;
    await until(() => s.state.entries.isNotEmpty);
    s.pick(entry(s, 'Work'));
    await s.accept();
    expect((await r)!.paths, ['$docs/Work']);
  });

  test('save asks before it replaces, and refuses a path as a name', () async {
    final r = chooser.choose(ChooserRequest(kind: ChooserKind.saveFile, folder: docs, name: 'notes.txt'));
    final s = chooser.current!;
    var done = s.accept();
    await until(() => fileManager.dialog != null);
    fileManager.dialog!.answer(0);
    await done;
    expect(chooser.current, s);
    s.name.text = '../x';
    done = s.accept();
    await until(() => fileManager.dialog != null);
    fileManager.dialog!.answer(0);
    await done;
    s.name.text = 'notes.txt';
    done = s.accept();
    await until(() => fileManager.dialog != null);
    fileManager.dialog!.answer(1);
    await done;
    expect((await r)!.paths, ['$docs/notes.txt']);
  });

  test('many files into one folder keep apart', () async {
    final r = chooser.choose(ChooserRequest(kind: ChooserKind.saveFiles, folder: docs, names: const ['notes.txt', 'new.txt', 'new.txt']));
    await chooser.current!.accept();
    expect((await r)!.paths, ['$docs/notes 2.txt', '$docs/new.txt', '$docs/new 2.txt']);
  });

  test('questions wait for each other; one is taken back', () async {
    final first = chooser.choose(const ChooserRequest(kind: ChooserKind.openFile, title: 'one'), cancelled: Future<void>.delayed(const Duration(milliseconds: 20)));
    final second = chooser.choose(const ChooserRequest(kind: ChooserKind.openFile, title: 'two'));
    expect(chooser.current!.title, 'one');
    expect(await first, isNull);
    expect(chooser.current!.title, 'two');
    chooser.current!.cancel();
    expect(await second, isNull);
    expect(chooser.current, isNull);
  });

  testWidgets('keyboard: type a name, Return saves; Esc cancels', (t) async {
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: DefaultTextStyle(
          style: KlaraTokens.text,
          child: Overlay(initialEntries: [OverlayEntry(builder: (_) => FileChooserLayer(chooser: chooser, appName: (_) => 'Editor'))]),
        ),
      ),
    ));
    ChooserResult? got;
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.runAsync(() async {
      chooser.choose(ChooserRequest(kind: ChooserKind.saveFile, folder: docs, name: 'draft.txt')).then((r) => got = r);
    });
    await settle();
    expect(find.text('Save — Editor'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    await t.enterText(find.byType(EditableText).first, 'final.txt');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle();
    expect(got!.paths, ['$docs/final.txt']);
    expect(find.text('Save — Editor'), findsNothing);

    var ended = false;
    await t.runAsync(() async {
      chooser.choose(ChooserRequest(kind: ChooserKind.openFile, folder: docs, multiple: true)).then((_) => ended = true);
    });
    await settle();
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    await t.sendKeyEvent(LogicalKeyboardKey.enter); // into Work, which is empty
    await settle();
    expect(chooser.current!.folder, '$docs/Work');
    expect(find.text('This folder is empty'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle();
    expect(ended, isTrue);
  });
}
