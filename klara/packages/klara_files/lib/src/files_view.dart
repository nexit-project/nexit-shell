import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';

import 'file_chooser.dart';
import 'file_icon.dart';
import 'files_panels.dart';
import 'files_service.dart';
import 'files_state.dart';
import 'interactions.dart';
import 'preview.dart';

part 'file_chooser_view.dart';

const _selectedBg = KlaraTokens.accent;

/// Click helper: selection on pointer-down (no tap delay) and our own
/// double-click detection, so single clicks never wait for a double-tap.
class ClickTracker {
  Object? _last;
  Duration _lastTime = Duration.zero;
  Offset _lastPos = Offset.zero;

  /// Returns true when this down event completes a double click on [item].
  bool isDouble(Object item, PointerDownEvent e) {
    final dbl = _last == item &&
        e.timeStamp - _lastTime < const Duration(milliseconds: 450) &&
        (e.position - _lastPos).distance < 6;
    _last = dbl ? null : item;
    _lastTime = e.timeStamp;
    _lastPos = e.position;
    return dbl;
  }
}

bool get _cmd => HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
bool get _shift => HardwareKeyboard.instance.isShiftPressed;

/// Body of a Klara Files window: sidebar, toolbar, the current view and the
/// path bar.
class FilesView extends StatefulWidget {
  const FilesView({super.key, required this.service, required this.window, required this.focused});

  final FilesService service;
  final ShellWindow window;
  final bool focused;

  @override
  State<FilesView> createState() => _FilesViewState();
}

class _FilesViewState extends State<FilesView> {
  final ClickTracker _clicks = ClickTracker();

  /// Set by an item's pointer-down so the background's (which runs after,
  /// being an ancestor) knows not to clear the selection.
  bool _itemHit = false;

  FilesService get service => widget.service;
  FilesWindowState get state => service.stateFor(widget.window.id);

  void _itemDown(FileEntry e, PointerDownEvent ev, {int? column}) {
    _itemHit = true;
    final s = state;
    if (ev.buttons == kSecondaryButton) {
      if (!s.selection.contains(e)) {
        column != null ? s.columnSelect(column, e) : s.selectOnly(e);
      }
      final sel = s.selectedEntries;
      showFilesContextMenu(
        context: context,
        service: service,
        global: ev.position,
        sel: sel.isEmpty ? [e] : sel,
        dir: service.files.parentOf(e.path),
        window: s,
      );
      return;
    }
    if (ev.buttons != kPrimaryButton) return;
    if (s.renaming != null && s.renaming != e.path) s.endRename();
    if (_clicks.isDouble(e.path, ev)) {
      service.openEntry(e, from: s, siblings: s.entries);
      return;
    }
    if (column != null) {
      s.columnSelect(column, e);
    } else {
      s.click(e, toggle: _cmd, range: _shift);
    }
  }

  void _backgroundDown(PointerDownEvent ev) {
    service.windowFocused();
    if (_itemHit) {
      _itemHit = false;
      return;
    }
  }

  void _emptyDown(PointerDownEvent ev) {
    if (_itemHit) return;
    state.clearSelection();
    state.endRename();
    if (ev.buttons == kSecondaryButton && !state.isSearching) {
      showFilesContextMenu(context: context, service: service, global: ev.position, sel: const [], dir: state.path, window: state);
    }
  }

  /// Wraps an item: selection on pointer-down, drag source, and (folders)
  /// drop target with a highlight.
  Widget _item(FileEntry e, Widget child, {int? column, BorderRadius radius = const BorderRadius.all(Radius.circular(8))}) {
    Widget w = Listener(onPointerDown: (ev) => _itemDown(e, ev, column: column), child: child);
    if (state.renaming != e.path) {
      w = FileDraggable(entry: e, selection: () => state.selectedEntries, source: service.files.parentOf(e.path), child: w);
    }
    if (!e.isDir) return w;
    final inner = w;
    return FolderDropTarget(
      service: service,
      dir: e.path,
      builder: (context, hover) => hover
          ? DecoratedBox(
              decoration: BoxDecoration(color: const Color(0x330A84FF), borderRadius: radius, border: Border.all(color: KlaraTokens.accent, width: 2)),
              child: inner,
            )
          : inner,
    );
  }

  Future<bool> _commitRename(FileEntry e, String name) async {
    final ok = await service.rename(e, name);
    if (ok) state.endRename();
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    return Listener(
      onPointerDown: _backgroundDown,
      child: ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Toolbar(service: service, state: s, window: widget.window, focused: widget.focused),
              Container(height: 1, color: KlaraColors.of(context).ink(0x14)),
              Expanded(child: ClipRect(child: _buildView(s))),
              _PathBar(service: service, state: s),
            ],
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSize(
                duration: KlaraTokens.medium,
                curve: Curves.easeOutCubic,
                alignment: Alignment.centerLeft,
                child: s.sidebar
                    ? _Sidebar(service: service, state: s, window: widget.window, focused: widget.focused)
                    : const SizedBox(width: 0),
              ),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }

  Widget _buildView(FilesWindowState s) {
    final Widget view;
    final focused = widget.focused && !service.desktopActive;
    final h = _ItemHooks(wrap: _item, commitRename: _commitRename, cancelRename: s.endRename, service: service);
    if (s.mode != FilesViewMode.columns && s.entries.isEmpty) {
      view = SizedBox.expand(
        child: Center(
          child: Text(
            s.isSearching
                ? (s.searching ? 'Searching…' : 'No Results')
                : s.loading
                    ? 'Loading…'
                    : (service.isTrash(s.path) ? 'Trash is empty' : 'This folder is empty'),
            style: filesText(context, color: KlaraColors.of(context).ink(0x66)),
          ),
        ),
      );
    } else {
      view = switch (s.mode) {
        FilesViewMode.icons => _IconsView(state: s, focused: focused, hooks: h),
        FilesViewMode.list => _ListView(state: s, focused: focused, hooks: h),
        FilesViewMode.columns => _ColumnsView(state: s, focused: focused, hooks: h),
        FilesViewMode.gallery => _GalleryView(state: s, focused: focused, hooks: h),
      };
    }
    return FolderDropTarget(
      service: service,
      dir: s.isSearching || s.mode == FilesViewMode.columns ? null : s.path,
      builder: (context, hover) => Listener(
        onPointerDown: _emptyDown,
        behavior: HitTestBehavior.translucent,
        child: Container(
          foregroundDecoration: hover
              ? BoxDecoration(border: Border.all(color: const Color(0x990A84FF), width: 3))
              : null,
          child: view,
        ),
      ),
    );
  }
}

/// What views need from the window: item wrapping and rename callbacks.
class _ItemHooks {
  const _ItemHooks({required this.wrap, required this.commitRename, required this.cancelRename, required this.service});

  final Widget Function(FileEntry e, Widget child, {int? column, BorderRadius radius}) wrap;
  final Future<bool> Function(FileEntry e, String name) commitRename;
  final VoidCallback cancelRename;
  final FilesService service;
}

// ── sidebar ──────────────────────────────────────────────────────────────────

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.service, required this.state, required this.window, required this.focused});

  final FilesService service;
  final FilesWindowState state;
  final ShellWindow window;
  final bool focused;

  static const favourites = [Place.applications, Place.desktop, Place.documents, Place.downloads, Place.home];
  static const media = [Place.pictures, Place.music, Place.videos];

  @override
  Widget build(BuildContext context) {
    final head = filesText(context, size: 11, weight: FontWeight.w600, color: KlaraColors.of(context).ink(0x66));
    final files = service.files;
    Widget row(String label, String icon, String path, {VoidCallback? onEject}) => FolderDropTarget(
          service: service,
          dir: path,
          builder: (context, hover) => _SidebarRow(
            label: label,
            icon: icon,
            selected: state.path == path && !state.isSearching,
            dropping: hover,
            onTap: () => state.go(path),
            onEject: onEject,
          ),
        );
    Widget place(Place p) => row(placeLabel(p), p == Place.trash && service.trashFull.value ? 'user-trash-full' : placeIcon(p), service.pathOf(p));
    return Padding(
      padding: const EdgeInsets.all(8),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(16 - 8),
        elevation: 0,
        tint: KlaraColors.of(context).sidebar,
        child: SizedBox(
          width: 180,
          child: ClipRect(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WindowDragArea(
                  shell: service.shell,
                  window: window,
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.only(left: 12),
                    alignment: Alignment.centerLeft,
                    child: WindowButtons(focused: focused, shell: service.shell, window: window),
                  ),
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([service.trashFull, service.disks]),
                    builder: (context, _) => ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        Padding(padding: const EdgeInsets.fromLTRB(16, 6, 0, 4), child: Text('Favourites', style: head)),
                        for (final p in favourites) place(p),
                        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 0, 4), child: Text('Media', style: head)),
                        for (final p in media) place(p),
                        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 0, 4), child: Text('Locations', style: head)),
                        place(Place.computer),
                        for (final v in files.volumes())
                          if (v.device == null)
                            row(v.name, v.icon, v.path)
                          else if (v.mounted)
                            row(v.name, v.icon, v.path, onEject: () => service.eject(v))
                          else
                            _SidebarRow(label: v.name, icon: v.icon, selected: false, dim: true, onTap: () => service.openVolume(v, from: state)),
                        place(Place.trash),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarRow extends StatefulWidget {
  const _SidebarRow({required this.label, required this.icon, required this.selected, required this.onTap, this.dropping = false, this.onEject, this.dim = false});

  /// It is a disk that can be ejected.
  final VoidCallback? onEject;

  /// A disk that is not mounted.
  final bool dim;

  final String label;
  final String icon;
  final bool selected;
  final bool dropping;
  final VoidCallback onTap;

  @override
  State<_SidebarRow> createState() => _SidebarRowState();
}

class _SidebarRowState extends State<_SidebarRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 28,
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: widget.dropping
                ? const Color(0x330A84FF)
                : widget.selected
                    ? KlaraColors.of(context).ink(0x1F)
                    : (_hover ? KlaraColors.of(context).ink(0x0D) : null),
            borderRadius: BorderRadius.circular(8),
            border: widget.dropping ? Border.all(color: KlaraTokens.accent, width: 1.5) : null,
          ),
          child: Row(children: [
            Opacity(opacity: widget.dim ? 0.5 : 1, child: AppIcon(iconName: widget.icon, size: 16)),
            const SizedBox(width: 8),
            Expanded(child: Text(widget.label, style: filesText(context, color: KlaraColors.of(context).ink(widget.dim ? 0x80 : 0xE0)), overflow: TextOverflow.ellipsis)),
            if (widget.onEject != null)
              Semantics(
                button: true,
                label: 'Eject ${widget.label}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onEject,
                  child: const SizedBox(width: 20, height: 28, child: Center(child: GlyphIcon(Glyph.eject, size: 12))),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

// ── toolbar ──────────────────────────────────────────────────────────────────

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.service, required this.state, required this.window, required this.focused});

  final FilesService service;
  final FilesWindowState state;
  final ShellWindow window;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final trash = service.isTrash(s.path);
    return WindowDragArea(
      shell: service.shell,
      window: window,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            if (!s.sidebar) ...[
              WindowButtons(focused: focused, shell: service.shell, window: window),
              const SizedBox(width: 10),
            ],
            _ToolButton(glyph: Glyph.back, enabled: s.canGoBack, onTap: s.goBack, tooltip: 'Back'),
            _ToolButton(glyph: Glyph.forward, enabled: s.canGoForward, onTap: s.goForward, tooltip: 'Forward'),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                s.isSearching ? 'Searching “${service.titleFor(s.path)}”' : service.titleFor(s.path),
                overflow: TextOverflow.ellipsis,
                style: filesText(context, 
                  size: 15,
                  weight: FontWeight.w700,
                  color: focused ? KlaraColors.of(context).ink(0xE0) : KlaraColors.of(context).ink(0x66),
                ),
              ),
            ),
            _ViewSwitcher(state: s),
            const SizedBox(width: 6),
            Builder(
              builder: (context) => _ToolButton(
                glyph: Glyph.more,
                enabled: true,
                tooltip: 'Action',
                onTap: () {
                  final box = context.findRenderObject() as RenderBox;
                  showFilesContextMenu(
                    context: context,
                    service: service,
                    global: box.localToGlobal(Offset(0, box.size.height + 4)),
                    sel: s.selectedEntries,
                    dir: s.path,
                    window: s,
                  );
                },
              ),
            ),
            if (trash) ...[
              const SizedBox(width: 6),
              ValueListenableBuilder<bool>(
                valueListenable: service.trashFull,
                builder: (context, full, _) => _TextButton(label: 'Empty', enabled: full, onTap: service.emptyTrash),
              ),
            ],
            const SizedBox(width: 8),
            _SearchField(service: service, state: s, focused: focused),
          ],
        ),
      ),
    );
  }
}

class _TextButton extends StatelessWidget {
  const _TextButton({required this.label, required this.enabled, required this.onTap});

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: KlaraColors.of(context).ink(0x12), borderRadius: BorderRadius.circular(7)),
        child: Text(label, style: filesText(context, size: 12.5, weight: FontWeight.w500, color: enabled ? KlaraColors.of(context).ink(0xD9) : KlaraColors.of(context).ink(0x40))),
      ),
    );
  }
}

/// Search field in the toolbar: searches the current folder and below.
class _SearchField extends StatefulWidget {
  const _SearchField({required this.service, required this.state, required this.focused});

  final FilesService service;
  final FilesWindowState state;
  final bool focused;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _has = false;

  @override
  void initState() {
    super.initState();
    widget.service.addListener(_onService);
    _focus.addListener(() => setState(() => _has = _focus.hasFocus));
  }

  @override
  void didUpdateWidget(_SearchField old) {
    super.didUpdateWidget(old);
    if (old.service != widget.service) {
      old.service.removeListener(_onService);
      widget.service.addListener(_onService);
    }
    if (!widget.state.isSearching && _text.text.isNotEmpty && !_focus.hasFocus) _text.clear();
  }

  void _onService() {
    if (widget.focused && widget.service.takeFindRequest()) _focus.requestFocus();
  }

  @override
  void dispose() {
    widget.service.removeListener(_onService);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _has || _text.text.isNotEmpty;
    return AnimatedContainer(
      duration: KlaraTokens.fast,
      width: active ? 200 : 140,
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: KlaraColors.of(context).ink(0x0F),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _has ? const Color(0x800A84FF) : const Color(0x00000000), width: 2),
      ),
      child: Row(children: [
        GlyphIcon(Glyph.search, size: 13, color: KlaraColors.of(context).ink(0x80)),
        const SizedBox(width: 6),
        Expanded(
          child: Stack(alignment: Alignment.centerLeft, children: [
            if (_text.text.isEmpty) IgnorePointer(child: Text('Search', style: filesText(context, size: 12.5, color: KlaraColors.of(context).ink(0x66)))),
            Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyUpEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                  _text.clear();
                  widget.state.search('');
                  _focus.unfocus();
                  setState(() {});
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: EditableText(
                controller: _text,
                focusNode: _focus,
                style: filesText(context, size: 12.5),
                cursorColor: KlaraTokens.accent,
                backgroundCursorColor: KlaraColors.of(context).ink(0x33),
                selectionColor: KlaraTokens.accent.withValues(alpha: 0.3),
                maxLines: 1,
                onChanged: (t) {
                  setState(() {});
                  widget.state.search(t);
                },
              ),
            ),
          ]),
        ),
        if (_text.text.isNotEmpty)
          GestureDetector(
            onTap: () {
              _text.clear();
              widget.state.search('');
              setState(() {});
            },
            child: GlyphIcon(Glyph.close, size: 12, color: KlaraColors.of(context).ink(0x80)),
          ),
      ]),
    );
  }
}

class _ToolButton extends StatefulWidget {
  const _ToolButton({required this.glyph, required this.enabled, required this.onTap, this.tooltip, this.selected = false});

  final Glyph glyph;
  final bool enabled;
  final bool selected;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  State<_ToolButton> createState() => _ToolButtonState();
}

class _ToolButtonState extends State<_ToolButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.enabled ? KlaraColors.of(context).ink(0xB3) : KlaraColors.of(context).ink(0x33);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: Container(
          width: 30,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: widget.selected
                ? KlaraColors.of(context).ink(0x1F)
                : (_hover && widget.enabled ? KlaraColors.of(context).ink(0x0F) : null),
            borderRadius: BorderRadius.circular(7),
          ),
          child: GlyphIcon(widget.glyph, size: 15, color: color),
        ),
      ),
    );
  }
}

class _ViewSwitcher extends StatelessWidget {
  const _ViewSwitcher({required this.state});

  final FilesWindowState state;

  @override
  Widget build(BuildContext context) {
    Widget b(FilesViewMode m, Glyph g) =>
        _ToolButton(glyph: g, enabled: true, selected: state.mode == m, onTap: () => state.setMode(m));
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: KlaraColors.of(context).ink(0x0A), borderRadius: BorderRadius.circular(9)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        b(FilesViewMode.icons, Glyph.icons),
        b(FilesViewMode.list, Glyph.list),
        b(FilesViewMode.columns, Glyph.columns),
        b(FilesViewMode.gallery, Glyph.gallery),
      ]),
    );
  }
}

// ── path bar ─────────────────────────────────────────────────────────────────

class _PathBar extends StatelessWidget {
  const _PathBar({required this.service, required this.state});

  final FilesService service;
  final FilesWindowState state;

  @override
  Widget build(BuildContext context) {
    final crumbs = service.files.ancestors(state.path);
    final n = state.entries.length;
    final sel = state.selection.paths.length;
    final small = filesText(context, size: 11.5, color: KlaraColors.of(context).ink(0x99));
    return Container(
      height: 26,
      decoration: BoxDecoration(border: Border(top: BorderSide(color: KlaraColors.of(context).ink(0x14)))),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(children: [
                for (var i = 0; i < crumbs.length; i++) ...[
                  if (i > 0) const Padding(padding: EdgeInsets.symmetric(horizontal: 2), child: GlyphIcon(Glyph.chevron, size: 10)),
                  FolderDropTarget(
                    service: service,
                    dir: crumbs[i],
                    builder: (context, hover) => GestureDetector(
                    onTap: () => state.go(crumbs[i]),
                    child: Container(
                    color: hover ? const Color(0x330A84FF) : null,
                    child: Row(children: [
                      AppIcon(iconName: i == 0 ? 'drive-harddisk' : iconNameFor(FileEntry(path: crumbs[i], name: service.files.nameOf(crumbs[i]), isDir: true)), size: 13),
                      const SizedBox(width: 3),
                      Text(i == 0 ? 'Computer' : service.titleFor(crumbs[i]), style: small),
                    ]),
                  ),
                  ),
                  ),
                ],
              ]),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            [
              sel > 0 ? '$sel of $n selected' : '$n ${n == 1 ? 'item' : 'items'}',
              if (state.freeBytes != null) '${formatSize(state.freeBytes!)} available',
            ].join(', '),
            style: small,
          ),
        ],
      ),
    );
  }
}

// ── Icons ────────────────────────────────────────────────────────────────────

class _IconsView extends StatelessWidget {
  const _IconsView({required this.state, required this.focused, required this.hooks});

  final FilesWindowState state;
  final bool focused;
  final _ItemHooks hooks;

  static const cell = Size(100, 104);

  @override
  Widget build(BuildContext context) {
    final entries = state.entries;
    return LayoutBuilder(builder: (context, c) {
      final cols = math.max(1, ((c.maxWidth - 24) / cell.width).floor());
      state.gridColumns = cols;
      return GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisExtent: cell.height),
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final e = entries[i];
          final renaming = state.renaming == e.path;
          return hooks.wrap(
            e,
            IconTile(
              entry: e,
              selected: state.selection.contains(e),
              focused: focused,
              cut: false,
              nameEditor: renaming
                  ? RenameField(entry: e, onCommit: (n) => hooks.commitRename(e, n), onCancel: hooks.cancelRename)
                  : null,
            ),
          );
        },
      );
    });
  }
}

/// Icon + label tile used by the Icons view and the desktop.
class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.entry,
    required this.selected,
    required this.focused,
    this.iconSize = 56,
    this.onWallpaper = false,
    this.cut = false,
    this.nameEditor,
  });

  final FileEntry entry;
  final bool selected;
  final bool focused;
  final double iconSize;
  final bool onWallpaper;

  /// Dimmed (cut to the clipboard).
  final bool cut;

  /// Replaces the label while renaming.
  final Widget? nameEditor;

  @override
  Widget build(BuildContext context) {
    final labelBg = selected ? (focused ? _selectedBg : const Color(0x66000000)) : null;
    final labelColor = selected || onWallpaper ? const Color(0xFFFFFFFF) : KlaraColors.of(context).ink(0xE0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: selected ? KlaraColors.of(context).ink(0x2E) : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Stack(clipBehavior: Clip.none, children: [
            Opacity(opacity: cut ? 0.5 : 1, child: FileIcon(entry: entry, size: iconSize)),
            if (entry.isLink)
              const Positioned(left: 0, bottom: 0, child: _LinkArrow()),
          ]),
        ),
        const SizedBox(height: 3),
        nameEditor ??
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              constraints: const BoxConstraints(maxWidth: 94),
              decoration: BoxDecoration(color: labelBg, borderRadius: BorderRadius.circular(5)),
              child: Text(
                entry.displayName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: filesText(context, size: 12, color: labelColor).copyWith(
                  shadows: onWallpaper && !selected ? KlaraTokens.textOnWallpaperShadow : null,
                  fontWeight: onWallpaper ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
      ],
    );
  }
}

/// The little curved arrow on symbolic links.
class _LinkArrow extends StatelessWidget {
  const _LinkArrow();

  @override
  Widget build(BuildContext context) => Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(3),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 1)],
        ),
        child: const Center(child: Text('↗', style: TextStyle(fontSize: 10, height: 1, color: Color(0xFF000000)))),
      );
}

// ── List ─────────────────────────────────────────────────────────────────────

class _ListView extends StatelessWidget {
  const _ListView({required this.state, required this.focused, required this.hooks, this.kind = true});

  final FilesWindowState state;
  final bool focused;
  final _ItemHooks hooks;

  /// Whether there is room for the Kind column.
  final bool kind;

  static const rowH = 26.0;

  @override
  Widget build(BuildContext context) {
    final entries = state.entries;
    Widget header(String label, FileSort sort, {double? width, TextAlign align = TextAlign.left}) {
      final active = state.sort == sort;
      final text = GestureDetector(
        onTap: () => state.setSort(sort),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(mainAxisAlignment: align == TextAlign.right ? MainAxisAlignment.end : MainAxisAlignment.start, spacing: 4, children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: filesText(context, size: 11.5, weight: active ? FontWeight.w600 : FontWeight.w500, color: KlaraColors.of(context).ink(0x99)),
              ),
            ),
            if (active) RotatedBox(quarterTurns: state.ascending ? 3 : 1, child: GlyphIcon(Glyph.chevron, size: 9, color: KlaraColors.of(context).ink(0x99))),
          ]),
        ),
      );
      return width == null ? Expanded(child: text) : SizedBox(width: width, child: text);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: KlaraColors.of(context).ink(0x14)))),
          child: Row(children: [
            const SizedBox(width: 26),
            header('Name', FileSort.name),
            header('Date Modified', FileSort.modified, width: 170),
            header('Size', FileSort.size, width: 84, align: TextAlign.right),
            if (kind) header('Kind', FileSort.kind, width: 150),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            itemExtent: rowH,
            itemCount: entries.length,
            itemBuilder: (context, i) {
              final e = entries[i];
              final sel = state.selection.contains(e);
              final fg = sel && focused ? const Color(0xFFFFFFFF) : KlaraColors.of(context).ink(0xE0);
              final dim = sel && focused ? const Color(0xD9FFFFFF) : KlaraColors.of(context).ink(0x8C);
              final renaming = state.renaming == e.path;
              return hooks.wrap(
                e,
                radius: BorderRadius.circular(6),
                Container(
                  decoration: BoxDecoration(
                    color: sel ? (focused ? _selectedBg : KlaraColors.of(context).ink(0x1F)) : (i.isOdd ? KlaraColors.of(context).ink(0x08) : null),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(children: [
                    const SizedBox(width: 6),
                    FileIcon(entry: e, size: 18, thumbnail: false),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: renaming
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: RenameField(
                                  entry: e,
                                  center: false,
                                  style: filesText(context),
                                  onCommit: (n) => hooks.commitRename(e, n),
                                  onCancel: hooks.cancelRename,
                                ),
                              )
                            : Text(e.displayName, overflow: TextOverflow.ellipsis, style: filesText(context, color: fg)),
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(formatDate(e.modified), overflow: TextOverflow.ellipsis, style: filesText(context, size: 12, color: dim)),
                      ),
                    ),
                    SizedBox(
                      width: 84,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(e.isDir ? '--' : formatSize(e.size), textAlign: TextAlign.right, style: filesText(context, size: 12, color: dim)),
                      ),
                    ),
                    if (kind) SizedBox(
                      width: 150,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(kindLabel(e), overflow: TextOverflow.ellipsis, style: filesText(context, size: 12, color: dim)),
                      ),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ── Columns ──────────────────────────────────────────────────────────────────

class _ColumnsView extends StatefulWidget {
  const _ColumnsView({required this.state, required this.focused, required this.hooks});

  final FilesWindowState state;
  final bool focused;
  final _ItemHooks hooks;

  @override
  State<_ColumnsView> createState() => _ColumnsViewState();
}

class _ColumnsViewState extends State<_ColumnsView> {
  final ScrollController _scroll = ScrollController();
  int _lastCount = 0;

  static const colWidth = 230.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final cols = s.columns;
    final sel = s.selectedEntries;
    final preview = sel.length == 1 && !sel.single.isDir ? sel.single : null;
    final count = cols.length + (preview != null ? 1 : 0);
    if (count != _lastCount) {
      _lastCount = count;
      // Keep the newest column in view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: KlaraTokens.medium, curve: Curves.easeOutCubic);
        }
      });
    }
    // The column holding the deepest selection is the "active" one.
    var active = 0;
    for (var i = 0; i < cols.length; i++) {
      if (s.listOf(cols[i]).any(s.selection.contains)) active = i;
    }
    return ListView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      children: [
        for (var i = 0; i < cols.length; i++)
          FolderDropTarget(
            service: widget.hooks.service,
            dir: cols[i],
            builder: (context, hover) => Container(
              width: colWidth,
              decoration: BoxDecoration(
                color: hover ? const Color(0x1A0A84FF) : null,
                border: Border(right: BorderSide(color: KlaraColors.of(context).ink(0x14))),
              ),
              child: _column(s, i, cols[i], active),
            ),
          ),
        if (preview != null)
          SizedBox(width: math.max(colWidth * 1.3, 280), child: _PreviewColumn(entry: preview)),
      ],
    );
  }

  Widget _column(FilesWindowState s, int index, String path, int active) {
    final entries = s.listOf(path);
    if (entries.isEmpty) {
      return Center(
        child: Text(s.isLoading(path) ? 'Loading…' : 'Empty', style: filesText(context, size: 12, color: KlaraColors.of(context).ink(0x66))),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(6),
      itemExtent: 24,
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        final sel = s.selection.contains(e) || (index + 1 < s.columns.length && s.columns[index + 1] == e.path);
        final strong = sel && widget.focused && index == active;
        final fg = strong ? const Color(0xFFFFFFFF) : KlaraColors.of(context).ink(0xE0);
        final renaming = s.renaming == e.path;
        return widget.hooks.wrap(
          e,
          column: index,
          radius: BorderRadius.circular(5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: sel ? (strong ? _selectedBg : KlaraColors.of(context).ink(0x1F)) : null,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(children: [
              FileIcon(entry: e, size: 16, thumbnail: false),
              const SizedBox(width: 6),
              Expanded(
                child: renaming
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: RenameField(
                          entry: e,
                          center: false,
                          style: filesText(context, size: 12.5),
                          onCommit: (n) => widget.hooks.commitRename(e, n),
                          onCancel: widget.hooks.cancelRename,
                        ),
                      )
                    : Text(e.displayName, overflow: TextOverflow.ellipsis, style: filesText(context, size: 12.5, color: fg)),
              ),
              if (e.isDir) GlyphIcon(Glyph.chevron, size: 10, color: strong ? const Color(0xFFFFFFFF) : KlaraColors.of(context).ink(0x80)),
            ]),
          ),
        );
      },
    );
  }
}

class _PreviewColumn extends StatelessWidget {
  const _PreviewColumn({required this.entry});

  final FileEntry entry;

  @override
  Widget build(BuildContext context) {
    final dim = filesText(context, size: 11.5, color: KlaraColors.of(context).ink(0x8C));
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Expanded(child: FilePreview(entry: entry, compact: true)),
          const SizedBox(height: 10),
          Text(entry.displayName, textAlign: TextAlign.center, style: filesText(context, weight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text('${kindLabel(entry)} · ${formatSize(entry.size)}', style: dim),
          Text('Modified ${formatDate(entry.modified)}', style: dim),
        ],
      ),
    );
  }
}

// ── Gallery ──────────────────────────────────────────────────────────────────

class _GalleryView extends StatefulWidget {
  const _GalleryView({required this.state, required this.focused, required this.hooks});

  final FilesWindowState state;
  final bool focused;
  final _ItemHooks hooks;

  @override
  State<_GalleryView> createState() => _GalleryViewState();
}

class _GalleryViewState extends State<_GalleryView> {
  final ScrollController _strip = ScrollController();
  String? _lastShown;

  static const thumb = 68.0;

  @override
  void dispose() {
    _strip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final entries = s.entries;
    final sel = s.selectedEntries;
    final current = sel.isNotEmpty ? sel.last : (entries.isNotEmpty ? entries.first : null);
    if (current != null && current.path != _lastShown) {
      _lastShown = current.path;
      final i = entries.indexOf(current);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_strip.hasClients || i < 0) return;
        final vw = _strip.position.viewportDimension;
        final target = (i * (thumb + 8) - vw / 2 + thumb / 2).clamp(0.0, _strip.position.maxScrollExtent);
        _strip.animateTo(target, duration: KlaraTokens.medium, curve: Curves.easeOutCubic);
      });
    }
    final renaming = current != null && s.renaming == current.path;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: current == null
              ? const SizedBox()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                  child: Column(children: [
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: KlaraTokens.fast,
                        child: FilePreview(key: ValueKey(current.path), entry: current),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (renaming)
                      RenameField(
                        entry: current,
                        style: filesText(context, weight: FontWeight.w600),
                        onCommit: (n) => widget.hooks.commitRename(current, n),
                        onCancel: widget.hooks.cancelRename,
                      )
                    else
                      Text(current.displayName, style: filesText(context, weight: FontWeight.w600)),
                    Text(
                      '${kindLabel(current)}${current.isDir ? '' : ' · ${formatSize(current.size)}'} · ${formatDate(current.modified)}',
                      style: filesText(context, size: 11.5, color: KlaraColors.of(context).ink(0x8C)),
                    ),
                  ]),
                ),
        ),
        SizedBox(
          height: thumb + 20,
          child: ListView.separated(
            controller: _strip,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final e = entries[i];
              final selected = s.selection.contains(e);
              return widget.hooks.wrap(
                e,
                Container(
                  width: thumb,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected ? (widget.focused ? _selectedBg : const Color(0x66000000)) : const Color(0x00000000),
                      width: 2.5,
                    ),
                  ),
                  child: FileIcon(entry: e, size: thumb - 13),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
