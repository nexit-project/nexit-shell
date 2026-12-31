import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';

import '../applet.dart';

/// A file of `wg-quick`, as settings for NetworkManager. Commands in it
/// (PostUp and the like) are not run.
class WireGuardFile {
  WireGuardFile._(this._interface, this._peers);

  final Map<String, List<String>> _interface;
  final List<Map<String, List<String>>> _peers;

  static bool looksLike(String text) => RegExp(r'^\s*\[interface\]', caseSensitive: false, multiLine: true).hasMatch(text) && RegExp(r'^\s*privatekey\s*=', caseSensitive: false, multiLine: true).hasMatch(text);

  /// Throws an [AppletException] that says what is wrong.
  static WireGuardFile parse(String text) {
    final interface = <String, List<String>>{};
    final peers = <Map<String, List<String>>>[];
    Map<String, List<String>>? section;
    for (final (i, raw) in const LineSplitter().convert(text).indexed) {
      final line = raw.split('#').first.trim();
      if (line.isEmpty) continue;
      final at = line.indexOf('=');
      switch (line.toLowerCase()) {
        case '[interface]':
          section = interface;
        case '[peer]':
          peers.add(section = {});
        case _ when at > 0 && section != null:
          (section[line.substring(0, at).trim().toLowerCase()] ??= []).add(line.substring(at + 1).trim());
        default:
          throw AppletException('Line ${i + 1} of the file is not WireGuard.');
      }
    }
    final f = WireGuardFile._(interface, peers);
    _key(f._one(interface, 'privatekey'), 'private key');
    if (peers.isEmpty) throw const AppletException('The file names no server.');
    return f;
  }

  String? _one(Map<String, List<String>> s, String key) => s[key]?.last;
  Iterable<String> _all(Map<String, List<String>> s, String key) => (s[key] ?? const []).expand((v) => v.split(',')).map((v) => v.trim()).where((v) => v.isNotEmpty);

  static DBusString _key(String? v, String what) {
    try {
      if (v != null && base64.decode(v).length == 32) return DBusString(v);
    } on FormatException {
      // below
    }
    throw AppletException('The $what in the file is not right.');
  }

  static int? _number(String? v, String what, {int max = 65535}) {
    if (v == null || v.toLowerCase() == 'off') return null;
    final n = int.tryParse(v);
    if (n == null || n < 0 || n > max) throw AppletException('The $what in the file is not right.');
    return n;
  }

  /// Address and prefix; without one it is a single computer.
  static (InternetAddress, int) _network(String v) {
    final parts = v.split('/'), a = InternetAddress.tryParse(parts.first);
    final bits = a?.type == InternetAddressType.IPv6 ? 128 : 32;
    final prefix = parts.length == 1 ? bits : int.tryParse(parts[1]);
    if (a == null || parts.length > 2 || prefix == null || prefix < 0 || prefix > bits) throw AppletException('“$v” in the file is not an address.');
    return (a, prefix);
  }

  /// A name Linux allows for a network interface.
  static String interfaceName(String name) {
    final s = name.replaceAll(RegExp('[^A-Za-z0-9_=+-]'), '');
    return s.isEmpty ? 'wg0' : (s.length > 15 ? s.substring(0, 15) : s);
  }

  /// Off until switched on. With [user] only that person sees and may change
  /// it, for which nobody has to type an administrator's password.
  Map<String, Map<String, DBusValue>> settings(String name, {required String interface, String user = ''}) {
    final addresses = [for (final a in _all(_interface, 'address')) _network(a)];
    final dns = <InternetAddress>[], search = <String>[];
    for (final d in _all(_interface, 'dns')) {
      final a = InternetAddress.tryParse(d);
      a == null ? search.add(d) : dns.add(a);
    }
    final port = _number(_one(_interface, 'listenport'), 'port'), mtu = _number(_one(_interface, 'mtu'), 'MTU'), mark = _number(_one(_interface, 'fwmark'), 'mark', max: 0xffffffff);

    Map<String, DBusValue> ip(InternetAddressType type) {
      final mine = addresses.where((a) => a.$1.type == type).toList(), servers = dns.where((d) => d.type == type).toList();
      if (mine.isEmpty) return {'method': const DBusString('disabled')};
      return {
        'method': const DBusString('manual'),
        'address-data': DBusArray(DBusSignature('a{sv}'), [
          for (final (a, prefix) in mine) DBusDict.stringVariant({'address': DBusString(a.address), 'prefix': DBusUint32(prefix)}),
        ]),
        if (servers.isNotEmpty) ...{
          'dns': type == InternetAddressType.IPv4
              // The bytes as they go over the network, read as a number.
              ? DBusArray.uint32([for (final s in servers) s.rawAddress.buffer.asByteData(s.rawAddress.offsetInBytes).getUint32(0, Endian.host)])
              : DBusArray(DBusSignature('ay'), [for (final s in servers) DBusArray.byte(s.rawAddress)]),
          // Like wg-quick: while it is on, all names are asked there.
          'dns-search': DBusArray.string([...search, '~']),
          'dns-priority': const DBusInt32(-50),
        },
      };
    }

    return {
      'connection': {
        'id': DBusString(name),
        'type': const DBusString('wireguard'),
        'interface-name': DBusString(interface),
        'autoconnect': const DBusBoolean(false),
        if (user.isNotEmpty) 'permissions': DBusArray.string(['user:$user:']),
      },
      'wireguard': {
        'private-key': _key(_one(_interface, 'privatekey'), 'private key'),
        if (port != null) 'listen-port': DBusUint32(port),
        if (mtu != null) 'mtu': DBusUint32(mtu),
        if (mark != null) 'fwmark': DBusUint32(mark),
        'peers': DBusArray(DBusSignature('a{sv}'), [
          for (final p in _peers)
            DBusDict.stringVariant({
              'public-key': _key(_one(p, 'publickey'), 'public key'),
              if (_one(p, 'presharedkey') case final k?) ...{'preshared-key': _key(k, 'shared key'), 'preshared-key-flags': const DBusUint32(0)},
              if (_one(p, 'endpoint') case final e?) 'endpoint': DBusString(e),
              if (_number(_one(p, 'persistentkeepalive'), 'keepalive') case final k?) 'persistent-keepalive': DBusUint32(k),
              'allowed-ips': DBusArray.string([
                for (final (a, prefix) in _all(p, 'allowedips').map(_network)) '${a.address}/$prefix',
              ]),
            }),
        ]),
      },
      'ipv4': ip(InternetAddressType.IPv4),
      'ipv6': ip(InternetAddressType.IPv6),
    };
  }
}
