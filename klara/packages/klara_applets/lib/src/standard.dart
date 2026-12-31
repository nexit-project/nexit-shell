import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/services.dart';

import 'applets/appearance.dart';
import 'applets/battery.dart';
import 'applets/bluetooth.dart';
import 'applets/brightness.dart';
import 'applets/clock.dart';
import 'applets/night_light.dart';
import 'applets/quick_settings.dart';
import 'applets/keyboard.dart';
import 'applets/sound.dart';
import 'applets/vpn.dart';
import 'applets/wifi.dart';
import 'host.dart';
import 'services/audio.dart';
import 'services/bluetooth.dart';
import 'services/brightness.dart';
import 'services/disks.dart';
import 'services/displays.dart';
import 'services/keyboard.dart';
import 'services/monitors.dart';
import 'services/network.dart';
import 'services/night_light.dart';
import 'services/pointer.dart';
import 'services/power.dart';
import 'services/time.dart';
import 'services/vpn.dart';

/// The applets Klara comes with, and the services behind them.
class KlaraApplets {
  KlaraApplets({required this.keyboard, required this.pointer, this.displays, NightLightService? nightLight, DdcRun? ddc, DBusClient? system, AudioService? audio, this.pickVpnFile, File? file})
      : _ddc = ddc,
        _bus = system ?? DBusClient.system(introspectable: false),
        nightLight = nightLight ?? NightLightService() {
    this.audio = audio ?? AudioService();
    host = AppletHost([battery, bluetooth, wifi, vpn, sound, brightness, night, input, appearance, quickSettings, clock], file: file);
  }

  final DBusClient _bus;
  final DdcRun? _ddc;
  final KeyboardService keyboard;
  final PointerService pointer;
  final NightLightService nightLight;

  /// Lets the person choose the file of a VPN.
  final Future<String?> Function()? pickVpnFile;

  /// Null in a window of another desktop.
  final DisplayService? displays;
  late final AudioService audio;
  late final NetworkService _network = NetworkService(_bus);
  late final VpnService _vpn = VpnService(_network.mirror);
  late final BluetoothService _bluetooth = BluetoothService(_bus);
  late final BrightnessService _brightness = BrightnessService(_bus);
  late final MonitorService? monitors = switch (displays) { final d? => MonitorService(d, run: _ddc), _ => null };
  late final PowerService _power = PowerService(_bus);
  late final TimeService _time = TimeService(_bus);
  late final DiskService disks = DiskService(_bus);

  late final wifi = WifiApplet(_network);
  late final vpn = VpnApplet(_vpn, pickFile: pickVpnFile);
  late final bluetooth = BluetoothApplet(_bluetooth);
  late final sound = SoundApplet(audio);
  late final brightness = BrightnessApplet(_brightness,
      displays: displays,
      monitors: monitors,
      scale: switch (displays) {
        final d? => DisplayScale(read: () => d.primary?.scale ?? 1, write: d.setScale),
        _ => null,
      });
  late final night = NightLightApplet(nightLight);
  late final battery = BatteryApplet(_power);
  late final input = KeyboardApplet(keyboard);
  late final clock = ClockApplet(_time);
  final appearance = AppearanceApplet();
  final quickSettings = QuickSettingsApplet();

  late final AppletHost host;

  /// Volume and brightness keys. True when [e] was one.
  bool handleKey(KeyEvent e) {
    final VoidCallback? act = switch (e.logicalKey) {
      LogicalKeyboardKey.audioVolumeUp => () => sound.step(1),
      LogicalKeyboardKey.audioVolumeDown => () => sound.step(-1),
      LogicalKeyboardKey.brightnessUp => () => brightness.step(1),
      LogicalKeyboardKey.brightnessDown => () => brightness.step(-1),
      LogicalKeyboardKey.audioVolumeMute => () {
          if (e is! KeyDownEvent || !sound.available) return;
          final on = sound.muted;
          sound.toggleMuted();
          host.showLevel(on ? sound.glyphFor(audio.output!.level) : sound.glyphFor(0), on ? audio.output!.level : 0);
        },
      LogicalKeyboardKey.microphoneVolumeMute => () {
          final mic = audio.input;
          if (e is KeyDownEvent && mic != null) sound.run(() => audio.setMuted(mic, !mic.muted, input: true));
        },
      _ => null,
    };
    if (act == null) return false;
    if (e is! KeyUpEvent) act();
    return true;
  }

  Future<void> dispose() async {
    host.dispose(); // the applets with it
    for (final s in [_vpn, _network, _bluetooth, _brightness, _power, _time, disks, audio, keyboard, pointer, nightLight, ?monitors, ?displays]) {
      s.dispose();
    }
    await _bus.close();
  }
}
