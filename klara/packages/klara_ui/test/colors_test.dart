import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_ui/klara_ui.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('texts can be read on a sheet, ${dark ? 'dark' : 'light'}', (t) async {
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: GlassSettings(
          data: GlassSettingsData(dark: dark),
          child: Center(
            child: KlaraSheet(solid: true, title: 'Title', message: 'Message', buttons: [KlaraButton('OK', onTap: () {})]),
          ),
        ),
      ));
      await t.pumpAndSettle();
      final sheet = KlaraColors(dark: dark).sheet;
      for (final s in ['Title', 'Message']) {
        final on = Color.alphaBlend(t.widget<Text>(find.text(s)).style!.color!, sheet).computeLuminance(), under = sheet.computeLuminance();
        final contrast = (on > under ? on + 0.05 : under + 0.05) / (on > under ? under + 0.05 : on + 0.05);
        expect(contrast, greaterThan(4.5), reason: s);
      }
    });
  }
}
