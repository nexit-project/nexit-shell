import 'dart:io';

/// Whether this is FreeBSD. Dart and Flutter there are a variant of the ones
/// for Linux, so [Platform.isLinux] is true too.
final bool isFreeBsd = Platform.isLinux && File('/bin/freebsd-version').existsSync();
