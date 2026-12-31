import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_ui/klara_ui.dart';

void main() {
  test('an icon Flutter cannot read does not become an empty picture', () {
    final dir = Directory.systemTemp.createTempSync('klara_icons_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = File('${dir.path}/no-such-app.png')..writeAsBytesSync([0]);
    final xpm = File('${dir.path}/no-such-app.xpm')..writeAsBytesSync([0]);
    final look = IconLookup.instance;
    expect(look.resolve(png.path, 'a'), isA<IconFile>().having((f) => f.path, 'path', png.path));
    expect(look.resolve(xpm.path, 'a'), isNull);
    expect(look.resolve('${dir.path}/gone.png', 'a'), isNull);
  });
}
