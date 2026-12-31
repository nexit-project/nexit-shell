import 'dart:io';
import 'dart:math' as math;

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_applets/klara_applets.dart';
import 'package:klara_applets/src/services/chime.dart';
import 'package:klara_applets/testing.dart';

Future<void> until(bool Function() test) async {
  for (var i = 0; i < 400 && !test(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(test(), isTrue);
}

void main() {
  late Directory dir;
  late FakeSystem system;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('klara_applets_');
    system = await FakeSystem.start(dir);
  });
  tearDown(() async {
    await system.close();
    dir.deleteSync(recursive: true);
  });

  group('wi-fi', () {
    late FakeNetworkManager nm;
    late NetworkService net;
    Future<void> start({List<String> known = const [], String? connected}) async {
      nm = FakeNetworkManager();
      await nm.start(system, networks: [('Home', 50, 0x100), ('Home', 80, 0x100), ('Cafe', 90, 0), ('New', 70, 0x400), ('Office', 60, 0x200)], known: known, connected: connected);
      net = NetworkService(system.client());
      addTearDown(net.dispose);
      await until(() => net.hasWifi && net.savedNetworks.length == known.length);
    }

    WifiNetwork by(String s) => net.networks.firstWhere((n) => n.ssid == s);

    test('lists each network once, the one in use and known ones first', () async {
      await start(known: ['New'], connected: 'Home');
      expect(net.networks.map((n) => n.ssid), ['Home', 'New', 'Cafe', 'Office']);
      expect(by('Home').connected, isTrue);
      expect(by('New').sae, isTrue);
      expect(by('New').known, isTrue);
      expect(by('Cafe').security, WifiSecurity.open);
      expect(by('Office').security, WifiSecurity.enterprise);
      expect(net.ipAddress, '192.168.1.20');
    });

    test('joins with a password; a wrong one leaves nothing behind', () async {
      await start();
      await expectLater(net.connect(by('Home')), throwsA(isA<PasswordNeeded>()));
      await expectLater(net.connect(by('Home'), password: 'wrong one'), throwsA(isA<PasswordNeeded>()));
      expect(nm.saved, isEmpty);
      await net.connect(by('Home'), password: 'right password');
      await until(() => by('Home').connected && by('Home').known);
      final sent = nm.manager.calls.last.values.first.asDict()[const DBusString('802-11-wireless-security')]!.asStringVariantDict();
      expect(sent['key-mgmt'], const DBusString('wpa-psk'));
      await net.connect(by('New'), password: 'right password');
      expect(nm.manager.calls.last.values.first.asDict()[const DBusString('802-11-wireless-security')]!.asStringVariantDict()['key-mgmt'], const DBusString('sae'));
    });

    test('a new password for a known network keeps its other settings', () async {
      await start(known: ['Home']);
      await net.connect(by('Home'), password: 'right password');
      final s = nm.saved.values.first.calls.firstWhere((c) => c.name == 'Update').values.first.asDict();
      expect(s[const DBusString('ipv4')]!.asStringVariantDict()['method'], const DBusString('manual'));
    });

    test('off, disconnect, forget, hidden', () async {
      await start(known: ['Home'], connected: 'Home');
      await net.disconnect();
      await until(() => !by('Home').connected);
      await net.forget('Home');
      await until(() => net.savedNetworks.isEmpty);
      await net.connectHidden('Secret', password: 'right password');
      await until(() => net.savedNetworks.contains('Secret'));
      await net.setEnabled(false);
      await until(() => !net.enabled);
      expect(net.networks, isEmpty);
    });

    test('follows NetworkManager when it goes away', () async {
      await start();
      await nm.client.close();
      await until(() => !net.running);
      expect(net.hasWifi, isFalse);
    });
  });

  test('bluetooth: list, pair with a code, battery, forget, off', () async {
    final bluez = FakeBluez();
    await bluez.start(system, nearby: [('Buds', 'audio-headset', true, true, 60), ('Keys', 'input-keyboard', false, false, null), ('', 'phone', false, false, null)]);
    final bt = BluetoothService(system.client());
    addTearDown(bt.dispose);
    await until(() => bt.hasAdapter && bluez.client.ownedNames.isNotEmpty);
    expect(bt.devices.map((d) => d.name), ['Buds', 'Keys']);
    expect(bt.devices.first.battery, 0.6);
    await bt.startScan();
    await until(() => bt.discovering);
    // The agent registers on its own.
    await until(() => bt.enabled);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final refused = bt.connect(bt.devices.last);
    await until(() => bt.question != null);
    expect((bt.question!.kind, bt.question!.device, bt.question!.code), (PairingKind.confirm, 'Keys', '123456'));
    bt.question!.answer(null);
    await expectLater(refused, throwsA(isA<AppletException>().having((e) => e.message, 'message', 'Pairing was cancelled.')));
    expect(bt.question, isNull);

    final paired = bt.connect(bt.devices.last);
    await until(() => bt.question != null);
    bt.question!.answer('yes');
    await paired;
    await until(() => bt.devices.where((d) => d.connected).length == 2);
    await bt.forget(bt.devices.firstWhere((d) => d.name == 'Keys'));
    await until(() => bt.devices.length == 1);
    await bt.setEnabled(false);
    await until(() => !bt.enabled);
  });

  test('brightness: picks the firmware interface, sends the latest level', () async {
    void make(String n, String type, int max, int now) {
      final d = Directory('${dir.path}/bl/$n')..createSync(recursive: true);
      for (final (f, v) in [('type', type), ('max_brightness', '$max'), ('brightness', '$now')]) {
        File('${d.path}/$f').writeAsStringSync('$v\n');
      }
    }

    make('intel', 'raw', 1000, 1000);
    make('acpi', 'firmware', 200, 100);
    final session = FakeObject('/org/freedesktop/login1/session/auto', {});
    session.onCall = (c) {
      File('${dir.path}/bl/${c.values[1].asString()}/brightness').writeAsStringSync('${c.values[2].asUint32()}');
      return null;
    };
    await system.service('org.freedesktop.login1', [session]);
    final b = BrightnessService(system.client(), sysfs: '${dir.path}/bl', poll: const Duration(milliseconds: 20));
    addTearDown(b.dispose);
    expect(b.level, 0.5);
    await Future.wait([for (var i = 0; i <= 10; i++) b.setLevel(i / 10)]);
    expect(session.calls.last.values[2], const DBusUint32(200));
    expect(session.calls.length, lessThan(5));
    await b.setLevel(0);
    expect(session.calls.last.values[2], const DBusUint32(2)); // never dark
    File('${dir.path}/bl/acpi/brightness').writeAsStringSync('50');
    await until(() => b.level == 0.25);
  });

  test('monitors: the right bus, the latest level, retries, and those that cannot', () async {
    final drm = '${dir.path}/drm';
    void connector(String n, {String? bus, String? ddc, String status = 'connected'}) {
      final d = Directory('$drm/$n')..createSync(recursive: true);
      File('${d.path}/status').writeAsStringSync('$status\n');
      if (bus != null) Directory('${d.path}/$bus').createSync();
      if (ddc != null) Link('${d.path}/ddc').createSync((Directory('${dir.path}/$ddc')..createSync()).path);
    }

    connector('card0-DP-1', bus: 'i2c-9', status: 'disconnected'); // of another card
    connector('card1-DP-1', bus: 'i2c-5', ddc: 'i2c-1');
    connector('card1-HDMI-A-1', ddc: 'i2c-2');
    connector('card1-DP-2'); // the driver says nothing
    connector('card1-DP-3', bus: 'i2c-7');
    connector('card1-eDP-1', bus: 'i2c-8');
    final asked = <String>[];
    final has = {'5': 50, '2': 20, '4': 75};
    var late = 1;
    Future<ProcessResult> run(List<String> a) async {
      asked.add(a.join(' '));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      ProcessResult said(String s, [int code = 0]) => ProcessResult(1, code, s, '');
      if (a.first == 'detect') return said('Display 1\n   I2C bus:          /dev/i2c-5\n   DRM connector:    card1-DP-1\nDisplay 2\n   I2C bus:          /dev/i2c-4\n   DRM connector:    card1-DP-2\n');
      final bus = a[1], max = bus == '2' ? 80 : 100;
      if (a[2] == 'setvcp') {
        has[bus] = int.parse(a[4]);
        return said('');
      }
      if (bus == '7' || (bus == '2' && late-- > 0)) return said('VCP 10 ERR\n', 1);
      return said('VCP 10 C ${has[bus]} $max\n');
    }

    final d = DisplayService(configure: (_) async => true, file: File('${dir.path}/displays.json'));
    addTearDown(d.dispose);
    final m = MonitorService(d, run: run, sysfs: drm, patience: const [Duration(milliseconds: 10)]);
    addTearDown(m.dispose);
    void connected(List<String> names) => d.screensChanged({
          'screens': [for (final n in names) {'name': n, 'monitor': 'M $n', 'builtIn': n.startsWith('eDP'), 'on': true, 'w': 100, 'h': 100}],
        });
    connected(['eDP-1', 'DP-1', 'HDMI-A-1', 'DP-2', 'DP-3']);
    Display named(String n) => d.displays.firstWhere((x) => x.name == n);
    await until(() => m.controlled.length == 3 && m.reach(named('DP-3')) == MonitorReach.noAnswer);
    expect([for (final n in ['DP-1', 'HDMI-A-1', 'DP-2']) m.level(named(n))], [0.5, 0.25, 0.75]);
    expect(m.reach(named('eDP-1')), isNull);

    asked.clear();
    await Future.wait([for (var i = 0; i <= 20; i++) m.setLevel(named('HDMI-A-1'), i / 20)]);
    await until(() => has['2'] == 80);
    expect(asked.length, lessThan(5));
    expect(asked.last, '--bus 2 setvcp 10 80 --noverify');
    has['5'] = 10; // with its own buttons
    await m.refresh();
    expect(m.level(named('DP-1')), 0.1);

    connected(['eDP-1', 'DP-1']);
    expect(m.controlled, hasLength(1));

    final none = MonitorService(d, run: (_) async => throw const ProcessException('ddcutil', []), sysfs: drm);
    addTearDown(none.dispose);
    await until(() => none.reach(named('DP-1')) == MonitorReach.noProgram);
  });

  test('battery from the kernel, then from UPower once it runs', () async {
    final bat = Directory('${dir.path}/ps/BAT1')..createSync(recursive: true);
    final ac = Directory('${dir.path}/ps/AC')..createSync();
    for (final (f, v) in [('type', 'Battery'), ('capacity', '40'), ('status', 'Discharging'), ('energy_now', '30000'), ('energy_full', '75000'), ('power_now', '15000')]) {
      File('${bat.path}/$f').writeAsStringSync(v);
    }
    File('${ac.path}/type').writeAsStringSync('Mains');
    File('${ac.path}/online').writeAsStringSync('0');
    final p = PowerService(system.client(), sysfs: '${dir.path}/ps');
    addTearDown(p.dispose);
    expect((p.level, p.pluggedIn, p.left), (0.4, false, const Duration(hours: 2)));
    await system.service('org.freedesktop.UPower', [
      FakeObject('/org/freedesktop/UPower', {'org.freedesktop.UPower': {'OnBattery': const DBusBoolean(false)}}),
      FakeObject('/org/freedesktop/UPower/devices/DisplayDevice', {
        'org.freedesktop.UPower.Device': {'IsPresent': const DBusBoolean(true), 'Percentage': const DBusDouble(55), 'State': const DBusUint32(1), 'TimeToFull': const DBusInt64(5400)},
      }),
    ]);
    await until(() => p.level == 0.55);
    expect((p.charging, p.pluggedIn, p.left), (true, true, const Duration(minutes: 90)));
  });

  test('time: zone and automatic; survives the service going idle', () async {
    final td = FakeObject('/org/freedesktop/timedate1', {
      'org.freedesktop.timedate1': {'Timezone': const DBusString('Europe/Sofia'), 'NTP': const DBusBoolean(true), 'CanNTP': const DBusBoolean(true)},
    });
    td.onCall = (c) => switch (c.name) {
          'SetNTP' => () async {
              td.props['org.freedesktop.timedate1']!['NTP'] = c.values.first; // silently, as timedated does
              return DBusMethodSuccessResponse();
            }(),
          'ListTimezones' => Future.value(DBusMethodSuccessResponse([DBusArray.string(['Europe/Paris', 'Europe/Sofia'])])),
          _ => null,
        };
    final service = await system.service('org.freedesktop.timedate1', [td]);
    final t = TimeService(system.client());
    addTearDown(t.dispose);
    await until(() => t.canSet);
    expect((t.zone, t.automatic), ('Europe/Sofia', true));
    expect(await t.zones(), hasLength(2));
    await t.setAutomatic(false);
    await until(() => !t.automatic);
    await service.releaseName('org.freedesktop.timedate1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(t.canSet, isTrue);
  });

  test('sound: reads a real server, if there is one', () async {
    if (!FileSystemEntity.isFileSync(AudioService.defaultSocket()) && FileStat.statSync(AudioService.defaultSocket()).type == FileSystemEntityType.notFound) {
      return markTestSkipped('no sound server here');
    }
    final a = AudioService();
    addTearDown(a.dispose);
    await until(() => a.running);
    // ignore: avoid_print
    print('outputs: ${[for (final d in a.outputs) '${d.description} ${d.level}']}; inputs: ${[for (final d in a.inputs) d.description]}');
    expect(a.outputs, isNotEmpty);
    final d = a.output!;
    // The level it has already: nothing is heard, and the answer is checked.
    await a.setLevel(d, d.level);
    await a.setMuted(d, d.muted);
    expect(a.output!.level, closeTo(d.level, 0.01));
    // Sent once, played twice, both without being heard.
    expect(await a.playChime(level: 0), isTrue);
    expect(await a.playChime(level: 0), isTrue);
  });

  test('the sound of a notification starts and ends in silence, and is not too loud', () {
    final s = chime();
    expect((s.first, s.last.abs() < 20), (0, true));
    final loudest = s.fold(0, (a, b) => math.max(a, b.abs()));
    expect(loudest, inInclusiveRange(4000, 16000));
  });

  group('vpn', () {
    const key = 'YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU=';
    const file = '''
[Interface]
PrivateKey = $key
Address = 10.8.0.2/24, fd00::2/64
DNS = 10.8.0.1, fd00::1, home.lan
MTU = 1380
PostUp = rm -rf /

[Peer] # the server
PublicKey = $key
PresharedKey = $key
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = vpn.example.org:51820
PersistentKeepalive = 25
''';
    late FakeNetworkManager nm;
    late NetworkService net;
    late VpnService vpn;
    setUp(() async {
      nm = FakeNetworkManager();
      await nm.start(system);
      net = NetworkService(system.client());
      vpn = VpnService(net.mirror, user: 'ana');
      addTearDown(net.dispose);
      addTearDown(vpn.dispose);
      await until(() => vpn.running && nm.agent != null);
    });
    Future<VpnConnection> work([Map<String, String> data = const {'password-flags': '1', 'cert-pass-flags': '4'}]) async {
      await nm.addVpn({
        'connection': {'id': const DBusString('Work'), 'type': const DBusString('vpn')},
        'vpn': {'service-type': const DBusString('org.freedesktop.NetworkManager.openvpn'), 'data': DBusDict(DBusSignature('s'), DBusSignature('s'), {for (final e in data.entries) DBusString(e.key): DBusString(e.value)})},
      });
      await until(() => vpn.connections.isNotEmpty);
      return vpn.connections.single;
    }

    test('a WireGuard file: added, on, off, removed', () async {
      final f = File('${dir.path}/My home VPN with a name.conf')..writeAsStringSync(file);
      await vpn.import(f.path);
      await until(() => vpn.connections.length == 1);
      var c = vpn.connections.single;
      expect((c.name, c.kind, c.interface, c.state), ('My home VPN with a name', 'WireGuard', 'MyhomeVPNwithan', VpnState.off));
      final s = nm.settings.calls.single.values.first.asDict().map((k, v) => MapEntry(k.asString(), v.asStringVariantDict()));
      expect(s['connection']!['autoconnect'], const DBusBoolean(false));
      expect(s['connection']!['permissions'], DBusArray.string(const ['user:ana:']));
      expect(s['ipv4']!['dns']!.asUint32Array().single, 0x0100080a);
      expect(s['ipv6']!['method'], const DBusString('manual'));
      final peer = s['wireguard']!['peers']!.asArray().single.asStringVariantDict();
      expect((peer['endpoint'], peer['persistent-keepalive']), (const DBusString('vpn.example.org:51820'), const DBusUint32(25)));
      expect(peer['allowed-ips']!.asStringArray(), ['0.0.0.0/0', '::/0']);
      await vpn.import(f.path);
      await until(() => vpn.connections.length == 2);
      expect(vpn.connections.map((c) => c.interface).toSet(), {'MyhomeVPNwithan', 'MyhomeVPNwitha2'});

      await vpn.connect(c);
      c = vpn.connections.firstWhere((x) => x.path == c.path);
      expect(c.state, VpnState.on);
      await vpn.disconnect(c);
      await until(() => vpn.connections.every((c) => c.state == VpnState.off));
      await vpn.remove(c);
      await until(() => vpn.connections.length == 1);
    });

    test('files that are not right say so', () async {
      Future<void> bad(String text, String says) async {
        final f = File('${dir.path}/x.conf')..writeAsStringSync(text);
        await expectLater(vpn.import(f.path), throwsA(isA<AppletException>().having((e) => e.message, 'message', contains(says))));
      }

      await bad('hello', 'not a WireGuard or OpenVPN file');
      await bad(file.replaceFirst('PublicKey = $key', 'PublicKey = abc'), 'public key');
      await bad(file.replaceFirst('10.8.0.2/24', '10.8.0.2/99'), 'not an address');
      await bad(file.split('[Peer]').first, 'no server');
      final odd = File('${dir.path}/odd.ovpn')..writeAsBytesSync([0xff, 0xfe, 0x00]);
      await expectLater(vpn.import(odd.path), throwsA(isA<AppletException>()));
    });

    test('asks for the password; a wrong one is told, cancelling is no error', () async {
      final c = await work();
      final asked = <List<String>>[];
      String? answer;
      vpn.onQuestion = () {
        final q = vpn.question!;
        asked.add([q.name, ...q.keys]);
        q.answer(answer == null ? null : {'password': answer});
      };
      await vpn.connect(c);
      expect(vpn.connections.single.state, VpnState.off);
      answer = 'wrong';
      await expectLater(vpn.connect(c), throwsA(isA<AppletException>().having((e) => e.message, 'message', contains('did not accept'))));
      answer = 'right password';
      await vpn.connect(c);
      expect(vpn.connections.single.state, VpnState.on);
      expect(asked, List.filled(3, ['Work', 'password']));
      expect(vpn.question, isNull);
    });

    test('only NetworkManager may ask for a password', () async {
      final c = await work();
      final other = system.client();
      await expectLater(
        other.callMethod(
          destination: nm.agent,
          path: DBusObjectPath('/org/freedesktop/NetworkManager/SecretAgent'),
          interface: 'org.freedesktop.NetworkManager.SecretAgent',
          name: 'GetSecrets',
          values: [DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), const {}), DBusObjectPath(c.path), const DBusString('vpn'), DBusArray.string(const []), const DBusUint32(5)],
        ),
        throwsA(isA<DBusMethodResponseException>().having((e) => e.errorName, 'name', endsWith('PermissionDenied'))),
      );
      expect(vpn.question, isNull);
    });

    test('what is asked for', () {
      expect(VpnService.wanted(const ['x-vpn-message:Hello', 'challenge-response'], const {}), ['challenge-response']);
      expect(VpnService.wanted(const [], const {'password-flags': '2', 'cert-pass-flags': '1'}), ['password', 'cert-pass']);
      expect(VpnService.wanted(const [], const {'password-flags': '0'}), ['password']);
    });
  });

  group('keyboard', () {
    late List<(String, String, String)> sent;
    late List<int> groups;
    KeyboardService make() => KeyboardService(
          file: File('${dir.path}/keyboard.json'),
          systemDefault: File('${dir.path}/default'),
          configure: ({required layouts, required variants, required options, required rate, required delay}) async {
            sent.add((layouts, variants, options));
            return true;
          },
          select: (g) async => groups.add(g),
        );
    setUp(() {
      sent = [];
      groups = [];
    });

    test('starts with the system\'s layouts; remembers changes', () async {
      File('${dir.path}/default').writeAsStringSync('XKBLAYOUT="us,bg"\nXKBVARIANT=",phonetic"\n');
      var k = make();
      expect(sent.last, ('us,bg', ',phonetic', 'grp:win_space_toggle'));
      k
        ..addSource(const InputSource('de', name: 'German'))
        ..next()
        ..configureKeys(capsKey: CapsKey.escape, switchKey: SwitchKey.altShift);
      expect(sent.last, ('us,bg,de', ',phonetic,', 'grp:alt_shift_toggle,caps:escape'));
      expect(groups.first, 1);
      k.dispose();
      k = make();
      expect((k.active.layout, k.sources.length, k.capsKey), ('bg', 3, CapsKey.escape));
      // The one in use stays in use when the order changes.
      k.moveSource(k.sources[1], -1);
      expect((k.active.layout, k.activeIndex), ('bg', 0));
      k.removeSource(k.active);
      expect(k.sources.map((s) => s.layout), ['us', 'de']);
    });

    test('a source of each window', () {
      File('${dir.path}/default').writeAsStringSync('XKBLAYOUT="us,bg"\n');
      final k = make()..configureKeys(perWindow: true);
      k.windowFocused(1);
      k.groupChanged(1);
      k.windowFocused(2);
      expect(k.active.layout, 'bg'); // new windows go on as before
      k.use(0);
      k.windowFocused(1);
      expect(k.active.layout, 'bg');
      k.windowFocused(2);
      expect(k.active.layout, 'us');
    });

    test('knows the layouts of this computer', () async {
      if (!File('/usr/share/X11/xkb/rules/evdev.xml').existsSync()) return markTestSkipped('no xkb data');
      final all = await make().catalog();
      expect(all, contains(const InputSource('bg', variant: 'bas_phonetic')));
      expect(all.length, greaterThan(300));
    });

    test('a damaged file cannot smuggle in options', () {
      File('${dir.path}/keyboard.json').writeAsStringSync('{"sources":[{"layout":"us,evil"},{"layout":"bg"}]}');
      expect(make().sources.map((s) => s.layout), ['bg']);
    });
  });
}
