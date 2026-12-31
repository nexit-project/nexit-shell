/// Klara Klara Files: the file manager that runs inside the shell process.
///
/// * [FilesService] – one per shell; owns Klara Files windows, desktop icons and
///   Preview, and handles the Klara Files menus and keyboard.
/// * [FilesView] – the body of a Klara Files window.
/// * [DesktopIcons] – the live desktop layer.
/// * [FileChooser], [FileChooserLayer] – "Open" and "Save" of other programs.
/// * [PreviewOverlay] – the preview panel.
library;

export 'src/desktop_icons.dart';
export 'src/file_chooser.dart';
export 'src/file_icon.dart';
export 'src/files_prefs.dart';
export 'src/files_service.dart';
export 'src/files_state.dart';
export 'src/files_view.dart';
export 'src/files_panels.dart';
export 'src/interactions.dart';
export 'src/preview.dart';
