import 'package:flutter/widgets.dart';
import 'package:klara_core/klara_core.dart';
import 'package:klara_ui/klara_ui.dart';


sealed class ShellPanel {
  const ShellPanel();
}

/// About [app]; null = about Klara itself.
class AboutPanel extends ShellPanel {
  const AboutPanel([this.app, this.version]);
  final AppEntry? app;

  /// Known for AppImages; Klara's own apps have that of Klara.
  final String? version;
}

class HelpPanel extends ShellPanel {
  const HelpPanel(this.app);
  final AppEntry app;
}

class ForceQuitPanel extends ShellPanel {
  const ForceQuitPanel();
}

/// The panel in the middle of the screen: About, Help or Force Quit.
class ShellPanels extends ChangeNotifier {
  ShellPanels(this.shell);

  final ShellController shell;
  ShellPanel? _current;
  ShellPanel? get current => _current;

  void open(ShellPanel p) => _set(p);
  void close() => _set(null);

  void _set(ShellPanel? p) {
    _current = p;
    shell.setModal(this, p != null);
    notifyListeners();
  }
}

/// Shows [panels] over the desktop. A click beside the panel, Esc or Enter
/// closes it.
class ShellPanelsLayer extends StatelessWidget {
  const ShellPanelsLayer({super.key, required this.panels});

  final ShellPanels panels;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: panels,
        builder: (context, _) {
          final p = panels.current;
          if (p == null) return const SizedBox.shrink();
          return FocusScope(
            key: ObjectKey(p),
            autofocus: true,
            child: Stack(fit: StackFit.expand, children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: panels.close,
                child: const GlassCover(child: ColoredBox(color: Color(0x33000000))),
              ),
              Center(
                // Clicks on the panel stay in it.
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: switch (p) {
                    AboutPanel() => _About(p, onClose: panels.close),
                    HelpPanel(:final app) => _Help(app, onClose: panels.close),
                    ForceQuitPanel() => _ForceQuit(shell: panels.shell, onClose: panels.close),
                  },
                ),
              ),
            ]),
          );
        },
      );
}

class _About extends StatelessWidget {
  const _About(this.panel, {required this.onClose});

  final AboutPanel panel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final app = panel.app;
    // Other people's programs: only what we know about them.
    final ours = app == null || app.about != null;
    final version = ours ? KlaraInfo.version : panel.version ?? '';
    return KlaraSheet(
      solid: true,
      width: 320,
      leading: app == null ? const KlaraLogo(size: 64, color: KlaraTokens.accent) : AppIcon(iconName: app.iconName, size: 72),
      title: app?.name ?? 'Klara Desktop Suite',
      message: app == null ? 'A desktop for Linux.' : app.about,
      onCancel: onClose,
      onSubmit: onClose,
      buttons: [KlaraButton('OK', primary: true, onTap: onClose)],
      child: Column(children: [
        if (version.isNotEmpty) _line(context, 'Version', version),
        if (ours) ...[
          _line(context, 'Author', KlaraInfo.author),
          _line(context, 'Email', KlaraInfo.email),
          _line(context, 'License', KlaraInfo.license),
        ],
      ]),
    );
  }

  Widget _line(BuildContext context, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          SizedBox(width: 70, child: Text(label, textAlign: TextAlign.right, style: uiText(context, size: 12, color: KlaraColors.of(context).muted))),
          const SizedBox(width: 10),
          Expanded(child: Text(value, style: uiText(context, size: 12))),
        ]),
      );
}

class _Help extends StatelessWidget {
  const _Help(this.app, {required this.onClose});

  final AppEntry app;
  final VoidCallback onClose;

  static const _global = [
    ('Apps', 'F4'),
    ('Search apps, settings and files', 'Super+S'),
    ('Clipboard history', 'Shift+Super+V'),
    ('Overview of all windows', 'F3'),
    ('Windows of this app', 'Ctrl+Down'),
    ('Switch windows', 'Alt+Tab'),
    ('Window to a side or corner', 'Super+Arrows'),
    ('Previous or next workspace', 'Ctrl+Left, Ctrl+Right'),
    ('Dark mode', 'Ctrl+Super+D'),
    ('Force Quit', 'Alt+Super+Esc'),
    ('Lock Screen', 'Ctrl+Super+Q'),
    ('Log Out', 'Shift+Super+Q'),
  ];

  @override
  Widget build(BuildContext context) => KlaraSheet(
        solid: true,
        width: 420,
        title: 'Klara Help',
        message: 'Super is the key with the logo, between Ctrl and Alt.',
        onCancel: onClose,
        onSubmit: onClose,
        buttons: [KlaraButton('OK', primary: true, onTap: onClose)],
        child: SizedBox(
          height: 360,
          child: ListView(children: [
            _head(context, 'Everywhere'),
            for (final (label, keys) in _global) _line(context, label, keys),
            // The menus of other programs are inside their windows.
            if (app.about != null) ...[
              _head(context, app.name),
              for (final m in app.menus)
                for (final e in m.items)
                  if (e case MenuAction(:final label, shortcut: final keys?, enabled: true)) _line(context, label, keys),
            ],
          ]),
        ),
      );

  Widget _head(BuildContext context, String s) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(s, style: uiText(context, weight: FontWeight.w700)));
  Widget _line(BuildContext context, String label, String keys) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: uiText(context, size: 12))),
          Text.rich(symbolText(keys), style: uiText(context, size: 12, color: KlaraColors.of(context).muted)),
          const SizedBox(width: 8),
        ]),
      );
}

class _ForceQuit extends StatefulWidget {
  const _ForceQuit({required this.shell, required this.onClose});

  final ShellController shell;
  final VoidCallback onClose;

  @override
  State<_ForceQuit> createState() => _ForceQuitState();
}

class _ForceQuitState extends State<_ForceQuit> {
  String? _picked;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.shell,
        builder: (context, _) {
          final apps = [
            for (final id in widget.shell.runningApps.keys)
              if (widget.shell.appById(id) case final a? when !a.persistent) a,
          ];
          final picked = apps.any((a) => a.id == _picked) ? _picked : null;
          return KlaraSheet(
            solid: true,
            title: 'Force Quit Applications',
            message: 'If an app does not respond, choose it and click Force Quit. Unsaved changes are lost.',
            onCancel: widget.onClose,
            buttons: [
              KlaraButton('Close', onTap: widget.onClose),
              KlaraButton('Force Quit', primary: true, onTap: picked == null ? null : () => widget.shell.forceQuit(picked)),
            ],
            child: Container(
              height: 200,
              decoration: BoxDecoration(color: KlaraColors.of(context).field, borderRadius: BorderRadius.circular(8), border: Border.all(color: KlaraColors.of(context).ink(0x1F))),
              child: apps.isEmpty
                  ? Center(child: Text('No apps are running.', style: uiText(context, color: KlaraColors.of(context).muted)))
                  : ListView(padding: const EdgeInsets.all(4), children: [
                      for (final a in apps)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _picked = a.id),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(color: a.id == picked ? KlaraTokens.accent : null, borderRadius: BorderRadius.circular(5)),
                            child: Row(children: [
                              AppIcon(iconName: a.iconName, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: uiText(context, color: a.id == picked ? const Color(0xFFFFFFFF) : KlaraColors.of(context).ink(0xE0))),
                              ),
                            ]),
                          ),
                        ),
                    ]),
            ),
          );
        },
      );
}
