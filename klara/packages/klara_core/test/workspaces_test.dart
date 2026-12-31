import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klara_core/klara_core.dart';

void main() {
  SimulatedShell make() {
    final s = SimulatedShell(
      catalog: const [
        AppEntry(id: filesAppId, name: 'Klara Files', iconName: 'x', persistent: true),
        AppEntry(id: 'notes', name: 'Notes', iconName: 'x'),
      ],
      pinned: const [filesAppId],
      launchDelay: Duration.zero,
    );
    addTearDown(s.dispose);
    return s;
  }

  test('starts with two Workspaces; new windows open on the current one', () {
    final s = make();
    expect(s.workspaceCount, 2);
    s.switchWorkspace(1);
    final id = s.openWindow('notes', title: 'Hello');
    expect(s.windowById(id)!.workspace, 1);
    expect(s.windowById(id)!.title, 'Hello');
    expect(s.workspaceWindows.map((w) => w.id), [id]);
    expect(s.focusedAppId, 'notes');
  });

  test('switching Workspaces moves focus to that Workspace and closes Spread', () {
    final s = make();
    s.switchWorkspace(1);
    s.openWindow('notes');
    s.requestSpread(null);
    s.switchWorkspace(0);
    expect(s.spreadActive, isFalse);
    expect(s.focusedAppId, filesAppId);
  });

  test('focusing a window on another Workspace jumps there', () {
    final s = make();
    final fileManager = s.windows.single.id;
    s.switchWorkspace(1);
    s.focusWindow(fileManager);
    expect(s.currentWorkspace, 0);
  });

  test('activating an app jumps to the Workspace of its window', () {
    final s = make();
    s.switchWorkspace(1);
    s.openWindow('notes');
    s.switchWorkspace(0);
    s.activate('notes');
    expect(s.currentWorkspace, 1);
    expect(s.focusedAppId, 'notes');
  });

  test('removing a Workspace moves its windows to the neighbour', () {
    final s = make();
    s.addWorkspace();
    s.switchWorkspace(2);
    final id = s.openWindow('notes');
    s.removeWorkspace(2);
    expect(s.workspaceCount, 2);
    expect(s.windowById(id)!.workspace, 1);
    expect(s.currentWorkspace, 1);
  });

  test('moveWindowToWorkspace and the last Workspace cannot be removed', () {
    final s = make();
    final fileManager = s.windows.single.id;
    s.moveWindowToWorkspace(fileManager, 1);
    expect(s.windowById(fileManager)!.workspace, 1);
    expect(s.workspaceWindows, isEmpty);
    s.removeWorkspace(0);
    s.removeWorkspace(0);
    expect(s.workspaceCount, 1);
  });

  test('Spread: app vs Overview', () {
    final s = make();
    s.requestSpread('notes');
    expect(s.spreadActive, isTrue);
    expect(s.spreadAppId, 'notes');
    s.requestSpread(null);
    expect(s.spreadAppId, isNull);
    expect(s.spreadActive, isTrue);
    s.dismissSpread();
    expect(s.spreadActive, isFalse);
  });

  test('in-process apps handle their menu actions first', () {
    final s = make();
    final got = <String>[];
    s.registerMenuHandler(filesAppId, (id) {
      got.add(id);
      return id == 'new_window';
    });
    final before = s.windows.length;
    s.performMenuAction(filesAppId, 'new_window');
    expect(got, ['new_window']);
    expect(s.windows.length, before);
  });

  test('focusDesktop makes Klara Files active without raising windows', () {
    final s = make();
    s.openWindow('notes');
    final order = s.windows.map((w) => w.id).toList();
    s.focusDesktop();
    expect(s.focusedAppId, filesAppId);
    expect(s.windows.map((w) => w.id).toList(), order);
  });

  test('file kinds and icons', () {
    expect(kindFor('a.PNG', false), FileKind.image);
    expect(kindFor('Tool.AppImage', false), FileKind.appImage);
    expect(kindFor('x', true), FileKind.folder);
    expect(iconNameFor(const FileEntry(path: '/a/b.json', name: 'b.json', isDir: false)), 'application-json');
    expect(iconNameFor(const FileEntry(path: '/a/Downloads', name: 'Downloads', isDir: true)), 'folder-download');
    expect(formatSize(1530000), '1.5 MB');
  });

  test('ancestors of a path', () {
    final p = MemoryFileProvider({});
    expect(p.ancestors('/home/user/docs'), ['/', '/home', '/home/user', '/home/user/docs']);
  });

  test('window rect stays put across Workspaces', () {
    final s = make();
    final w = s.windows.single;
    s.moveWindowToWorkspace(w.id, 1);
    expect(s.windowById(w.id)!.rect, w.rect);
    expect(s.windowById(w.id)!.rect, isA<Rect>());
  });
}
