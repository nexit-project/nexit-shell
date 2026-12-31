import 'package:flutter/foundation.dart';

/// One entry in a drop-down menu (Pane menus, Dock context menus).
@immutable
sealed class MenuEntry {
  const MenuEntry();
}

/// A selectable menu item. [id] is what gets dispatched to the shell.
final class MenuAction extends MenuEntry {
  const MenuAction(
    this.id,
    this.label, {
    this.shortcut,
    this.enabled = true,
    this.checked = false,
  });

  final String id;
  final String label;

  /// Display string, e.g. `Ctrl+Shift+Z`. Super is for the windows and the
  /// session, Ctrl for what happens inside a program.
  final String? shortcut;
  final bool enabled;
  final bool checked;
}

final class MenuDivider extends MenuEntry {
  const MenuDivider();
}

/// An entry that opens another menu beside it.
final class MenuSub extends MenuEntry {
  const MenuSub(this.id, this.label, this.items, {this.enabled = true});

  final String id;
  final String label;
  final List<MenuEntry> items;
  final bool enabled;
}

/// A top-level menu in the Pane (e.g. `File`).
@immutable
class MenuBarMenu {
  const MenuBarMenu(this.title, this.items, {this.id = '', this.enabled = true});

  /// Set for the menus of a [ProgramMenus].
  final String id;
  final bool enabled;
  final String title;
  final List<MenuEntry> items;
}

/// The menu bar that the focused window's program keeps for the desktop to
/// show. The ids are the program's.
abstract interface class ProgramMenus implements Listenable {
  /// Null: it has none (or shows it in its window); the standard ones do.
  List<MenuBarMenu>? get menus;

  /// The menu or submenu [id] is about to show: some programs fill it only now.
  void opened(String id);
  void closed(String id);

  /// The user chose [id].
  void activate(String id);
}

/// Menus every app gets unless it provides its own.
abstract final class StandardMenus {
  /// The menu behind the Klara logo (left-most in the Pane).
  static const system = MenuBarMenu('Klara', [
    MenuAction('about_klara', 'About Klara'),
    MenuDivider(),
    MenuAction('search', 'Search…', shortcut: 'Super+S'),
    MenuAction('clipboard', 'Clipboard History…', shortcut: 'Shift+Super+V'),
    MenuAction('klara_settings', 'Klara Settings…'),
    MenuAction('pod_store', 'Pod Store…'),
    MenuDivider(),
    MenuAction('force_quit', 'Force Quit…', shortcut: 'Alt+Super+Esc'),
    MenuDivider(),
    MenuAction('sleep', 'Sleep'),
    MenuAction('restart', 'Restart…'),
    MenuAction('shutdown', 'Shut Down…'),
    MenuDivider(),
    MenuAction('lock', 'Lock Screen', shortcut: 'Ctrl+Super+Q'),
    MenuAction('logout', 'Log Out…', shortcut: 'Shift+Super+Q'),
  ]);

  /// With [windowItems] also what concerns the window, for programs whose own
  /// menus take the place of the standard ones.
  static MenuBarMenu appMenu(String appName, {bool canQuit = true, bool hasSettings = false, bool windowItems = false}) =>
      MenuBarMenu(appName, [
        MenuAction('about', 'About $appName'),
        const MenuDivider(),
        if (windowItems) ...const [
          MenuAction('minimize', 'Minimize', shortcut: 'Super+M'),
          MenuAction('zoom', 'Zoom'),
          MenuAction('enter_fullscreen', 'Enter Full Screen', shortcut: 'Ctrl+Super+F'),
          MenuAction('bring_all_to_front', 'Bring All to Front'),
          MenuDivider(),
        ],
        if (hasSettings) ...const [
          MenuAction('settings', 'Settings…', shortcut: 'Ctrl+,'),
          MenuDivider(),
        ],
        MenuAction('hide', 'Hide $appName', shortcut: 'Super+H'),
        const MenuAction('hide_others', 'Hide Others', shortcut: 'Alt+Super+H'),
        const MenuAction('show_all', 'Show All'),
        const MenuDivider(),
        MenuAction('quit', 'Quit $appName', shortcut: 'Super+Q', enabled: canQuit),
      ]);

  /// No shortcuts: whether Ctrl+N and Ctrl+W do this is up to the program.
  static const file = MenuBarMenu('File', [
    MenuAction('new_window', 'New Window'),
    MenuAction('close_window', 'Close Window'),
  ]);

  static const edit = MenuBarMenu('Edit', [
    MenuAction('undo', 'Undo', shortcut: 'Ctrl+Z'),
    MenuAction('redo', 'Redo', shortcut: 'Ctrl+Shift+Z'),
    MenuDivider(),
    MenuAction('cut', 'Cut', shortcut: 'Ctrl+X'),
    MenuAction('copy', 'Copy', shortcut: 'Ctrl+C'),
    MenuAction('paste', 'Paste', shortcut: 'Ctrl+V'),
    MenuAction('select_all', 'Select All', shortcut: 'Ctrl+A'),
  ]);

  /// For an app with one window.
  static const fileClose = MenuBarMenu('File', [
    MenuAction('close_window', 'Close Window', shortcut: 'Ctrl+W'),
  ]);

  static const view = MenuBarMenu('View', [
    MenuAction('enter_fullscreen', 'Enter Full Screen', shortcut: 'Ctrl+Super+F'),
  ]);

  /// File and View menus of the file manager.
  static const filesFile = MenuBarMenu('File', [
    MenuAction('new_window', 'New Window', shortcut: 'Ctrl+N'),
    MenuAction('new_folder', 'New Folder', shortcut: 'Ctrl+Shift+N'),
    MenuAction('new_document', 'New Document'),
    MenuAction('open', 'Open', shortcut: 'Ctrl+O'),
    MenuAction('open_terminal', 'Open in Terminal'),
    MenuAction('close_window', 'Close Window', shortcut: 'Ctrl+W'),
    MenuDivider(),
    MenuAction('properties', 'Properties', shortcut: 'Ctrl+I'),
    MenuAction('rename', 'Rename', shortcut: 'F2'),
    MenuDivider(),
    MenuAction('compress', 'Compress'),
    MenuAction('duplicate', 'Duplicate', shortcut: 'Ctrl+D'),
    MenuAction('create_link', 'Create Link'),
    MenuAction('preview', 'Preview', shortcut: 'Ctrl+Y'),
    MenuDivider(),
    MenuAction('move_to_trash', 'Move to Trash', shortcut: 'Delete'),
    MenuAction('restore_from_trash', 'Restore'),
    MenuAction('empty_trash', 'Empty Trash…', shortcut: 'Ctrl+Shift+Backspace'),
    MenuDivider(),
    MenuAction('find', 'Find', shortcut: 'Ctrl+F'),
  ]);

  static const filesEdit = MenuBarMenu('Edit', [
    MenuAction('undo', 'Undo', shortcut: 'Ctrl+Z'),
    MenuAction('redo', 'Redo', shortcut: 'Ctrl+Shift+Z'),
    MenuDivider(),
    MenuAction('cut', 'Cut', shortcut: 'Ctrl+X'),
    MenuAction('copy', 'Copy', shortcut: 'Ctrl+C'),
    MenuAction('paste', 'Paste Item', shortcut: 'Ctrl+V'),
    MenuAction('move_here', 'Move Item Here', shortcut: 'Ctrl+Alt+V'),
    MenuAction('copy_path', 'Copy Path', shortcut: 'Ctrl+Alt+C'),
    MenuAction('select_all', 'Select All', shortcut: 'Ctrl+A'),
  ]);

  static const filesView = MenuBarMenu('View', [
    MenuAction('view_icons', 'as Icons', shortcut: 'Ctrl+1'),
    MenuAction('view_list', 'as List', shortcut: 'Ctrl+2'),
    MenuAction('view_columns', 'as Columns', shortcut: 'Ctrl+3'),
    MenuAction('view_gallery', 'as Gallery', shortcut: 'Ctrl+4'),
    MenuDivider(),
    MenuAction('sort_name', 'Sort by Name'),
    MenuAction('sort_kind', 'Sort by Kind'),
    MenuAction('sort_modified', 'Sort by Date Modified'),
    MenuAction('sort_size', 'Sort by Size'),
    MenuAction('arrange_icons', 'Arrange Icons'),
    MenuDivider(),
    MenuAction('show_hidden', 'Show Hidden Files', shortcut: 'Ctrl+Shift+.'),
    MenuAction('toggle_sidebar', 'Show or Hide Sidebar', shortcut: 'Ctrl+Super+S'),
    MenuDivider(),
    MenuAction('enter_fullscreen', 'Enter Full Screen', shortcut: 'Ctrl+Super+F'),
  ]);

  static const go = MenuBarMenu('Go', [
    MenuAction('go_back', 'Back', shortcut: 'Ctrl+['),
    MenuAction('go_forward', 'Forward', shortcut: 'Ctrl+]'),
    MenuAction('go_parent', 'Parent Folder', shortcut: 'Alt+Up'),
    MenuDivider(),
    MenuAction('go_recents', 'Recents', shortcut: 'Ctrl+Shift+F'),
    MenuAction('go_documents', 'Documents', shortcut: 'Ctrl+Shift+O'),
    MenuAction('go_desktop', 'Desktop', shortcut: 'Ctrl+Shift+D'),
    MenuAction('go_downloads', 'Downloads', shortcut: 'Ctrl+Shift+L'),
    MenuAction('go_home', 'Home', shortcut: 'Ctrl+Shift+H'),
    MenuAction('go_computer', 'Computer', shortcut: 'Ctrl+Shift+C'),
    MenuAction('go_applications', 'Applications', shortcut: 'Ctrl+Shift+A'),
    MenuAction('go_trash', 'Trash'),
  ]);

  static const window = MenuBarMenu('Window', [
    MenuAction('minimize', 'Minimize', shortcut: 'Super+M'),
    MenuAction('zoom', 'Zoom'),
    MenuAction('snap_left', 'Left Half', shortcut: 'Super+Left'),
    MenuAction('snap_right', 'Right Half', shortcut: 'Super+Right'),
    MenuDivider(),
    MenuAction('bring_all_to_front', 'Bring All to Front'),
  ]);

  static const help = MenuBarMenu('Help', [
    MenuAction('help', 'Klara Help'),
  ]);

  /// `AppName File Edit View [middle…] Window Help`
  static List<MenuBarMenu> standard(
    String appName, {
    bool canQuit = true,
    bool hasSettings = false,
    List<MenuBarMenu> middle = const [],
    MenuBarMenu fileMenu = file,
    MenuBarMenu editMenu = edit,
    MenuBarMenu viewMenu = view,
  }) =>
      [appMenu(appName, canQuit: canQuit, hasSettings: hasSettings), fileMenu, editMenu, viewMenu, ...middle, window, help];
}
