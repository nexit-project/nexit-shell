import 'package:flutter/widgets.dart';

import 'glass_settings.dart';

/// The colours of Klara's own windows, sheets and controls, light or dark.
/// Glass over the wallpaper has its own (see `GlassSurface`).
@immutable
class KlaraColors {
  const KlaraColors({required this.dark});
  KlaraColors.of(BuildContext context) : dark = GlassSettings.of(context).dark;

  final bool dark;

  /// Black in light, white in dark, with [alpha] of 255: texts, lines, fills.
  Color ink(int alpha) => Color(dark ? 0x00FFFFFF : 0x00000000).withAlpha(alpha);

  Color get text => ink(0xE0);
  Color get muted => ink(0x8C);
  Color get error => Color(dark ? 0xFFFF6961 : 0xFFD70015);

  /// Behind the contents of a window. GTK programs have the same.
  Color get paper => Color(dark ? 0xFF2C2C2F : 0xFFFBFBFD);

  /// Behind the cards of Klara Settings, and its side bar.
  Color get page => Color(dark ? 0xFF242427 : 0xFFF5F5F7);
  Color get side => Color(dark ? 0xFF2C2C2F : 0xFFEAEAEE);

  Color get card => Color(dark ? 0xFF323236 : 0xFFFFFFFF);

  /// Text fields, lists and check boxes.
  Color get field => Color(dark ? 0xFF1C1C1F : 0xFFFFFFFF);

  /// The tint of sheets, and of side bars made of glass.
  Color get sheet => Color(dark ? 0xFF2C2C30 : 0xFFF2F2F5);
  Color get sidebar => Color(dark ? 0xFF38383D : 0xFFE9E9EE);
}
