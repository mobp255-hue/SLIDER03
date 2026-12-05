import 'package:material_ui/material_ui.dart';

/// SLIDE brand palette. Black, lime and white only, plus neutrals derived from
/// black for surfaces and borders. Lime is reserved for primary actions and
/// live/positive states so that it always carries meaning.
abstract final class AppColors {
  static const Color black = Color(0xFF000000);
  static const Color lime = Color(0xFFCCFF00);
  static const Color white = Color(0xFFFFFFFF);

  // Neutral scale (black with opacity over the dark canvas).
  static const Color surface = Color(0xFF0B0B0B);
  static const Color surfaceRaised = Color(0xFF151515);
  static const Color surfaceHigh = Color(0xFF1F1F1F);
  static const Color border = Color(0xFF2A2A2A);
  static const Color borderStrong = Color(0xFF3A3A3A);

  static const Color textPrimary = white;
  static const Color textSecondary = Color(0xFFB3B3B3);
  static const Color textMuted = Color(0xFF7A7A7A);

  // Semantic colours used only for status.
  static const Color success = Color(0xFF3DDC84);
  static const Color warning = Color(0xFFFFC857);
  static const Color danger = Color(0xFFFF5A5F);
  static const Color info = Color(0xFF7AB8FF);

  static const Color limeDim = Color(0xFF8FB300);
  static const Color onLime = black;
}
