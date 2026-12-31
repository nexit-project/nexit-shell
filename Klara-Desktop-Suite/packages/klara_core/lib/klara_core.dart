/// Klara shell model: apps, windows, menus and the [ShellController] contract.
///
/// Dock and Pane depend only on this package, never on a concrete backend.
/// Today the backend is [SimulatedShell]; later a Wayland compositor backend
/// implements the same [ShellController].
library;

export 'src/about.dart';
export 'src/app_entry.dart';
export 'src/autostart.dart';
export 'src/desktop_apps.dart';
export 'src/file_chooser.dart';
export 'src/file_ops.dart';
export 'src/files.dart';
export 'src/menu.dart';
export 'src/platform.dart';
export 'src/shell_controller.dart';
export 'src/simulated_shell.dart';
