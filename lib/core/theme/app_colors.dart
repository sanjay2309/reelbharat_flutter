import 'package:flutter/material.dart';

/// Reelbharat theme colors - same as website (reelglow-studio)
/// primary: hsl(15 90% 58%), background: hsl(220 20% 97%), etc.
class AppColors {
  AppColors._();

  // Primary - orange (hsl 15 90% 58%)
  static const Color primary = Color(0xFFE85D2C);
  static const Color primaryForeground = Color(0xFFFFFFFF);

  // Background & surface
  static const Color background = Color(0xFFF5F6F8); // hsl(220 20% 97%)
  static const Color foreground = Color(0xFF161A24); // hsl(220 25% 10%)
  static const Color card = Color(0xFFFFFFFF);
  static const Color cardForeground = Color(0xFF161A24);

  // Muted
  static const Color muted = Color(0xFFE8EAEF); // hsl(220 15% 94%)
  static const Color mutedForeground = Color(0xFF6B7280); // hsl(220 10% 50%)

  // Border & input
  static const Color border = Color(0xFFDDE1E8); // hsl(220 15% 90%)
  static const Color input = Color(0xFFDDE1E8);

  // Accent
  static const Color accent = Color(0xFFE8EAEF);
  static const Color accentForeground = Color(0xFF1E2330);

  // Destructive
  static const Color destructive = Color(0xFFEF4444);
  static const Color destructiveForeground = Color(0xFFFFFFFF);

  // Gradient primary (orange to deep orange)
  static const Color primaryGradientStart = Color(0xFFE85D2C); // hsl(15 90% 58%)
  static const Color primaryGradientEnd = Color(0xFFE85D2C); // hsl(25 95% 55%) ~ #E85D2C

  // Glass / overlay
  static const Color overlay = Color(0x99161A24);
}
