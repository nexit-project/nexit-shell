import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_files/klara_files.dart';

void main() {
  test('preferences are remembered; a damaged file means the defaults', () {
    final dir = Directory.systemTemp.createTempSync('klara_files_prefs_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/klara/files.json');
    FilesPrefs(file).set(view: FilesViewMode.columns, sort: FileSort.size, showHidden: true);
    final again = FilesPrefs(file);
    expect((again.view, again.sort, again.showHidden), (FilesViewMode.columns, FileSort.size, true));
    file.writeAsStringSync('{broken');
    final fresh = FilesPrefs(file);
    expect((fresh.view, fresh.sort, fresh.showHidden), (FilesViewMode.icons, FileSort.name, false));
  });
}
