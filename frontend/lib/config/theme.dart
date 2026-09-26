import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppTheme {
  // Surfaces
  static const Color background = Color(0xFF0A0A12);
  static const Color surface = Color(0xFF13131F);
  static const Color card = Color(0xFF1A1A2A);
  static const Color cardHigh = Color(0xFF232338);
  static const Color border = Color(0xFF2A2A42);

  // Brand
  static const Color primary = Color(0xFF7C5CFF);
  static const Color primaryDark = Color(0xFF5B3FE0);
  static const Color accent = Color(0xFF00D9FF);
  static const Color hot = Color(0xFFFF4D8D);

  // Feedback
  static const Color success = Color(0xFF22D39B);
  static const Color warning = Color(0xFFFFC53D);
  static const Color error = Color(0xFFFF5470);
  static const Color fire = Color(0xFFFF8A00);

  // Text
  static const Color textPrimary = Color(0xFFF5F6FA);
  static const Color textSecondary = Color(0xFF9A9BB5);
  static const Color textMuted = Color(0xFF6B6C85);

  static const String fontBody = 'Poppins';
  static const String fontDisplay = 'BarlowCondensed';

  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF7C5CFF), Color(0xFF4F7BFF), Color(0xFF00D9FF)],
    begin: Alignment.topLeft, end: Alignment.bottomRight,
  );
  static const LinearGradient fireGradient = LinearGradient(
    colors: [Color(0xFFFFB800), Color(0xFFFF6A00), Color(0xFFFF3D54)],
    begin: Alignment.topCenter, end: Alignment.bottomCenter,
  );
  static const LinearGradient successGradient = LinearGradient(
    colors: [Color(0xFF22D39B), Color(0xFF00B4D8)],
    begin: Alignment.topLeft, end: Alignment.bottomRight,
  );
  static LinearGradient cardGradient = LinearGradient(
    colors: [cardHigh, card.withValues(alpha: 0.9)],
    begin: Alignment.topLeft, end: Alignment.bottomRight,
  );

  static TextStyle display(double size, {Color color = textPrimary, FontWeight weight = FontWeight.w800}) =>
      TextStyle(fontFamily: fontDisplay, fontSize: size, fontWeight: weight, color: color,
        height: 1.0, letterSpacing: 0.5);

  static const TextStyle label = TextStyle(
    fontSize: 11, fontWeight: FontWeight.w600, color: textSecondary, letterSpacing: 1.2);

  static void tap() => HapticFeedback.selectionClick();
  static void impact() => HapticFeedback.mediumImpact();
  static void celebrate() => HapticFeedback.heavyImpact();

  static ThemeData get darkTheme {
    final base = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: fontBody);
    return base.copyWith(
      colorScheme: const ColorScheme.dark(
        primary: primary, secondary: accent, surface: surface, error: error,
        onPrimary: Colors.white, onSurface: textPrimary,
      ),
      scaffoldBackgroundColor: background,
      textTheme: base.textTheme.apply(bodyColor: textPrimary, displayColor: textPrimary,
        fontFamily: fontBody),
      appBarTheme: const AppBarTheme(
        backgroundColor: background, surfaceTintColor: Colors.transparent,
        elevation: 0, scrolledUnderElevation: 0, centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: fontBody, fontSize: 20,
          fontWeight: FontWeight.w700, color: textPrimary),
        iconTheme: IconThemeData(color: textPrimary),
      ),
      cardTheme: CardThemeData(
        color: card, elevation: 0, margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: border, width: 1)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary, foregroundColor: Colors.white, elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontFamily: fontBody, fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary, side: const BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary,
          textStyle: const TextStyle(fontFamily: fontBody, fontWeight: FontWeight.w600)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: primary, width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: error)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        hintStyle: const TextStyle(color: textMuted),
        labelStyle: const TextStyle(color: textSecondary),
        prefixIconColor: textSecondary,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface, selectedColor: primary,
        side: const BorderSide(color: border),
        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: textSecondary),
        secondaryLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        showCheckmark: false,
      ),
      tabBarTheme: const TabBarThemeData(
        indicatorColor: primary, labelColor: textPrimary, unselectedLabelColor: textMuted,
        dividerColor: Colors.transparent, indicatorSize: TabBarIndicatorSize.label,
        labelStyle: TextStyle(fontFamily: fontBody, fontWeight: FontWeight.w600),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: card, surfaceTintColor: Colors.transparent, showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card, surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating, backgroundColor: cardHigh,
        contentTextStyle: const TextStyle(fontFamily: fontBody, color: textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: primary, linearTrackColor: surface),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? primary : surface),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 1),
      listTileTheme: const ListTileThemeData(iconColor: textSecondary),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      }),
    );
  }
}
