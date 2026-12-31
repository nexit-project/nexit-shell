part of 'files_view.dart';

/// The file chooser above the windows, while a program asks for files.
class FileChooserLayer extends StatelessWidget {
  const FileChooserLayer({super.key, required this.chooser, this.appName});

  final FileChooser chooser;

  /// Name of the program with this id, if it is known.
  final String? Function(String appId)? appName;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: chooser,
        builder: (context, _) {
          final s = chooser.current;
          if (s == null) return const SizedBox.shrink();
          return Stack(children: [
            const Positioned.fill(child: ModalBarrierLite()),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, KlaraTokens.paneHeight + 24, 24, 24),
                child: Center(child: _ChooserPanel(key: ObjectKey(s), session: s, app: appName?.call(s.request.appId))),
              ),
            ),
          ]);
        },
      );
}

class _ChooserPanel extends StatefulWidget {
  const _ChooserPanel({super.key, required this.session, this.app});

  final ChooserSession session;
  final String? app;

  @override
  State<_ChooserPanel> createState() => _ChooserPanelState();
}

class _ChooserPanelState extends State<_ChooserPanel> {
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'file chooser');
  final FocusNode _name = FocusNode();
  final ClickTracker _clicks = ClickTracker();
  bool _itemHit = false;

  ChooserSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) s.saving ? _name.requestFocus() : _scope.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _scope.dispose();
    super.dispose();
  }

  // ── keyboard ─────────────────────────────────────────────────────────────

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (s.fileManager.dialog != null) return KeyEventResult.handled; // it is above, and has its keys already
    final key = e.logicalKey, down = e is KeyDownEvent, kb = HardwareKeyboard.instance, state = s.state;
    if (key == LogicalKeyboardKey.escape) {
      if (down) s.cancel();
      return KeyEventResult.handled;
    }
    if (FilesService.textInputActive) return KeyEventResult.ignored;
    if (_cmd) {
      final run = switch (key) {
        LogicalKeyboardKey.keyN when _shift => s.newFolder,
        LogicalKeyboardKey.period when _shift => state.toggleHidden,
        LogicalKeyboardKey.keyA when s.multiple => state.selectAll,
        LogicalKeyboardKey.digit1 => () => state.setMode(FilesViewMode.icons),
        LogicalKeyboardKey.digit2 => () => state.setMode(FilesViewMode.list),
        LogicalKeyboardKey.digit3 => () => state.setMode(FilesViewMode.columns),
        LogicalKeyboardKey.bracketLeft => state.goBack,
        LogicalKeyboardKey.bracketRight => state.goForward,
        LogicalKeyboardKey.arrowUp => state.goUp,
        LogicalKeyboardKey.arrowDown => s.enter,
        _ => null,
      };
      if (down) run?.call();
      return KeyEventResult.handled;
    }
    if (kb.isAltPressed) {
      if (down && key == LogicalKeyboardKey.arrowUp) state.goUp();
      if (down && key == LogicalKeyboardKey.arrowLeft) state.goBack();
      if (down && key == LogicalKeyboardKey.arrowRight) state.goForward();
      return KeyEventResult.handled;
    }
    switch (key) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (down) s.enter();
      case LogicalKeyboardKey.tab when s.saving:
        _name.requestFocus();
      case LogicalKeyboardKey.arrowUp:
        state.arrow(dy: -1);
      case LogicalKeyboardKey.arrowDown:
        state.arrow(dy: 1);
      case LogicalKeyboardKey.arrowLeft:
        state.arrow(dx: -1);
      case LogicalKeyboardKey.arrowRight:
        state.arrow(dx: 1);
      default:
        final c = e.character?.toLowerCase();
        if (c == null || c.trim().isEmpty) return KeyEventResult.ignored;
        final hit = state.entries.where((x) => x.displayName.toLowerCase().startsWith(c)).firstOrNull;
        if (hit != null) state.selectOnly(hit);
    }
    return KeyEventResult.handled;
  }

  // ── pointer ──────────────────────────────────────────────────────────────

  Widget _item(FileEntry e, Widget child, {int? column, BorderRadius radius = BorderRadius.zero}) => Listener(
        onPointerDown: (ev) {
          _itemHit = true;
          if (ev.buttons != kPrimaryButton) return;
          if (s.state.renaming == e.path) return;
          _scope.requestFocus(); // away from a text field
          if (_clicks.isDouble(e.path, ev)) {
            s.open(e);
          } else {
            s.pick(e, column: column, toggle: _cmd, range: _shift);
          }
        },
        child: child,
      );

  void _emptyDown(PointerDownEvent _) {
    if (!_itemHit) {
      _scope.requestFocus();
      s.state.clearSelection();
    }
    _itemHit = false;
  }

  // ── layout ───────────────────────────────────────────────────────────────

  BorderSide get _line => BorderSide(color: KlaraColors.of(context).ink(0x14));

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      node: _scope,
      onKeyEvent: _key,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.94, end: 1),
        duration: KlaraTokens.medium,
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Transform.scale(scale: v, child: child),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820, maxHeight: 540),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(18),
            tint: KlaraColors.of(context).sidebar,
            elevation: 2,
            child: ListenableBuilder(
              listenable: s,
              builder: (context, _) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 176, child: _sidebar()),
                Expanded(
                  child: ColoredBox(
                    color: KlaraColors.of(context).paper.withAlpha(0xF7),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _header(),
                      _toolbar(),
                      Expanded(child: ClipRect(child: Listener(onPointerDown: _emptyDown, behavior: HitTestBehavior.translucent, child: _files()))),
                      if (s.request.choices.isNotEmpty) _choices(),
                      _footer(),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sidebar() {
    final head = filesText(context, size: 11, weight: FontWeight.w600, color: KlaraColors.of(context).ink(0x66));
    final fileManager = s.fileManager, state = s.state;
    Widget row(String label, String icon, String path) => _SidebarRow(label: label, icon: icon, selected: state.path == path && !state.isSearching, onTap: () => state.go(path));
    Widget place(Place p) => row(placeLabel(p), placeIcon(p), fileManager.pathOf(p));
    return ListView(padding: const EdgeInsets.symmetric(vertical: 10), children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 6, 0, 4), child: Text('Favourites', style: head)),
      for (final p in const [Place.home, Place.desktop, Place.documents, Place.downloads]) place(p),
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 0, 4), child: Text('Media', style: head)),
      for (final p in _Sidebar.media) place(p),
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 0, 4), child: Text('Locations', style: head)),
      place(Place.computer),
      for (final v in state.files.volumes()) if (v.mounted) row(v.name, v.icon, v.path),
    ]);
  }

  /// Who asks for what, and the name of the file to save.
  Widget _header() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
        child: Column(spacing: 10, children: [
          Text(
            widget.app == null ? s.title : '${s.title} — ${widget.app}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: filesText(context, weight: FontWeight.w700),
          ),
          if (s.saving)
            Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
              Text('Save As:', style: filesText(context)),
              Flexible(child: KlaraField(controller: s.name, focusNode: _name, width: 320, onSubmitted: (_) => s.accept())),
            ]),
        ]),
      );

  Widget _toolbar() {
    final state = s.state;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(border: Border(bottom: _line)),
      child: Row(children: [
        _ToolButton(glyph: Glyph.back, enabled: state.canGoBack, onTap: state.goBack),
        _ToolButton(glyph: Glyph.forward, enabled: state.canGoForward, onTap: state.goForward),
        const SizedBox(width: 6),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _Popup(
              label: s.fileManager.titleFor(state.path),
              icon: 'folder',
              // The way up, from here to the whole computer.
              items: [for (final p in state.files.ancestors(state.path).reversed) (p, s.fileManager.titleFor(p))],
              value: state.path,
              onChanged: state.go,
              onClosed: _scope.requestFocus,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: KlaraColors.of(context).ink(0x0A), borderRadius: BorderRadius.circular(9)),
          child: Row(children: [
            for (final (m, g) in const [(FilesViewMode.icons, Glyph.icons), (FilesViewMode.list, Glyph.list), (FilesViewMode.columns, Glyph.columns)])
              _ToolButton(glyph: g, enabled: true, selected: state.mode == m, onTap: () => state.setMode(m)),
          ]),
        ),
        const SizedBox(width: 8),
        _SearchField(service: s.fileManager, state: state, focused: false),
      ]),
    );
  }

  Widget _files() {
    final state = s.state;
    if (state.mode != FilesViewMode.columns && state.entries.isEmpty) {
      return SizedBox.expand(
        child: Center(
          child: Text(
            state.isSearching
                ? (state.searching ? 'Searching…' : 'No Results')
                : state.loading
                    ? 'Loading…'
                    : s.wantsFolder
                        ? 'No folders here'
                        : s.filter != null
                            ? 'Nothing here that can be chosen'
                            : 'This folder is empty',
            style: filesText(context, color: KlaraColors.of(context).ink(0x66)),
          ),
        ),
      );
    }
    final h = _ItemHooks(wrap: _item, commitRename: s.rename, cancelRename: state.endRename, service: s.fileManager);
    return switch (state.mode) {
      FilesViewMode.icons => _IconsView(state: state, focused: true, hooks: h),
      FilesViewMode.columns => _ColumnsView(state: state, focused: true, hooks: h),
      _ => _ListView(state: state, focused: true, hooks: h, kind: false),
    };
  }

  Widget _choices() => Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: BoxDecoration(border: Border(top: _line)),
        child: Wrap(spacing: 18, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final c in s.request.choices)
            if (c.options.isEmpty)
              KlaraCheck(value: s.choices[c.id] == 'true', label: c.label, onChanged: (v) => s.setChoice(c.id, '$v'))
            else
              Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                Flexible(child: Text(c.label, overflow: TextOverflow.ellipsis, style: filesText(context, size: 12))),
                _Popup(
                  label: c.options.firstWhere((o) => o.$1 == s.choices[c.id]).$2,
                  items: c.options,
                  value: s.choices[c.id]!,
                  onChanged: (v) => s.setChoice(c.id, v),
                  onClosed: _scope.requestFocus,
                ),
              ]),
        ]),
      );

  Widget _footer() {
    final filters = s.request.filters, f = s.filter;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(border: Border(top: _line)),
      child: Row(children: [
        if (s.request.kind != ChooserKind.openFile) KlaraButton('New Folder', onTap: s.newFolder),
        const SizedBox(width: 12),
        Expanded(
          child: f == null
              ? const SizedBox()
              : Align(
                  alignment: Alignment.centerRight,
                  child: _Popup(
                    label: filters[f].name,
                    items: [for (final (i, x) in filters.indexed) ('$i', x.name)],
                    value: '$f',
                    onChanged: (v) => s.setFilter(int.parse(v)),
                    onClosed: _scope.requestFocus,
                  ),
                ),
        ),
        const SizedBox(width: 12),
        KlaraButton('Cancel', onTap: s.cancel),
        const SizedBox(width: 8),
        KlaraButton(s.acceptLabel, primary: true, onTap: s.canAccept ? s.accept : null),
      ]),
    );
  }
}

/// A button with the chosen one of [items]; a click shows them all.
class _Popup extends StatelessWidget {
  const _Popup({required this.label, required this.items, required this.value, required this.onChanged, required this.onClosed, this.icon});

  final String label;
  final List<(String, String)> items;
  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback onClosed;
  final String? icon;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset.zero);
    final above = at.dy > MediaQuery.sizeOf(context).height / 2;
    final a = await showGlassMenu(
      context: context,
      anchor: at + Offset(0, above ? -4 : box.size.height + 4),
      above: above,
      items: [for (final (id, label) in items) MenuAction(id, label, checked: id == value)],
    ).result;
    if (!context.mounted) return;
    onClosed();
    if (a != null && a.id != value) onChanged(a.id);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => _open(context),
        child: Container(
          height: 28,
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: KlaraColors.of(context).ink(0x0F), borderRadius: BorderRadius.circular(7)),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            if (icon != null) AppIcon(iconName: icon!, size: 16),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: filesText(context, weight: FontWeight.w500))),
            const RotatedBox(quarterTurns: 1, child: GlyphIcon(Glyph.chevron, size: 11)),
          ]),
        ),
      );
}
