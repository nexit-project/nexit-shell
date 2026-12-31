import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';

void main() {
  test('all parts of Klara have the same version', () {
    final root = Directory('../..');
    String? versionIn(String path, String pattern) => RegExp(pattern, multiLine: true).firstMatch(File('${root.path}/$path').readAsStringSync())?[1];
    final packages = [
      'sora',
      for (final d in Directory('${root.path}/packages').listSync().whereType<Directory>())
        if (File('${d.path}/pubspec.yaml').existsSync()) 'packages/${d.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}',
    ];
    expect(packages.length, greaterThan(5));
    expect(
      {
        for (final p in packages) p: versionIn('$p/pubspec.yaml', r'^version: (\S+)'),
        'klara': versionIn('klara/meson.build', r"^  version: '([^']+)'"),
        'README.md': versionIn('README.md', r'^Версия (\S+)\. Автор'),
      }.entries.where((e) => e.value != KlaraInfo.version),
      isEmpty,
    );
  });
}
