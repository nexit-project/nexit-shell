import 'package:flutter/widgets.dart';
import 'package:klara_ui/klara_ui.dart';

import '../applet.dart';
import '../glyphs.dart';
import '../panel.dart';
import '../services/vpn.dart';

class VpnApplet extends AppletBase {
  VpnApplet(this.vpn, {this.pickFile}) : super([vpn]) {
    vpn.onQuestion = () {
      if (!isOpen) host.openPanel(id);
    };
  }

  final VpnService vpn;

  /// Lets the person choose a file; null = there is no way to.
  final Future<String?> Function()? pickFile;

  /// The one shown in detail.
  String? _details;

  @override
  String get id => 'vpn';
  @override
  String get name => 'VPN';
  @override
  AppletShow get defaultShow => AppletShow.whenActive;
  @override
  bool get available => vpn.running;
  @override
  String? get unavailableReason => 'NetworkManager is not running.';
  @override
  bool get active => vpn.question != null || _on.isNotEmpty;
  @override
  String? get settingsPage => 'vpn';
  // Of no use before there is one; the first is added in Klara Settings.
  @override
  bool get hasTile => vpn.connections.isNotEmpty;

  Iterable<VpnConnection> get _on => vpn.connections.where((c) => c.state != VpnState.off);

  String get status {
    final on = _on.toList();
    if (on.isEmpty) return 'Off';
    return on.any((c) => c.state == VpnState.connecting) ? 'Connecting…' : on.map((c) => c.name).join(', ');
  }

  Future<void> toggle(VpnConnection c) {
    if (c.state != VpnState.off) return run(() => vpn.disconnect(c));
    setPref('last', c.name);
    return run(() => vpn.connect(c));
  }

  /// From the tile: all off, or the one used last on.
  Future<void> toggleAny() async {
    final on = _on.toList(), all = vpn.connections;
    if (on.isNotEmpty) {
      await run(() => Future.wait(on.map(vpn.disconnect)));
      return;
    }
    if (all.isEmpty) return;
    final last = pref('last', '');
    await toggle(all.where((c) => c.name == last).firstOrNull ?? all.first);
  }

  Future<void> add() async {
    final path = await pickFile?.call();
    if (path == null) return;
    if (!isOpen) {
      // To show it, or what went wrong. A panel forgets old errors as it opens.
      host.openPanel(id);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    await run(() => vpn.import(path));
  }

  @override
  void onClosed() {
    super.onClosed();
    _details = null;
  }

  @override
  Widget buildIcon(BuildContext context, AppletStyle style) => GlyphIcon(AppletGlyph.vpn, color: style.color);

  @override
  Widget buildTile(BuildContext context, VoidCallback open) =>
      PanelTile(glyph: AppletGlyph.vpn, on: _on.isNotEmpty, title: name, subtitle: status, onToggle: toggleAny, onOpen: open);

  @override
  Widget buildContent(BuildContext context, VoidCallback close) {
    final all = vpn.connections, q = vpn.question;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (q != null) VpnQuestionView(key: ObjectKey(q), question: q),
      for (final c in all) ...[
        PanelRow(
          glyph: AppletGlyph.vpn,
          on: c.state == VpnState.on,
          title: c.name,
          subtitle: switch (c.state) { VpnState.on => 'Connected', VpnState.connecting => 'Connecting…', VpnState.off => c.kind },
          onTap: () => toggle(c),
          trailing: PanelButton('…', onTap: () {
            _details = _details == c.path ? null : c.path;
            changed();
          }),
        ),
        if (_details == c.path)
          Padding(
            padding: const EdgeInsets.fromLTRB(44, 0, 9, 8),
            child: Row(children: [
              PanelButton('Remove This VPN', onTap: () => run(() => vpn.remove(c))),
            ]),
          ),
      ],
      if (all.isEmpty) const PanelNote('There is no VPN yet. Add one from the file your company or provider gave you: .conf for WireGuard, .ovpn for OpenVPN.'),
      if (pickFile != null)
        PanelRow(
          title: 'Add from a File…',
          onTap: () {
            close();
            add();
          },
        ),
    ]);
  }
}

/// The passwords a VPN wants.
class VpnQuestionView extends StatefulWidget {
  const VpnQuestionView({super.key, required this.question});

  final VpnQuestion question;

  @override
  State<VpnQuestionView> createState() => _VpnQuestionViewState();
}

class _VpnQuestionViewState extends State<VpnQuestionView> {
  late final Map<String, TextEditingController> _fields = {for (final k in widget.question.keys) k: TextEditingController()};

  bool get _ready => _fields.values.every((f) => f.text.isNotEmpty);

  void _connect() {
    if (_ready) widget.question.answer({for (final e in _fields.entries) e.key: e.value.text});
  }

  @override
  void dispose() {
    for (final f in _fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PanelColors.of(context), q = widget.question;
    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 4, 9, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(q.message ?? (q.again ? '“${q.name}” did not accept that. Try again.' : '“${q.name}” needs a password.'), style: c.style()),
        for (final (i, MapEntry(:key, :value)) in _fields.entries.indexed) ...[
          const SizedBox(height: 7),
          KlaraField(controller: value, placeholder: VpnQuestion.label(key), obscure: true, autofocus: i == 0, onChanged: (_) => setState(() {}), onSubmitted: (_) => _connect()),
        ],
        const SizedBox(height: 7),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          PanelButton('Cancel', onTap: () => q.answer(null)),
          const SizedBox(width: 6),
          PanelButton('Connect', primary: true, onTap: _ready ? _connect : null),
        ]),
      ]),
    );
  }
}
