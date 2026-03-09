import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'colors.dart';

/// Builds the global text theme using Sora for headings/labels
/// and DM Sans for body/input text.
TextTheme buildAppTextTheme() {
  final base = ThemeData.dark().textTheme;

  final sora = GoogleFonts.soraTextTheme(base);
  final dmSans = GoogleFonts.dmSansTextTheme(base);

  final mixed = dmSans.copyWith(
    displayLarge: sora.displayLarge,
    displayMedium: sora.displayMedium,
    displaySmall: sora.displaySmall,
    headlineLarge: sora.headlineLarge,
    headlineMedium: sora.headlineMedium,
    headlineSmall: sora.headlineSmall,
    titleLarge: sora.titleLarge,
    titleMedium: sora.titleMedium,
    titleSmall: sora.titleSmall,
    labelLarge: sora.labelLarge,
    labelMedium: sora.labelMedium,
    labelSmall: sora.labelSmall,
  );

  return mixed.apply(
    bodyColor: kText,
    displayColor: kText,
  );
}

