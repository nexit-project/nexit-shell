import 'package:klara_core/klara_core.dart';
import 'package:klara_skal/klara_skal.dart';

/// Demo app catalog, for running Sora in a window of another desktop (see
/// [klaraCatalog] for the real one). Icon names are freedesktop names from the icon theme.
const List<AppEntry> demoCatalog = [
  AppEntry(
    id: filesAppId,
    name: 'Klara Files',
    iconName: 'system-file-manager',
    persistent: true,
    hasSettings: true,
    about: 'Files, folders and the desktop.',
    extraMenus: [StandardMenus.go],
    fileMenu: StandardMenus.filesFile,
    editMenu: StandardMenus.filesEdit,
    viewMenu: StandardMenus.filesView,
  ),
  AppEntry(id: launcherAppId, name: 'Apps', iconName: 'appgrid'),
  AppEntry(id: 'browser', name: 'Browser', iconName: 'org.gnome.Epiphany'),
  AppEntry(id: 'messages', name: 'Messages', iconName: 'internet-chat'),
  AppEntry(id: 'mail', name: 'Mail', iconName: 'internet-mail'),
  AppEntry(id: 'maps', name: 'Maps', iconName: 'maps'),
  AppEntry(id: 'photos', name: 'Photos', iconName: 'org.gnome.Photos'),
  AppEntry(id: 'calls', name: 'Calls', iconName: 'org.gnome.Calls'),
  AppEntry(id: 'calendar', name: 'Calendar', iconName: 'office-calendar'),
  AppEntry(id: 'contacts', name: 'Contacts', iconName: 'gnome-contacts'),
  AppEntry(id: 'reminders', name: 'Reminders', iconName: 'gnome-todo'),
  AppEntry(id: 'notes', name: 'Notes', iconName: 'org.gnome.Notes'),
  AppEntry(id: 'music', name: 'Music', iconName: 'gnome-music'),
  AppEntry(id: 'impress', name: 'Presentations', iconName: 'libreoffice-impress'),
  AppEntry(id: 'calc', name: 'Spreadsheets', iconName: 'libreoffice-calc'),
  AppEntry(id: 'writer', name: 'Documents', iconName: 'libreoffice-writer'),
  AppEntry(id: 'store', name: 'Pod Store', iconName: 'org.gnome.Software'),
  skalApp,
  AppEntry(
    id: settingsAppId,
    name: 'Klara Settings',
    iconName: 'org.gnome.Settings',
    fileMenu: StandardMenus.fileClose,
    about: 'Accounts, the lock screen, the wallpaper and the menu bar.',
  ),
];

/// Dock order, mirroring the reference screenshot's layout.
const List<String> demoPinned = [
  filesAppId,
  launcherAppId,
  'browser',
  'messages',
  'mail',
  'maps',
  'photos',
  'calls',
  'calendar',
  'contacts',
  'reminders',
  'notes',
  'music',
  'impress',
  'calc',
  'writer',
  'store',
  skalAppId,
  settingsAppId,
];

/// What the shell itself brings when Sora runs inside the Klara compositor.
/// The installed programs join it from their `.desktop` files.
///
/// * `KLARA_DEMO_CLIENT` – path of `klara-demo-client`, shown as "Demo".
List<AppEntry> klaraCatalog(Map<String, String> env) {
  final demo = env['KLARA_DEMO_CLIENT'];
  return [
    for (final a in demoCatalog)
      if (const {filesAppId, launcherAppId, skalAppId, settingsAppId}.contains(a.id)) a,
    if (demo != null && demo.isNotEmpty)
      AppEntry(id: 'klara.demo', name: 'Demo', iconName: 'application-x-executable', exec: [demo]),
  ];
}

/// The Dock of somebody who has not changed it: the main programs of this
/// computer between the app grid and the terminal.
List<String> klaraPinned(Map<String, String> env, DesktopApps programs) => <String>{
      filesAppId,
      launcherAppId,
      for (final mime in const ['x-scheme-handler/https', 'x-scheme-handler/mailto', 'text/calendar', 'image/jpeg', 'audio/mpeg', 'application/vnd.oasis.opendocument.text'])
        ?programs.mainAppFor(mime)?.appId,
      skalAppId,
      settingsAppId,
      if ((env['KLARA_DEMO_CLIENT'] ?? '').isNotEmpty) 'klara.demo',
    }.toList();
