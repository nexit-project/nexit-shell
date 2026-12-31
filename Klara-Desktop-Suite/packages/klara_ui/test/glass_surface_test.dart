import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_ui/klara_ui.dart';

/// Glass over a wallpaper that is red on the left and blue on the right.
Widget _desk({Widget? over, bool glass = true}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(fit: StackFit.expand, children: [
        const GlassBackdrop(
          child: Row(children: [
            Expanded(child: ColoredBox(color: Color(0xFFFF0000), child: SizedBox.expand())),
            Expanded(child: ColoredBox(color: Color(0xFF0000FF), child: SizedBox.expand())),
          ]),
        ),
        if (over != null) over,
        if (glass)
          const Positioned(
            left: 500,
            top: 100,
            width: 200,
            height: 100,
            child: GlassSurface(elevation: 0, child: SizedBox.expand()),
          ),
      ]),
    );

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
  }

  testWidgets('over the bare wallpaper glass blurs nothing', (tester) async {
    await tester.runAsync(GlassSurface.warmUp);
    await tester.pumpWidget(_desk());
    await settle(tester);
    expect(GlassBackdrop.picture.value?.rect, const Rect.fromLTWH(0, 0, 800, 600));
    expect(GlassArea.onScreen(), isEmpty);

    // It shows its own part of the wallpaper: blue under a light tint.
    final image = await tester.runAsync(() => captureImage(tester.element(find.byType(Stack).first)));
    final data = (await tester.runAsync(() => image!.toByteData()))!;
    int at(int x, int y, int c) => data.getUint8(((y * image!.width + x) * image.width ~/ 800) * 4 + c);
    expect(at(600, 150, 2), greaterThan(230));
    expect(at(600, 150, 0), inInclusiveRange(30, 130));
    image!.dispose();

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(GlassBackdrop.picture.value, isNull);
  });

  testWidgets('over a window it blurs, and stops when the window is gone', (tester) async {
    await tester.runAsync(GlassSurface.warmUp);
    Widget window(double left) => Positioned(left: left, top: 80, width: 60, height: 60, child: const GlassCover(child: ColoredBox(color: Color(0xFF00FF00))));
    await tester.pumpWidget(_desk(over: window(520)));
    await settle(tester);
    expect(GlassArea.onScreen(), hasLength(1));
    await tester.pumpWidget(_desk(over: window(100)));
    await settle(tester);
    expect(GlassArea.onScreen(), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
