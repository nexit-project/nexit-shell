import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// A copy of one screen (`screenshot.h` in the compositor).
class ScreenPicture {
  ScreenPicture(this.rect, this.width, this.height, this.bgra);

  /// Where it is on the desktop, in logical pixels.
  final ui.Rect rect;
  final int width;
  final int height;
  final Uint8List bgra;

  static ScreenPicture? read(ByteData? d) {
    const head = 24;
    if (d == null || d.lengthInBytes < head) return null;
    final h = [for (var i = 0; i < 6; i++) d.getInt32(i * 4, Endian.host)];
    final w = h[4], height = h[5];
    if (w <= 0 || height <= 0 || d.lengthInBytes != head + w * height * 4) return null;
    return ScreenPicture(
      ui.Rect.fromLTWH(h[0].toDouble(), h[1].toDouble(), h[2].toDouble(), h[3].toDouble()),
      w,
      height,
      Uint8List.sublistView(d, head),
    );
  }

  Future<ui.Image> image() {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(bgra, width, height, ui.PixelFormat.bgra8888, c.complete);
    return c.future;
  }
}
