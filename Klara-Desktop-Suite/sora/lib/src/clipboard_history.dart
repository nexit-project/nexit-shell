import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';

/// Something that was copied: a text, or a picture as a PNG file.
sealed class Copied {}

class CopiedText implements Copied {
  const CopiedText(this.text);
  final String text;

  @override
  bool operator ==(Object other) => other is CopiedText && other.text == text;
  @override
  int get hashCode => text.hashCode;
}

class CopiedPicture implements Copied {
  const CopiedPicture(this.png);
  final Uint8List png;

  @override
  bool operator ==(Object other) => other is CopiedPicture && listEquals(other.png, png);
  @override
  int get hashCode => png.length;
}

/// What was copied last, latest first. Only in memory: it may be private.
class ClipboardHistory extends ChangeNotifier {
  ClipboardHistory({required this.shell, this.copyPicture, File? file, Directory? temporary})
      : _temporary = temporary ?? Directory(Platform.environment['XDG_RUNTIME_DIR'] ?? Directory.systemTemp.path),
        _file = file ?? klaraConfigFile('clipboard.json') {
    _remember = readConfig(_file)['remember'] != false;
  }

  final ShellController shell;

  /// Puts a PNG file on the clipboard, which may be deleted afterwards.
  final Future<bool> Function(String path)? copyPicture;
  final File _file;
  final Directory _temporary;

  static const max = 50;

  /// Bytes of all pictures together.
  static const maxPictures = 48 << 20;

  final List<Copied> _items = [];
  List<Copied> get items => List.unmodifiable(_items);

  late bool _remember;
  bool get remember => _remember;
  set remember(bool v) {
    if (v == _remember) return;
    _remember = v;
    if (!v) _items.clear();
    writeConfig(_file, {'remember': v});
    notifyListeners();
  }

  void add(String text) {
    if (text.trim().isNotEmpty) _add(CopiedText(text));
  }

  void addPicture(Uint8List png) {
    if (png.isNotEmpty && png.length <= maxPictures) _add(CopiedPicture(png));
  }

  void _add(Copied item) {
    if (!_remember) return;
    _items
      ..remove(item)
      ..insert(0, item);
    if (_items.length > max) _items.removeLast();
    var bytes = 0;
    _items.removeWhere((i) => i is CopiedPicture && (bytes += i.png.length) > maxPictures);
    notifyListeners();
  }

  void remove(Copied item) {
    if (_items.remove(item)) notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }

  bool _open = false;
  bool get isOpen => _open;

  void open() {
    if (_open) return;
    _open = true;
    shell
      ..setAppGrid(false)
      ..dismissSpread()
      ..setModal(this, true);
    notifyListeners();
  }

  void close() {
    if (!_open) return;
    _open = false;
    shell.setModal(this, false);
    notifyListeners();
  }

  /// Copies [item] again and pastes it where the user was.
  Future<void> choose(Copied item) async {
    close(); // the program has the keyboard again
    switch (item) {
      case CopiedText(:final text):
        await Clipboard.setData(ClipboardData(text: text));
      case CopiedPicture(:final png):
        if (!await _copy(png)) return;
    }
    final app = shell.focusedAppId;
    // Paste in Klara Files is for files.
    if (app != filesAppId && shell.focusedWindow != null) shell.performMenuAction(app, 'paste');
  }

  /// The compositor takes pictures as files. This one is in the memory of the
  /// session, only for the user, and only until it has been read.
  Future<bool> _copy(Uint8List png) async {
    final copy = copyPicture;
    if (copy == null) return false;
    Directory? dir;
    try {
      dir = await _temporary.createTemp('klara-clipboard-');
      final file = File('${dir.path}/picture.png');
      await file.writeAsBytes(png);
      return await copy(file.path);
    } on FileSystemException {
      return false;
    } finally {
      try {
        await dir?.delete(recursive: true);
      } on FileSystemException {
        // Gone already.
      }
    }
  }
}

/// The list over the desktop, with a field to look for a text.
class ClipboardLayer extends StatelessWidget {
  const ClipboardLayer({super.key, required this.history});

  final ClipboardHistory history;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: history,
        builder: (context, _) => history.isOpen
            ? Stack(fit: StackFit.expand, children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: history.close,
                  // Not a hole: the click must not reach a program.
                  child: const ColoredBox(color: Color(0x01000000)),
                ),
                _ClipboardPanel(history: history, items: history.items),
              ])
            : const SizedBox.shrink(),
      );
}

class _ClipboardPanel extends StatefulWidget {
  const _ClipboardPanel({required this.history, required this.items});

  final ClipboardHistory history;
  final List<Copied> items;

  @override
  State<_ClipboardPanel> createState() => _ClipboardPanelState();
}

class _ClipboardPanelState extends State<_ClipboardPanel> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  final GlobalKey _chosenKey = GlobalKey();
  int _index = 0;

  List<Copied> get _items {
    final q = _query.text.trim().toLowerCase();
    return q.isEmpty ? widget.items : [for (final i in widget.items) if (i is CopiedText && i.text.toLowerCase().contains(q)) i];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  int _chosenOf(List<Copied> items) => items.isEmpty ? 0 : _index.clamp(0, items.length - 1);

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final items = _items, chosen = _chosenOf(items);
    void move(int by) {
      if (items.isEmpty) return;
      setState(() => _index = (chosen + by) % items.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = _chosenKey.currentContext;
        if (at != null) Scrollable.ensureVisible(at, alignment: 0.5, duration: KlaraTokens.fast);
      });
    }

    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        widget.history.close();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (e is KeyDownEvent && items.isNotEmpty) unawaited(widget.history.choose(items[chosen]));
      case LogicalKeyboardKey.arrowDown:
        move(1);
      case LogicalKeyboardKey.arrowUp:
        move(-1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, room) {
        final items = _items, chosen = _chosenOf(items), colors = KlaraColors.of(context);
        final line = SizedBox(height: 1, child: ColoredBox(color: colors.ink(0x1A)));
        return Padding(
          padding: EdgeInsets.fromLTRB(20, room.maxHeight * 0.16, 20, 20),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 520, maxHeight: room.maxHeight * 0.62),
              // Clicks on the panel stay in it.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _focus.requestFocus,
                child: GlassSurface(
                  borderRadius: BorderRadius.circular(20),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _field(context),
                    line,
                    Flexible(
                      child: items.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                !widget.history.remember ? 'The history is off.' : widget.items.isEmpty ? 'What you copy appears here.' : 'No Results',
                                style: uiText(context, size: 13, color: colors.muted),
                              ),
                            )
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(8),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                for (final (i, t) in items.indexed) _row(context, i, t, i == chosen),
                              ]),
                            ),
                    ),
                    line,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 9, 14, 9),
                      child: Row(children: [
                        Text('Remember what is copied', style: uiText(context, size: 12, color: colors.muted)),
                        const SizedBox(width: 10),
                        KlaraSwitch(value: widget.history.remember, onChanged: (v) => widget.history.remember = v),
                        const Spacer(),
                        KlaraButton('Clear All', onTap: widget.items.isEmpty ? null : widget.history.clear),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
      });

  Widget _field(BuildContext context) {
    final style = uiText(context, size: 17);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      child: Stack(children: [
        if (_query.text.isEmpty) Text('Clipboard History', style: style.copyWith(color: KlaraColors.of(context).muted)),
        Focus(
          onKeyEvent: _onKey,
          child: EditableText(
            controller: _query,
            focusNode: _focus,
            style: style,
            cursorColor: KlaraTokens.accent,
            backgroundCursorColor: const Color(0x33000000),
            selectionColor: KlaraTokens.accent.withValues(alpha: 0.35),
            maxLines: 1,
            onChanged: (_) => setState(() => _index = 0),
            // Return is handled in _onKey; keep the focus.
            onEditingComplete: () {},
          ),
        ),
      ]),
    );
  }

  /// The beginning, on as few lines as possible.
  static String _short(String t) => (t.length > 400 ? t.substring(0, 400) : t).trim().replaceAll(RegExp(r'\s+'), ' ');

  Widget _row(BuildContext context, int i, Copied item, bool chosen) => MouseRegion(
        key: chosen ? _chosenKey : null,
        // Only when the pointer moves, not when the list appears below it.
        onHover: (_) {
          if (_index != i) setState(() => _index = i);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => unawaited(widget.history.choose(item)),
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
            decoration: BoxDecoration(color: chosen ? KlaraTokens.accent.withValues(alpha: 0.3) : null, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Expanded(
                child: switch (item) {
                  CopiedText(:final text) => Text(_short(text), maxLines: 2, overflow: TextOverflow.ellipsis, style: uiText(context, size: 13.5)),
                  CopiedPicture(:final png) => Align(
                      alignment: Alignment.centerLeft,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.memory(
                          png,
                          height: 72,
                          // Not all of a large picture for a small one.
                          cacheHeight: (72 * MediaQuery.devicePixelRatioOf(context)).round(),
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          semanticLabel: 'Picture',
                          errorBuilder: (context, _, _) => Text('Picture', style: uiText(context, size: 13.5)),
                        ),
                      ),
                    ),
                },
              ),
              SizedBox(width: 26, height: 22, child: chosen ? KlaraIconButton('×', onTap: () => widget.history.remove(item)) : null),
            ]),
          ),
        ),
      );
}
