import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_pod/testing.dart';
import 'package:klara_session/klara_session.dart';

/// greetd's side of the protocol: one account, one password.
Future<(ServerSocket, List<Map<String, Object?>>)> fakeGreetd(String path, {bool secondFactor = false}) async {
  final server = await ServerSocket.bind(InternetAddress(path, type: InternetAddressType.unix), 0);
  final got = <Map<String, Object?>>[];
  server.listen((s) {
    void send(Map<String, Object?> m) {
      final b = utf8.encode(jsonEncode(m));
      s
        ..add((ByteData(4)..setUint32(0, b.length, Endian.host)).buffer.asUint8List())
        ..add(b);
    }

    s.listen((d) {
      final m = jsonDecode(utf8.decode(d.sublist(4))) as Map<String, Object?>;
      got.add(m);
      switch (m['type']) {
        case 'create_session':
          send({'type': 'auth_message', 'auth_message_type': 'info', 'auth_message': 'Welcome'});
        case 'post_auth_message_response' when m['response'] == null:
          send({'type': 'auth_message', 'auth_message_type': 'secret', 'auth_message': 'Password:'});
        case 'post_auth_message_response' when m['response'] == 'right':
          send(secondFactor
              ? {'type': 'auth_message', 'auth_message_type': 'visible', 'auth_message': 'Code:'}
              : {'type': 'success'});
        case 'post_auth_message_response':
          send({'type': 'error', 'error_type': 'auth_error', 'description': 'x'});
        default:
          send({'type': 'success'});
      }
    }, onError: (Object _) {});
  });
  return (server, got);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('klara_session_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('greetd: right password starts the session, wrong one does not', () async {
    final (server, got) = await fakeGreetd('${dir.path}/g');
    final c = GreetdClient('${dir.path}/g');
    await expectLater(c.login('ana', 'wrong', command: ['x']),
        throwsA(isA<LoginException>().having((e) => e.wrongPassword, 'wrongPassword', isTrue)));
    expect(got.last['type'], 'cancel_session');
    expect(got.any((m) => m['type'] == 'start_session'), isFalse);
    await c.login('ana', 'right', command: ['klara-session']);
    expect(got.last, {'type': 'start_session', 'cmd': ['klara-session'], 'env': <Object?>[]});
    await server.close();
  });

  test('greetd: never answers a second question with the password', () async {
    final (server, got) = await fakeGreetd('${dir.path}/g', secondFactor: true);
    await expectLater(GreetdClient('${dir.path}/g').login('ana', 'right', command: ['x']), throwsA(isA<LoginException>()));
    expect(got.where((m) => m['response'] == 'right'), hasLength(1));
    expect(got.last['type'], 'cancel_session');
    await server.close();
  });

  test('greetd missing', () => expectLater(GreetdClient('${dir.path}/none').login('a', 'b', command: ['x']), throwsA(isA<LoginException>())));

  test('people from passwd', () {
    final l = accountsFromPasswd('root:x:0:0:root:/root:/bin/bash\nana:x:1001:1001:Ana Koleva,,,:/home/ana:/bin/bash\n'
        'bo:x:1002:1002::/home/bo:/bin/zsh\nsvc:x:1003:1003:S:/:/usr/sbin/nologin\nnobody:x:65534:65534:nobody:/:/bin/sh\n');
    expect([for (final a in l) a.realName], ['Ana Koleva', 'bo']);
    expect(l.first.initials, 'AK');
  });

  test('account names', () {
    expect(suggestUserName('Иван Щерев'), 'ivanshterev');
    expect(suggestUserName('2 Anna-Maria O’Neil'), 'annamariaoneil');
  });

  test('service: info, lock requests, password questions', () async {
    final d = await FakeServices.start();
    var reads = 0;
    d.onRequest = (topic, p) => switch (topic) {
          'Info' => {
              'account': {'user_name': 'me', 'real_name': 'Me', 'me': true},
              'can': {'restart': true, 'sleep': false},
            },
          'ListAccounts' => {
              'accounts': [
                {'user_name': 'me', 'real_name': 'Me $reads', 'me': true},
              ],
              'can_edit': reads++ >= 0,
            },
          'Unlock' when p['password'] != 'right' => throw const BusException('wrong_password', 'The password is wrong.'),
          _ => const <String, Object?>{},
        };
    final s = SessionService(connect: d.connect, retry: const Duration(milliseconds: 20));
    await eventually(() => s.available);
    expect((s.account!.userName, s.can(PowerAction.restart), s.can(PowerAction.sleep)), ('me', true, false));
    var lock = 0;
    s.onLockRequested = () => lock++;
    d.emit('LockRequested');
    await eventually(() => lock == 1);
    await expectLater(s.unlock('no'), throwsA(isA<BusException>()));
    await s.unlock('right');
    // Names of any length: the bus hangs up on a badly aligned message.
    for (final name in ['a', 'ab', 'abc', 'abcd']) {
      await s.answerAuth(AuthRequest(id: name, message: '', user: '', realName: ''), 'парола');
      expect(d.requests.last.$2, {'id': name, 'password': 'парола'});
      await s.setPassword(name, old: 'x', password: 'yz');
      expect(d.requests.last.$2, {'user_name': name, 'old_password': 'x', 'password': 'yz'});
      await s.createAccount(userName: name, realName: name, password: 'pw');
      expect(d.requests.last.$2, {'user_name': name, 'real_name': name, 'admin': false, 'password': 'pw'});
    }
    d.emit('AuthRequested', [{'id': '1', 'message': 'Do it', 'user': 'me'}]);
    await eventually(() => s.authRequests.isNotEmpty);
    d.emit('AuthFinished', ['1']);
    await eventually(() => s.authRequests.isEmpty);
    d.emit('AccountsChanged');
    await eventually(() => s.accounts.first.realName == 'Me 1');
    unawaited(d.restart());
    await eventually(() => !s.available);
    await eventually(() => s.available);
    s.dispose();
    await d.close();
  });
}
