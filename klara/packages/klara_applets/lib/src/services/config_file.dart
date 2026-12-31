import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// `~/.config/klara/[name]`.
File klaraConfigFile(String name) {
  final env = Platform.environment;
  final config = env['XDG_CONFIG_HOME'] ?? '';
  return File('${config.isNotEmpty ? config : '${env['HOME']}/.config'}/klara/$name');
}

/// What [file] says; empty if there is none or it is broken.
Map<String, Object?> readConfig(File file) {
  try {
    return (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>();
  } catch (_) {
    return {};
  }
}

void writeConfig(File file, Map<String, Object?> value) {
  try {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(value));
  } on FileSystemException catch (e) {
    debugPrint('[Klara] ${file.path}: ${e.message}');
  }
}
