import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_pod/klara_pod.dart';
import 'package:klara_ui/klara_ui.dart';
import 'package:sora/src/search.dart';
import 'package:sora/src/search_panel.dart';
import 'package:sora/src/session/settings_view.dart';

/// No service: only the shell's own apps.
class _NoPods extends ChangeNotifier implements PodService {
  @override
  List<PodApp> get apps => const [];
  @override
  Map<String, PodInstall> get installs => const {};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('rank: the start, the start of a word, inside, all words', () {
    expect(matchRank('report.pdf', 'rep'), 0);
    expect(matchRank('my report.pdf', 'rep'), 1);
    expect(matchRank('prep-report', 'rep'), 1);
    expect(matchRank('prepare', 'rep'), 2);
    expect(matchRank('budget 2026 final', 'final budget'), 2);
    expect(matchRank('budget', 'final budget'), noMatch);
  });

  test('every setting leads to a page there is', () {
    for (final s in searchSettings) {
      expect(s.page == 'account' || settingsPages.containsKey(s.page) || AppletSettings.pages.containsKey(s.page), isTrue, reason: s.page);
    }
  });

  test('reads names from the top, without what is hidden', () async {
    final dir = Directory.systemTemp.createTempSync('klara_search');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final f in ['a/b/Отчет.txt', 'отчет.pdf', '.secret/отчет', 'node_modules/отчет', 'a/x~']) {
      File('${dir.path}/$f').createSync(recursive: true);
    }
    final index = FileIndex(dir.path);
    addTearDown(index.dispose);
    await index.refresh();
    expect([for (final f in index.search('отчет')) f.name], ['отчет.pdf', 'Отчет.txt']);
    expect(index.search('a').first.isDir, isTrue);
    expect(FileIndex.read(dir.path, limit: 2), hasLength(2));
  });

  testWidgets('type, choose with the keys, open', (tester) async {
    final shell = SimulatedShell(
      catalog: const [
        AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true),
        AppEntry(id: 'dark', name: 'Darktable', iconName: 'x'),
      ],
      pinned: const [],
      launchDelay: Duration.zero,
    );
    final names = Completer<List<FoundFile>>();
    final opened = <String>[];
    final search = Search(
      shell: shell,
      pods: _NoPods(),
      files: FileIndex('/home/me', crawl: (_) => names.future),
      onSetting: (p) => opened.add('setting $p'),
      onFile: (f, reveal) => opened.add('${reveal ? 'reveal' : 'open'} ${f.path}'),
    );
    addTearDown(() {
      search.dispose();
      shell.dispose();
    });
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: DefaultTextStyle(style: KlaraTokens.text, child: SearchLayer(search: search)),
      ),
    ));

    Future<void> type(String s) async {
      await tester.pump();
      search.open();
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText), s);
      await tester.pump();
    }

    await type('dark');
    expect(shell.shellTakesKeyboard, isTrue);
    expect(find.text('Darktable'), findsOneWidget);
    expect(find.text('Dark mode'), findsOneWidget);
    expect(find.text('Looking through your files…'), findsOneWidget);
    names.complete([FoundFile('/home/me/Pictures/dark.png', 'dark.png', isDir: false)]);
    await tester.pump();
    await tester.pump();
    expect(find.text('dark.png'), findsOneWidget);
    expect(find.text('~/Pictures'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, ['setting menubar']);
    expect(shell.shellTakesKeyboard, isFalse);
    expect(find.byType(EditableText), findsNothing);

    await type('dark');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // round to the last
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(opened.last, 'reveal /home/me/Pictures/dark.png');

    await type('dark');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 10));
    expect(shell.focusedAppId, 'dark');

    await type('zzz');
    expect(find.text('No Results'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(search.isOpen, isFalse);
  });
}
