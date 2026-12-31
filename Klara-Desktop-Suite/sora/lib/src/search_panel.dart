import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';

import 'search.dart';

/// The search field with what it found, over the desktop.
class SearchLayer extends StatelessWidget {
  const SearchLayer({super.key, required this.search});

  final Search search;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: search,
        builder: (context, _) => search.isOpen
            ? Stack(fit: StackFit.expand, children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: search.close,
                  // Not a hole: the click must not reach a program.
                  child: const ColoredBox(color: Color(0x01000000)),
                ),
                _SearchPanel(search: search),
              ])
            : const SizedBox.shrink(),
      );
}

class _SearchPanel extends StatefulWidget {
  const _SearchPanel({required this.search});

  final Search search;

  @override
  State<_SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<_SearchPanel> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  final GlobalKey _chosenKey = GlobalKey();
  late SearchResults _found = widget.search.find('');
  int _chosen = 0;

  List<Object> get _items => [..._found.apps, ..._found.settings, ..._found.files];

  @override
  void initState() {
    super.initState();
    widget.search.files.addListener(_again);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    widget.search.files.removeListener(_again);
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The names of the files are there now; they come after the rest.
  void _again() => setState(() {
        _found = widget.search.find(_query.text);
        _chosen = _chosen.clamp(0, _items.isEmpty ? 0 : _items.length - 1);
      });

  void _changed(String text) => setState(() {
        _found = widget.search.find(text);
        _chosen = 0;
      });

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final items = _items;
    void move(int by) {
      if (items.isEmpty) return;
      setState(() => _chosen = (_chosen + by) % items.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = _chosenKey.currentContext;
        if (at != null) Scrollable.ensureVisible(at, alignment: 0.5, duration: KlaraTokens.fast);
      });
    }

    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        if (_query.text.isEmpty) {
          widget.search.close();
        } else {
          _query.clear();
          _changed('');
        }
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (e is KeyDownEvent && items.isNotEmpty) widget.search.choose(items[_chosen], reveal: HardwareKeyboard.instance.isControlPressed);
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
        final top = room.maxHeight * 0.16;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, top, 20, 20),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 620, maxHeight: room.maxHeight * 0.62),
              // Clicks on the panel stay in it.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _focus.requestFocus,
                child: GlassSurface(
                  borderRadius: BorderRadius.circular(20),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _field(context),
                    if (_query.text.trim().isNotEmpty) ...[
                      SizedBox(height: 1, child: ColoredBox(color: KlaraColors.of(context).ink(0x1A))),
                      Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(8, 4, 8, 8), child: _results(context))),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        );
      });

  Widget _field(BuildContext context) {
    final style = uiText(context, size: 21);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: Stack(children: [
        if (_query.text.isEmpty) Text('Search apps, settings and files', style: style.copyWith(color: KlaraColors.of(context).muted)),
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
            onChanged: _changed,
            // Return is handled in _onKey; keep the focus.
            onEditingComplete: () {},
          ),
        ),
      ]),
    );
  }

  Widget _results(BuildContext context) {
    final muted = KlaraColors.of(context).muted;
    Widget note(String s) => Padding(padding: const EdgeInsets.all(12), child: Text(s, style: uiText(context, size: 13, color: muted)));
    var n = 0;
    final settingsIcon = widget.search.shell.catalog.where((a) => a.id == settingsAppId).firstOrNull?.iconName ?? 'org.gnome.Settings';
    final home = widget.search.files.root;
    String folder(FoundFile f) {
      final dir = f.path.substring(0, f.path.length - f.name.length - 1);
      return dir.startsWith(home) ? '~${dir.substring(home.length)}' : dir;
    }

    List<Widget> group(String title, List<Widget> rows) => rows.isEmpty
        ? const []
        : [
            Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 4), child: Text(title, style: uiText(context, size: 11.5, weight: FontWeight.w600, color: muted))),
            ...rows,
          ];
    final rows = [
      ...group('Apps', [for (final a in _found.apps) _row(context, n++, a, a.icon, a.name, '')]),
      ...group('Settings', [for (final s in _found.settings) _row(context, n++, s, settingsIcon, s.label, s.label == s.pageName ? '' : s.pageName)]),
      ...group('Files', [
        for (final f in _found.files) _row(context, n++, f, iconNameFor(FileEntry(path: f.path, name: f.name, isDir: f.isDir)), f.name, folder(f)),
      ]),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ...rows,
      if (widget.search.files.loading) note('Looking through your files…') else if (rows.isEmpty) note('No Results'),
    ]);
  }

  Widget _row(BuildContext context, int i, Object item, String icon, String name, String where) {
    final chosen = i == _chosen;
    return MouseRegion(
      key: chosen ? _chosenKey : null,
      // Only when the pointer moves, not when the row appears below it.
      onHover: (_) {
        if (_chosen != i) setState(() => _chosen = i);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.search.choose(item, reveal: HardwareKeyboard.instance.isControlPressed),
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: chosen ? KlaraTokens.accent.withValues(alpha: 0.3) : null, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            AppIcon(iconName: icon, size: 26),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: uiText(context, size: 14))),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Text(where, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: uiText(context, size: 11.5, color: KlaraColors.of(context).muted)),
            ),
          ]),
        ),
      ),
    );
  }
}
