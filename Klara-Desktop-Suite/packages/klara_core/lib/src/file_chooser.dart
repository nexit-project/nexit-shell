/// What a program asks of the file chooser, and what it gets back.
library;

import 'package:flutter/foundation.dart';

/// "Images": names by pattern (`*.png`) and kinds by MIME type (`image/*`).
@immutable
class FileFilter {
  FileFilter(this.name, {Iterable<String> globs = const [], this.mimeTypes = const []}) : _globs = [for (final g in globs) _regExp(g)];

  final String name;
  final List<String> mimeTypes;
  final List<RegExp> _globs;

  /// [isA] tells whether the file is of a MIME type; asked only when no
  /// pattern fits.
  bool matches(String fileName, bool Function(String mime) isA) => _globs.any((g) => g.hasMatch(fileName)) || mimeTypes.any(isA);

  /// `*`, `?` and `[abc]` of a shell. Upper case is the same as lower: a
  /// camera's `IMG.JPG` is a picture too.
  static RegExp _regExp(String glob) {
    final out = StringBuffer('^');
    for (var i = 0; i < glob.length; i++) {
      final c = glob[i];
      final end = c == '[' && i + 2 < glob.length ? glob.indexOf(']', i + 2) : -1;
      if (end > 0) {
        final set = glob.substring(i + 1, end);
        final not = set.startsWith('!') || set.startsWith('^');
        out.write('[${not ? '^' : ''}${(not ? set.substring(1) : set).replaceAllMapped(RegExp(r'[\\\[\]^]'), (m) => '\\${m[0]}')}]');
        i = end;
      } else {
        out.write(switch (c) { '*' => '.*', '?' => '.', _ => RegExp.escape(c) });
      }
    }
    try {
      return RegExp('$out\$', caseSensitive: false, dotAll: true);
    } on FormatException {
      return RegExp('^${RegExp.escape(glob)}\$', caseSensitive: false);
    }
  }
}

/// A question of the program itself below the files ("Encoding"). Without
/// [options] it is a check box and its value `true` or `false`.
@immutable
class ChooserChoice {
  const ChooserChoice({required this.id, required this.label, this.options = const [], required this.value});

  final String id;
  final String label;

  /// Id and label.
  final List<(String, String)> options;

  /// At first.
  final String value;
}

enum ChooserKind { openFile, openFolder, saveFile, saveFiles }

@immutable
class ChooserRequest {
  const ChooserRequest({
    required this.kind,
    this.appId = '',
    this.title = '',
    this.accept = '',
    this.multiple = false,
    this.filters = const [],
    this.filter = 0,
    this.choices = const [],
    this.folder,
    this.name = '',
    this.names = const [],
  });

  final ChooserKind kind;

  /// Who asks, '' if unknown.
  final String appId;
  final String title;

  /// Label of the button that ends it, '' for the usual one.
  final String accept;
  final bool multiple;
  final List<FileFilter> filters;

  /// Index of the first one shown.
  final int filter;
  final List<ChooserChoice> choices;

  /// Where to begin.
  final String? folder;

  /// For [ChooserKind.saveFile].
  final String name;

  /// For [ChooserKind.saveFiles]; only the folder is asked.
  final List<String> names;
}

@immutable
class ChooserResult {
  const ChooserResult(this.paths, {this.filter, this.choices = const {}});

  final List<String> paths;
  final int? filter;
  final Map<String, String> choices;
}
