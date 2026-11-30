import 'package:flutter/material.dart';

/// Theme-aware colors so dark/light mode both look correct.
/// Use these instead of AppColors.foreground/card/border/mutedForeground for UI that should adapt.
extension ThemeExt on BuildContext {
  Color get themeFg => Theme.of(this).colorScheme.onSurface;
  Color get themeMutedFg => Theme.of(this).colorScheme.onSurface.withValues(alpha: 0.6);
  Color get themeSurface => Theme.of(this).colorScheme.surface;
  Color get themeOutline => Theme.of(this).colorScheme.outline;
  Brightness get themeBrightness => Theme.of(this).brightness;
}
