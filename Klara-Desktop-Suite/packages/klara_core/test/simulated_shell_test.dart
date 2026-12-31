import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';

void main() {
  const screen = Size(1600, 1000);
  const work = Rect.fromLTRB(0, 30, 1600, 910);

  SimulatedShell make() {
    final s = SimulatedShell(
      catalog: const [AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true)],
      pinned: const [filesAppId],
    )..setScreen(screen, work);
    addTearDown(s.dispose);
    return s;
  }

  test('zoom fills the work area and restores the previous rect', () {
    final s = make();
    final w = s.windows.single;
    final before = w.rect;
    s.toggleZoom(w.id);
    expect(s.windows.single.rect, work);
    expect(s.windows.single.zoomed, isTrue);
    s.toggleZoom(w.id);
    expect(s.windows.single.rect, before);
    expect(s.windows.single.zoomed, isFalse);
    expect(s.windows.single.restoreRect, isNull);
  });

  test('fullscreen covers the screen and is reported as fullscreenWindow', () {
    final s = make();
    final w = s.windows.single;
    final before = w.rect;
    s.toggleFullscreen(w.id);
    expect(s.windows.single.rect, Offset.zero & screen);
    expect(s.fullscreenWindow?.id, w.id);
    s.toggleFullscreen(w.id);
    expect(s.windows.single.rect, before);
    expect(s.fullscreenWindow, isNull);
  });

  test('fullscreen from zoom returns to the un-zoomed rect', () {
    final s = make();
    final w = s.windows.single;
    final before = w.rect;
    s.toggleZoom(w.id);
    s.toggleFullscreen(w.id);
    s.toggleFullscreen(w.id);
    expect(s.windows.single.rect, before);
    expect(s.windows.single.zoomed, isFalse);
  });

  test('moving or resizing a zoomed window un-zooms it', () {
    final s = make();
    final id = s.windows.single.id;
    s.toggleZoom(id);
    s.moveWindow(id, const Offset(10, 10));
    expect(s.windows.single.zoomed, isFalse);
    s.toggleZoom(id);
    s.resizeWindow(id, const Rect.fromLTWH(100, 100, 500, 400));
    expect(s.windows.single.zoomed, isFalse);
    expect(s.windows.single.rect, const Rect.fromLTWH(100, 100, 500, 400));
  });

  test('a window cannot be dragged under the Pane', () {
    final s = make();
    final id = s.windows.single.id;
    s.moveWindow(id, const Offset(0, -2000));
    expect(s.windows.single.rect.top, work.top);
  });

  test('changing the screen refits zoomed windows', () {
    final s = make();
    final id = s.windows.single.id;
    s.toggleZoom(id);
    const work2 = Rect.fromLTRB(0, 30, 1200, 700);
    s.setScreen(const Size(1200, 800), work2);
    expect(s.windows.single.rect, work2);
  });

  test('Super and the arrows: halves, corners, all, and back', () {
    final s = make();
    final id = s.windows.single.id, before = s.windows.single.rect;
    ShellWindow go(AxisDirection d) {
      s.snapTowards(id, d);
      return s.windows.single;
    }

    expect(go(AxisDirection.left).rect, const Rect.fromLTRB(0, 30, 800, 910));
    expect(go(AxisDirection.right).rect, const Rect.fromLTRB(800, 30, 1600, 910));
    expect(go(AxisDirection.down).rect, const Rect.fromLTRB(800, 470, 1600, 910));
    expect(go(AxisDirection.up).snap, SnapZone.right);
    expect(go(AxisDirection.up).snap, SnapZone.topRight);
    expect(go(AxisDirection.up).zoomed, isTrue);
    expect(s.windows.single.snap, isNull);
    expect(go(AxisDirection.down).rect, before);
    go(AxisDirection.left);
    final back = go(AxisDirection.left);
    expect((back.rect, back.snap, back.restoreRect), (before, null, null));
  });

  test('a snapped window follows the work area; fullscreen returns to its former rect', () {
    final s = make();
    final id = s.windows.single.id, before = s.windows.single.rect;
    s.snapWindow(id, SnapZone.right);
    s.setScreen(const Size(1200, 800), const Rect.fromLTRB(0, 30, 1200, 700));
    expect(s.windows.single.rect, const Rect.fromLTRB(600, 30, 1200, 700));
    s.toggleFullscreen(id);
    s.toggleFullscreen(id);
    expect(s.windows.single.rect, before);
    expect(s.windows.single.snap, isNull);
  });

  test('a window dragged to the top edge fills the screen, elsewhere it stays', () {
    final s = make();
    final id = s.windows.single.id, before = s.windows.single.rect;
    s.dragWindow(id, const Offset(5, 5), const Offset(700, 400));
    expect(s.snapPreview, isNull);
    s.endDrag(id);
    expect(s.windows.single.rect, before.shift(const Offset(5, 5)));
    s.dragWindow(id, const Offset(0, -500), const Offset(700, 1));
    expect(s.snapPreview?.rect, work);
    s.endDrag(id, cancelled: true);
    expect(s.windows.single.zoomed, isFalse);
    s.dragWindow(id, Offset.zero, const Offset(700, 1));
    s.endDrag(id);
    expect(s.windows.single.zoomed, isTrue);
    expect(s.snapPreview, isNull);
  });

  test('a part of the screen that is too small for the window: it stays in the corner', () {
    const area = Rect.fromLTRB(0, 30, 1000, 730);
    expect(SnapZone.bottomRight.within(area, const SizeLimits(min: Size(600, 400))), const Rect.fromLTRB(400, 330, 1000, 730));
  });
}
