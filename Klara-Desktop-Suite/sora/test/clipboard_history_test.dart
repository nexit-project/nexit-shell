import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';
import 'package:sora/src/clipboard_history.dart';

void main() {
  late Directory dir;
  late SimulatedShell shell;
  late ClipboardHistory history;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('klara_clip');
    file = File('${dir.path}/clipboard.json');
    shell = SimulatedShell(
      catalog: const [
        AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true),
        AppEntry(id: 'editor', name: 'Editor', iconName: 'x'),
      ],
      pinned: const [],
    );
    history = ClipboardHistory(shell: shell, file: file);
  });
  tearDown(() {
    history.dispose();
    shell.dispose();
    dir.deleteSync(recursive: true);
  });

  test('latest first, each once, not without end', () {
    for (final t in ['a', 'b', 'a', '  \n']) {
      history.add(t);
    }
    expect(history.items, const [CopiedText('a'), CopiedText('b')]);
    for (var i = 0; i < 80; i++) {
      history.add('$i');
    }
    expect(history.items, hasLength(ClipboardHistory.max));
    expect(history.items.first, const CopiedText('79'));
  });

  test('pictures: each once, not too many bytes, copied again as a file', () async {
    final seen = <List<int>>[];
    String? at;
    final h = ClipboardHistory(
      shell: shell,
      file: file,
      temporary: dir,
      copyPicture: (path) async {
        at = path;
        seen.add(File(path).readAsBytesSync());
        return true;
      },
    );
    addTearDown(h.dispose);
    Uint8List picture(int first, [int size = 4]) => Uint8List(size)..[0] = first;
    h
      ..addPicture(picture(1))
      ..add('text')
      ..addPicture(picture(2))
      ..addPicture(picture(1));
    expect(h.items, [CopiedPicture(picture(1)), CopiedPicture(picture(2)), const CopiedText('text')]);
    await h.choose(h.items[1]);
    expect(seen, [picture(2)]);
    expect(File(at!).existsSync(), isFalse);
    h
      ..addPicture(picture(3, ClipboardHistory.maxPictures - 4))
      ..addPicture(picture(4, ClipboardHistory.maxPictures + 1));
    expect(h.items, hasLength(3)); // the new one, the latest small one, the text
    expect(h.items[1], CopiedPicture(picture(1)));
  });

  test('off forgets everything and stays off', () {
    history
      ..add('secret')
      ..remember = false
      ..add('more');
    expect(history.items, isEmpty);
    final again = ClipboardHistory(shell: shell, file: file);
    expect(again.remember, isFalse);
    expect(file.readAsStringSync(), isNot(contains('secret')));
    again.dispose();
  });

  testWidgets('find one, Return copies and pastes it', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
      return null;
    });
    final pasted = <String>[];
    shell.registerMenuHandler('editor', (action) {
      pasted.add('$action $copied');
      return true;
    });
    shell.openWindow('editor');
    history
      ..add('first line\nsecond line')
      ..add('other');
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: DefaultTextStyle(style: KlaraTokens.text, child: ClipboardLayer(history: history)),
      ),
    ));
    history.open();
    await tester.pump();
    await tester.pump();
    expect(shell.shellTakesKeyboard, isTrue);
    expect(find.text('first line second line'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'SECOND');
    await tester.pump();
    expect(find.text('other'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(history.isOpen, isFalse);
    expect(shell.shellTakesKeyboard, isFalse);
    expect(pasted, ['paste first line\nsecond line']);

    // In Klara Files paste is about files.
    shell.focusDesktop();
    history.open();
    await tester.pump();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(copied, 'other');
    expect(pasted, hasLength(1));
  });
}
