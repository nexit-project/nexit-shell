import 'dart:ui' show Size;

import 'package:klara_core/klara_core.dart';

const String skalAppId = 'skal';

/// Skal as Dock and Pane see it.
const AppEntry skalApp = AppEntry(
  id: skalAppId,
  name: 'Skal',
  iconName: 'utilities-terminal',
  windowSize: Size(720, 480),
  hasSettings: true,
  about: 'The terminal: tabs, panes, search and profiles.',
  fileMenu: MenuBarMenu('Shell', [
    MenuAction('new_window', 'New Window', shortcut: 'Ctrl+Shift+N'),
    MenuAction('new_tab', 'New Tab', shortcut: 'Ctrl+Shift+T'),
    MenuDivider(),
    MenuAction('split_right', 'Split Right', shortcut: 'Ctrl+Shift+E'),
    MenuAction('split_down', 'Split Down', shortcut: 'Ctrl+Shift+O'),
    MenuDivider(),
    MenuAction('close_pane', 'Close', shortcut: 'Ctrl+Shift+W'),
    MenuAction('close_window', 'Close Window', shortcut: 'Ctrl+Shift+Q'),
  ]),
  editMenu: MenuBarMenu('Edit', [
    MenuAction('copy', 'Copy', shortcut: 'Ctrl+Shift+C'),
    MenuAction('paste', 'Paste', shortcut: 'Ctrl+Shift+V'),
    MenuAction('select_all', 'Select All', shortcut: 'Ctrl+Shift+A'),
    MenuDivider(),
    MenuAction('find', 'Find…', shortcut: 'Ctrl+Shift+F'),
    MenuAction('find_next', 'Find Next', shortcut: 'Ctrl+Shift+G'),
    MenuAction('find_previous', 'Find Previous', shortcut: 'Ctrl+Shift+H'),
    MenuDivider(),
    MenuAction('clear', 'Clear to Start', shortcut: 'Ctrl+Shift+K'),
  ]),
  viewMenu: MenuBarMenu('View', [
    MenuAction('font_default', 'Default Font Size', shortcut: 'Ctrl+0'),
    MenuAction('font_bigger', 'Bigger', shortcut: 'Ctrl++'),
    MenuAction('font_smaller', 'Smaller', shortcut: 'Ctrl+-'),
    MenuDivider(),
    MenuAction('next_tab', 'Show Next Tab', shortcut: 'Ctrl+Tab'),
    MenuAction('previous_tab', 'Show Previous Tab', shortcut: 'Ctrl+Shift+Tab'),
    MenuAction('next_pane', 'Select Next Pane', shortcut: 'Ctrl+Shift+]'),
    MenuAction('previous_pane', 'Select Previous Pane', shortcut: 'Ctrl+Shift+['),
    MenuDivider(),
    MenuAction('enter_fullscreen', 'Enter Full Screen', shortcut: 'Ctrl+Super+F'),
  ]),
);
