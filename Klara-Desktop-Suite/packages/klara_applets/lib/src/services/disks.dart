import 'dart:async';
import 'dart:convert';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:klara_core/klara_core.dart';

import '../applet.dart';
import 'bus.dart';

/// USB sticks, cards, external disks and discs, by UDisks2. New ones are
/// mounted at once; not while [paused] (the screen is locked, or another
/// desktop does it), but after.
class DiskService extends ChangeNotifier implements DiskSource {
  DiskService(DBusClient client) : _bus = BusMirror(client, _name, root: '/org/freedesktop/UDisks2') {
    _bus.addListener(_changed);
  }

  static const _name = 'org.freedesktop.UDisks2';
  static const _block = '$_name.Block', _fs = '$_name.Filesystem', _drive = '$_name.Drive';

  final BusMirror _bus;

  /// A disk that was just plugged in has been mounted there.
  void Function(Volume v)? onMounted;

  /// Seen already: mounted once, or ejected by the person since.
  final Set<String> _seen = {};
  bool _disposed = false;

  bool get available => _bus.running;

  bool _paused = true;
  bool get paused => _paused;
  set paused(bool v) {
    if (v == _paused) return;
    _paused = v;
    _mountNew();
  }

  Props? _driveOf(String device) {
    final path = _bus.props(device, _block).path('Drive');
    return path == null ? null : _bus.props(path, _drive);
  }

  static List<String> _mountPoints(Props? fs) => switch (fs?['MountPoints']) {
        final DBusArray a => [for (final p in a.children) _bytes(p)],
        _ => const [],
      };

  /// A path is a byte string that ends in a zero.
  static String _bytes(DBusValue v) => utf8.decode([for (final b in v.asByteArray()) if (b != 0) b], allowMalformed: true);

  /// Comes from outside; the disks of the computer itself do not.
  bool _external(String device) {
    final b = _bus.props(device, _block);
    if (b.flag('HintIgnore') || b.flag('HintSystem')) return false;
    return _driveOf(device) != null || b.flag('HintAuto');
  }

  Iterable<String> get _devices => _bus.having(_fs).where(_external);

  Volume _volume(String device) {
    final b = _bus.props(device, _block), d = _driveOf(device);
    final model = [d.text('Vendor'), d.text('Model')].where((s) => s.isNotEmpty).join(' ');
    final label = b.text('HintName').isNotEmpty ? b.text('HintName') : b.text('IdLabel');
    final size = formatSize(b.number('Size')?.toInt() ?? 0);
    return Volume(
      label.isNotEmpty ? label : (model.isNotEmpty ? model : '$size disk'),
      _mountPoints(_bus.props(device, _fs)).firstOrNull ?? '',

      removable: true,
      device: device,
    );
  }

  @override
  List<Volume> get volumes => [for (final d in _devices) _volume(d)]..sort((a, b) => a.device!.compareTo(b.device!));

  void _changed() {
    _seen.removeWhere((d) => _bus.props(d, _fs) == null);
    _mountNew();
    notifyListeners();
  }

  void _mountNew() {
    if (_paused || _disposed) return;
    for (final d in _devices.toList()) {
      if (!_seen.add(d) || !_bus.props(d, _block).flag('HintAuto') || _volume(d).mounted) continue;
      _mount(d).then((path) {
        final v = _volume(d);
        if (!_disposed) onMounted?.call(Volume(v.name, path, icon: v.icon, removable: true, device: d));
      }, onError: (Object e) => debugPrint('[Disks] $d: $e'));
    }
  }

  static final _options = DBusDict.stringVariant(const {});

  Future<String> _mount(String device) async {
    try {
      final r = await _bus.call(device, _fs, 'Mount', [_options], true);
      return r.first.asString();
    } on DBusMethodResponseException catch (e) {
      if (e.errorName.endsWith('.AlreadyMounted')) {
        if (_volume(device) case final v when v.mounted) return v.path;
      }
      throw AppletException(_words(e, _volume(device).name));
    } on DBusClosedException {
      throw const AppletException('The disk service is not running.');
    }
  }

  static String _words(DBusMethodResponseException e, String name) => switch (e.errorName.split('.').last) {
        'DeviceBusy' => '“$name” is in use. Close the files and programs that use it, then try again.',
        'NotAuthorized' || 'NotAuthorizedCanObtain' || 'NotAuthorizedDismissed' => 'You are not allowed to do that with “$name”.',
        _ => e.response.values.firstOrNull is DBusString ? e.response.values.first.asString() : 'That did not work with “$name”.',
      };

  @override
  Future<String> mount(Volume v) => v.mounted ? Future.value(v.path) : _mount(v.device!);

  @override
  Future<void> eject(Volume v) async {
    final device = v.device!;
    final drive = _bus.props(device, _block).path('Drive');
    // The whole disk goes, with all its partitions.
    final all = drive == null ? [device] : [for (final d in _devices) if (_bus.props(d, _block).path('Drive') == drive) d];
    _seen.addAll(all);
    try {
      for (final d in all) {
        if (_volume(d).mounted) await _bus.call(d, _fs, 'Unmount', [_options], true);
      }
    } on DBusMethodResponseException catch (e) {
      throw AppletException(_words(e, v.name));
    } on DBusClosedException {
      throw const AppletException('The disk service is not running.');
    }
    if (drive == null) return;
    // It is safe to unplug by now; the rest is a courtesy.
    final p = _bus.props(drive, _drive);
    try {
      if (p.flag('Ejectable')) {
        await _bus.call(drive, _drive, 'Eject', [_options], true);
      } else if (p.flag('CanPowerOff')) {
        await _bus.call(drive, _drive, 'PowerOff', [_options], true);
      }
    } on Object catch (e) {
      debugPrint('[Disks] $drive: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _bus.dispose();
    super.dispose();
  }
}
