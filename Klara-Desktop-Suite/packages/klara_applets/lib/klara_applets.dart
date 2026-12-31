/// Klara Applets: the items on the right of the Pane.
///
/// An [Applet] is the contract the Pane, Quick Settings and Klara Settings
/// work with; [AppletBase] holds what all applets share; each applet adds its
/// own behaviour; [AppletHost] owns them, their order and what is remembered.
library;

export 'src/applet.dart';
export 'src/applets/appearance.dart';
export 'src/applets/battery.dart';
export 'src/applets/bluetooth.dart';
export 'src/applets/brightness.dart';
export 'src/applets/clock.dart';
export 'src/applets/night_light.dart';
export 'src/applets/quick_settings.dart';
export 'src/applets/keyboard.dart';
export 'src/applets/sound.dart';
export 'src/applets/vpn.dart';
export 'src/applets/wifi.dart';
export 'src/glyphs.dart';
export 'src/host.dart';
export 'src/hud.dart';
export 'src/pages/displays_page.dart';
export 'src/pages/pointer_page.dart';
export 'src/panel.dart';
export 'src/services/audio.dart';
export 'src/services/bluetooth.dart';
export 'src/services/brightness.dart';
export 'src/services/bus.dart';
export 'src/services/config_file.dart';
export 'src/services/disks.dart';
export 'src/services/displays.dart';
export 'src/services/keyboard.dart';
export 'src/services/monitors.dart';
export 'src/services/network.dart';
export 'src/services/night_light.dart';
export 'src/services/pointer.dart';
export 'src/services/power.dart';
export 'src/services/time.dart';
export 'src/services/vpn.dart';
export 'src/services/wireguard.dart';
export 'src/settings.dart';
export 'src/standard.dart';
