import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';
import 'package:klara_wayland/klara_wayland.dart';

import 'sim_window.dart';

/// Everything on the screens at one moment.
class Shot {
  Shot(this.image, this.area, this.windows);

  final ui.Image image;

  /// What [image] shows, in logical pixels.
  final Rect area;

  /// Windows on it, top first.
  final List<Rect> windows;

  double get scale => image.width / area.width;

  static Future<Shot> of(List<ScreenPicture> pictures, List<Rect> windows) async {
    final area = pictures.map((p) => p.rect).reduce((a, b) => a.expandToInclude(b));
    final scale = pictures.map((p) => p.width / p.rect.width).reduce(math.max);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final p in pictures) {
      final i = await p.image();
      final to = p.rect.shift(-area.topLeft);
      // Pixel for pixel where the scale is the same.
      paintImageRect(canvas, i, Rect.fromLTRB(to.left * scale, to.top * scale, to.right * scale, to.bottom * scale));
      i.dispose();
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage((area.width * scale).round(), (area.height * scale).round());
    picture.dispose();
    return Shot(image, area, windows);
  }

  static void paintImageRect(Canvas canvas, ui.Image i, Rect to) =>
      canvas.drawImageRect(i, Offset.zero & Size(i.width.toDouble(), i.height.toDouble()), to, Paint()..filterQuality = FilterQuality.medium);

  /// The part of it at [r] as a PNG file; [radius] rounds the corners.
  Future<Uint8List> png(Rect r, {double radius = 0}) async {
    final s = scale;
    final at = r.intersect(area).shift(-area.topLeft);
    final from = Rect.fromLTRB((at.left * s).roundToDouble(), (at.top * s).roundToDouble(), (at.right * s).roundToDouble(), (at.bottom * s).roundToDouble());
    final to = Offset.zero & from.size;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (radius > 0) canvas.clipRRect(RRect.fromRectAndRadius(to, Radius.circular(radius * s)));
    canvas.drawImageRect(image, from, to, Paint());
    final picture = recorder.endRecording();
    final part = await picture.toImage(math.max(1, to.width.round()), math.max(1, to.height.round()));
    picture.dispose();
    final data = await part.toByteData(format: ui.ImageByteFormat.png);
    part.dispose();
    return data!.buffer.asUint8List();
  }
}

/// Takes pictures of the screens, puts them in a folder and on the clipboard.
class Screenshots extends ChangeNotifier {
  Screenshots({required this.shell, required this.capture, required this.folder, required this.copy, required this.onSaved, required this.onError});

  final ShellController shell;

  /// Null when it cannot be done.
  final Future<List<ScreenPicture>?> Function() capture;
  final String Function() folder;
  final Future<void> Function(String path) copy;
  final void Function(String path) onSaved;
  final void Function(String message) onError;

  Shot? _choosing;
  bool _busy = false;

  /// What the person picks a part of just now.
  Shot? get choosing => _choosing;

  Future<Shot?> _shot() async {
    if (_busy || _choosing != null) return null;
    _busy = true;
    try {
      final pictures = await capture();
      if (pictures == null) return null;
      return await Shot.of(pictures, [for (final w in shell.workspaceWindows.reversed) if (!w.minimized) w.rect]);
    } finally {
      _busy = false;
    }
  }

  Future<void> everything() async {
    final s = await _shot();
    if (s != null) await _save(s, s.area);
  }

  Future<void> window() async {
    final w = shell.focusedWindow;
    final s = await _shot();
    if (s != null) await _save(s, w?.rect ?? s.area, radius: w == null || w.fullscreen || w.zoomed ? 0 : SimWindow.radius);
  }

  /// Shows the picture to pick a part of.
  Future<void> choose() async {
    final s = await _shot();
    if (s == null) return;
    _choosing = s;
    shell.setModal(this, true);
    notifyListeners();
  }

  void cancel() => _end()?.image.dispose();

  Shot? _end() {
    final s = _choosing;
    _choosing = null;
    shell.setModal(this, false);
    notifyListeners();
    return s;
  }

  /// [r] null = everything.
  Future<void> pick(Rect? r) async {
    final s = _end();
    if (s == null) return;
    final window = r != null && s.windows.contains(r) && !shell.screens.any((x) => x.rect == r);
    await _save(s, r ?? s.area, radius: window ? SimWindow.radius : 0);
  }

  Future<void> _save(Shot s, Rect r, {double radius = 0}) async {
    try {
      final bytes = await s.png(r, radius: radius);
      final file = _free(DateTime.now());
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      await copy(file.path);
      onSaved(file.path);
    } on FileSystemException catch (e) {
      onError(e.osError?.message ?? e.message);
    } finally {
      s.image.dispose();
    }
  }

  File _free(DateTime t) {
    String two(int v) => '$v'.padLeft(2, '0');
    final name = 'Screenshot ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}-${two(t.minute)}-${two(t.second)}';
    var f = File('${folder()}/$name.png');
    for (var n = 2; f.existsSync(); n++) {
      f = File('${folder()}/$name ($n).png');
    }
    return f;
  }

  @override
  void dispose() {
    _choosing?.image.dispose();
    super.dispose();
  }
}

/// The picture over all screens while a part of it is picked.
class ScreenshotLayer extends StatelessWidget {
  const ScreenshotLayer({super.key, required this.screenshots});

  final Screenshots screenshots;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: screenshots,
        builder: (context, _) => switch (screenshots.choosing) {
          null => const SizedBox.shrink(),
          final s => _Chooser(key: ObjectKey(s), shot: s, screenshots: screenshots),
        },
      );
}

class _Chooser extends StatefulWidget {
  const _Chooser({super.key, required this.shot, required this.screenshots});

  final Shot shot;
  final Screenshots screenshots;

  @override
  State<_Chooser> createState() => _ChooserState();
}

class _ChooserState extends State<_Chooser> {
  Offset? _from;
  Offset _at = const Offset(-1, -1);

  bool get _dragged => _from != null && (_at - _from!).distance > 6;
  Rect? get _window => widget.shot.windows.where((w) => w.contains(_at)).firstOrNull;
  Rect? get _marked => _dragged ? Rect.fromPoints(_from!, _at) : _window;

  void _up() {
    final r = _marked;
    if (r != null && r.width >= 4 && r.height >= 4) {
      widget.screenshots.pick(r);
    } else {
      setState(() => _from = null);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyDownEvent) {
      if (e.logicalKey == LogicalKeyboardKey.escape) widget.screenshots.cancel();
      if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) widget.screenshots.pick(null);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: SystemMouseCursors.precise,
          onHover: (e) => setState(() => _at = e.localPosition),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (e.buttons != kPrimaryButton) return widget.screenshots.cancel();
              setState(() => _from = _at = e.localPosition);
            },
            onPointerMove: (e) => setState(() => _at = e.localPosition),
            onPointerUp: (_) {
              if (_from != null) _up();
            },
            child: Stack(fit: StackFit.expand, children: [
              CustomPaint(painter: _ChooserPainter(widget.shot, _marked, exact: _dragged)),
              if (!_dragged)
                PrimaryScreen(
                  child: Align(
                    alignment: const Alignment(0, 0.86),
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: BoxDecoration(color: const Color(0xD9202024), borderRadius: BorderRadius.circular(12)),
                        child: Text('Drag over a part, or click a window.   ⏎ Everything   Esc Cancel', style: uiText(context, color: const Color(0xFFFFFFFF))),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}

class _ChooserPainter extends CustomPainter {
  _ChooserPainter(this.shot, this.marked, {required this.exact});

  final Shot shot;
  final Rect? marked;

  /// An area: with its size beside it.
  final bool exact;

  @override
  void paint(Canvas canvas, Size size) {
    Shot.paintImageRect(canvas, shot.image, shot.area);
    final dim = Path()..addRect(Offset.zero & size);
    if (marked case final r?) dim.addRect(r);
    canvas.drawPath(dim..fillType = PathFillType.evenOdd, Paint()..color = const Color(0x66000000));
    final r = marked;
    if (r == null) return;
    canvas.drawRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = exact ? 1 : 3
        ..color = exact ? const Color(0xFFFFFFFF) : KlaraTokens.accent,
    );
    if (!exact) return;
    final text = TextPainter(
      text: TextSpan(text: '${(r.width * shot.scale).round()} × ${(r.height * shot.scale).round()}', style: KlaraTokens.text.copyWith(fontSize: 11.5, color: const Color(0xFFFFFFFF))),
      textDirection: TextDirection.ltr,
    )..layout();
    final at = Offset(math.max(4, math.min(r.right, size.width) - text.width - 6), r.bottom + text.height + 10 > size.height ? r.bottom - text.height - 8 : r.bottom + 6);
    canvas.drawRRect(RRect.fromRectAndRadius((at & text.size).inflate(4), const Radius.circular(5)), Paint()..color = const Color(0xB3000000));
    text.paint(canvas, at);
    text.dispose();
  }

  @override
  bool shouldRepaint(_ChooserPainter old) => old.shot != shot || old.marked != marked || old.exact != exact;
}
