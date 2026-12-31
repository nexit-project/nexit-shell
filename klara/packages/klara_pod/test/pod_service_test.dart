import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:klara_pod/klara_pod.dart';
import 'package:klara_pod/testing.dart';

const paint = {'package_id': 'org.x-paint', 'name': 'Paint', 'version': '1', 'file_path': '/a/Paint.AppImage', 'icon_path': '/i.svg'};

void main() {
  late FakeServices appd;
  late PodService pods;

  setUp(() async {
    appd = await FakeServices.start()..apps = [paint];
    pods = PodService(connect: appd.connect, retry: const Duration(milliseconds: 20));
    await eventually(() => pods.available);
  });
  tearDown(() async {
    pods.dispose();
    await appd.close();
  });

  test('follows the catalog and instances', () async {
    expect(pods.appAt('/a/Paint.AppImage')!.name, 'Paint');
    final seen = <PodEvent>[];
    pods.events.listen(seen.add);
    appd.emit('Starting', ['org.x-paint']);
    appd.emit('Bound', [{'package_id': 'org.x-paint', 'instance_id': 'a1'}]);
    await eventually(() => pods.app('org.x-paint')!.isRunning);
    appd.emit('Exited', [{'package_id': 'org.x-paint', 'instance_id': 'a1', 'exit_code': 0}]);
    await eventually(() => !pods.app('org.x-paint')!.isRunning);
    appd.emit('AppRemoved', ['org.x-paint']);
    await eventually(() => pods.apps.isEmpty);
    expect([for (final e in seen) e.runtimeType], [PodStarting, PodExited, PodRemoved]);
  });

  test('reconnects and re-reads the catalog', () async {
    appd.apps = [];
    unawaited(appd.restart());
    await eventually(() => !pods.available);
    await eventually(() => pods.available);
    expect(pods.apps, isEmpty);
  });

  test('a failed start is reported exactly once', () async {
    final failed = <PodLaunchFailed>[];
    pods.events.listen((e) => e is PodLaunchFailed ? failed.add(e) : null);
    appd.onRequest = (_, _) {
      appd.emit('LaunchFailed', [{'package_id': 'org.x-paint', 'reason': 'no_terminal', 'detail': 'x'}]);
      throw const BusException('no_terminal', 'x');
    };
    await pods.launch('org.x-paint');
    expect(failed.single.reason, 'no_terminal');
    appd.onRequest = (_, _) => throw const BusException('not_found', 'gone');
    await pods.launch('org.x-paint');
    expect(failed.last.reason, 'not_found');
    expect(failed, hasLength(2));
  });

  test('install passes error details on', () async {
    appd.onRequest = (_, p) => p['replace'] == true
        ? paint
        : throw const BusException('already_installed', 'there', {'installed_version': '1'});
    await expectLater(pods.install('/x'), throwsA(isA<BusException>().having((e) => e.detail?['installed_version'], 'detail', '1')));
    expect((await pods.install('/x', replace: true)).packageId, 'org.x-paint');
  });

  test('installing shows progress, then a new app', () async {
    appd.emit('Installing', ['b', 'Beta', 5, 10]);
    await eventually(() => pods.installs['b']?.progress == 0.5);
    appd.emit('AppRegistered', [{'package_id': 'b', 'name': 'Beta', 'file_path': '/a/b'}]);
    appd.emit('InstallFinished', ['b', true]);
    await eventually(() => pods.installs.isEmpty);
    expect(pods.isNew('b'), isTrue);
    expect(pods.isNew('org.x-paint'), isFalse);
    appd.emit('Starting', ['b']);
    await eventually(() => !pods.isNew('b'));
  });

  test('cgroup to app', () {
    final p = podOfCgroup('/user.slice/user@1000.service/app.slice/app-klara.pod-org.x-paint-0a1b.scope')!;
    expect((p.packageId, p.instanceId), ('org.x-paint', '0a1b'));
    expect(podOfCgroup('/user.slice/session-1.scope'), isNull);
  });
}
