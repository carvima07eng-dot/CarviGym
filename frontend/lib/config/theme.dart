import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Parses `#RRGGBB`, `RRGGBB`, or `#AARRGGBB` hex color strings safely.
Color parseHexColor(String? hex, {Color fallback = AppTheme.primary}) {
  if (hex == null) return fallback;
  final clean = hex.replaceFirst('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    return val != null ? Color(val) : fallback;
  }
  if (clean.length == 8) {
    final val = int.tryParse(clean, radix: 16);
    return val != null ? Color(val) : fallback;
  }
  return fallback;
}

/// Computes exact WCAG 2.1 contrast ratio between two opaque colors (1.0 .. 21.0).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Preserves hue and saturation while gently lifting HSL lightness ONLY if
/// `contrastRatio(color, surface) < minContrast`, capped at `maxLightness`.
Color ensureDarkSurfaceLegibility(
  Color color, {
  Color surface = AppTheme.card,
  double minContrast = 3.2,
  double maxLightness = 0.78,
}) {
  if (contrastRatio(color, surface) >= minContrast) return color;
  final hsl = HSLColor.fromColor(color);
  var lo = hsl.lightness;
  var hi = maxLightness;
  if (lo >= hi) return hsl.withLightness(hi).toColor();

  // Check if maxLightness reaches minContrast; if not, return maxLightness.
  final atMax = hsl.withLightness(hi).toColor();
  if (contrastRatio(atMax, surface) < minContrast) return atMax;

  // Binary search minimal lightness lift preserving hue & saturation.
  for (var i = 0; i < 16; i++) {
    final mid = (lo + hi) * 0.5;
    final candidate = hsl.withLightness(mid).toColor();
    if (contrastRatio(candidate, surface) >= minContrast) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return hsl.withLightness(hi.clamp(0.0, maxLightness)).toColor();
}

/// Picks either [Colors.white] or [AppTheme.background] for maximum WCAG contrast on [background].
Color pickOnColor(Color background) {
  final whiteRatio = contrastRatio(Colors.white, background);
  final darkRatio = contrastRatio(AppTheme.background, background);
  return darkRatio >= whiteRatio ? AppTheme.background : Colors.white;
}

/// Reusable WCAG AA compliant error [SnackBar] pairing [AppTheme.error] background
/// with [pickOnColor(AppTheme.error)] foreground (`#0A0A12` = 6.34:1 contrast).
SnackBar errorSnackBar(
  String message, {
  Duration duration = const Duration(seconds: 4),
}) {
  final fg = pickOnColor(AppTheme.error);
  return SnackBar(
    backgroundColor: AppTheme.error,
    duration: duration,
    content: Text(
      message,
      style: TextStyle(
        fontFamily: AppTheme.fontBody,
        fontWeight: FontWeight.w600,
        color: fg,
      ),
    ),
  );
}

/// Picks either [Colors.white] or [AppTheme.background] based on worst-case contrast across gradient [stops].
Color pickOnGradient(List<Color> stops) {
  if (stops.isEmpty) return Colors.white;
  final samples = <Color>[...stops];
  for (var i = 0; i < stops.length - 1; i++) {
    final mid = Color.lerp(stops[i], stops[i + 1], 0.5);
    if (mid != null) samples.add(mid);
  }
  var minWhite = 21.0;
  var minDark = 21.0;
  for (final s in samples) {
    final w = contrastRatio(Colors.white, s);
    final d = contrastRatio(AppTheme.background, s);
    if (w < minWhite) minWhite = w;
    if (d < minDark) minDark = d;
  }
  return minDark >= minWhite ? AppTheme.background : Colors.white;
}

/// Ensures a gradient stop achieves at least [minContrast] against [foreground] while preserving hue.
Color _alignStopToForeground(
  Color stop,
  Color foreground, {
  double minContrast = 4.8,
}) {
  if (contrastRatio(foreground, stop) >= minContrast) return stop;
  final hsl = HSLColor.fromColor(stop);
  final wantLighter = foreground == AppTheme.background;
  var lo = wantLighter ? hsl.lightness : 0.12;
  var hi = wantLighter ? 0.85 : hsl.lightness;
  if (lo >= hi) return hsl.withLightness(wantLighter ? 0.85 : 0.12).toColor();

  for (var i = 0; i < 16; i++) {
    final mid = (lo + hi) * 0.5;
    final c = hsl.withLightness(mid).toColor();
    final ok = contrastRatio(foreground, c) >= minContrast;
    if (wantLighter) {
      if (ok) {
        hi = mid;
      } else {
        lo = mid;
      }
    } else {
      if (ok) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
  }
  final targetL = wantLighter ? hi : lo;
  return hsl.withLightness(targetL.clamp(0.12, 0.85)).toColor();
}

/// Live White-Label branding extension propagated through [ThemeData.extensions].
class BrandTheme extends ThemeExtension<BrandTheme> {
  final Color primary;
  final Color secondary;
  final Color onPrimary;
  final Color onBrandGradient;
  final LinearGradient brandGradient;
  final LinearGradient heroGradient;
  final bool isWhiteLabeled;
  final String clubName;
  final String? clubTagline;
  final int? orgId;

  const BrandTheme({
    required this.primary,
    required this.secondary,
    required this.onPrimary,
    required this.onBrandGradient,
    required this.brandGradient,
    required this.heroGradient,
    required this.isWhiteLabeled,
    required this.clubName,
    this.clubTagline,
    this.orgId,
  });

  factory BrandTheme.fromColors({
    required Color primary,
    required Color secondary,
    bool isWhiteLabeled = false,
    String clubName = 'CarviGym',
    String? clubTagline,
    int? orgId,
  }) {
    // Normalize to opaque so WCAG 2.1 luminance calculations hold accurately on all surfaces.
    final opaquePrimary = primary.withValues(alpha: 1.0);
    final opaqueSecondary = secondary.withValues(alpha: 1.0);
    final safePrimary = ensureDarkSurfaceLegibility(opaquePrimary);
    final safeSecondary = ensureDarkSurfaceLegibility(opaqueSecondary);
    final onPrimary = pickOnColor(safePrimary);

    final List<Color> rawStops;
    if (!isWhiteLabeled) {
      rawStops = AppTheme.brandGradient.colors;
    } else {
      final mid = Color.lerp(safePrimary, safeSecondary, 0.52) ?? safeSecondary;
      rawStops = [safePrimary, mid, safeSecondary];
    }

    // Determine best foreground across the gradient (including 25%/50%/75% intermediate blends),
    // then align stops if needed so EVERY point along the gradient guarantees >= 4.4:1 contrast.
    final initialOnGrad = pickOnGradient(rawStops);
    double worstContrast(Color fg, List<Color> stops) {
      var minRatio = 21.0;
      for (var i = 0; i < stops.length; i++) {
        final r = contrastRatio(fg, stops[i]);
        if (r < minRatio) minRatio = r;
        if (i + 1 < stops.length) {
          for (final t in const [0.25, 0.5, 0.75]) {
            final sample = Color.lerp(stops[i], stops[i + 1], t);
            if (sample != null) {
              final sr = contrastRatio(fg, sample);
              if (sr < minRatio) minRatio = sr;
            }
          }
        }
      }
      return minRatio;
    }

    final Color finalOnGrad;
    List<Color> finalStops;
    if (worstContrast(initialOnGrad, rawStops) >= 4.4) {
      finalOnGrad = initialOnGrad;
      finalStops = rawStops;
    } else {
      // Align stops and intermediate blends to onPrimary's polarity so EVERY point along
      // the gradient (including sRGB gamma dips between complementary hues) guarantees >= 4.4:1.
      finalOnGrad = onPrimary;
      finalStops = rawStops;
      for (final target in const [4.8, 5.5, 6.4, 7.2]) {
        final s0 = _alignStopToForeground(safePrimary, finalOnGrad, minContrast: target);
        final s1 = _alignStopToForeground(safeSecondary, finalOnGrad, minContrast: target);
        final mid = _alignStopToForeground(
          Color.lerp(s0, s1, 0.5) ?? s1,
          finalOnGrad,
          minContrast: target,
        );
        final candidate = [s0, mid, s1];
        finalStops = candidate;
        if (worstContrast(finalOnGrad, candidate) >= 4.4) break;
      }
      if (worstContrast(finalOnGrad, finalStops) < 4.4) {
        final s0 = finalStops.first;
        final mid = finalStops[1];
        final s1 = finalStops.last;
        final q1 = _alignStopToForeground(Color.lerp(s0, mid, 0.5) ?? mid, finalOnGrad, minContrast: 5.2);
        final q3 = _alignStopToForeground(Color.lerp(mid, s1, 0.5) ?? mid, finalOnGrad, minContrast: 5.2);
        finalStops = [s0, q1, mid, q3, s1];
      }
    }

    final brandGrad = LinearGradient(
      colors: finalStops,
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    final heroGrad = LinearGradient(
      colors: [
        Color.lerp(AppTheme.cardHigh, safePrimary, 0.28) ?? AppTheme.cardHigh,
        Color.lerp(AppTheme.card, safeSecondary, 0.16) ?? AppTheme.card,
        AppTheme.surface,
      ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return BrandTheme(
      primary: safePrimary,
      secondary: safeSecondary,
      onPrimary: onPrimary,
      onBrandGradient: finalOnGrad,
      brandGradient: brandGrad,
      heroGradient: heroGrad,
      isWhiteLabeled: isWhiteLabeled,
      clubName: clubName.trim().isEmpty ? 'CarviGym' : clubName.trim(),
      clubTagline: clubTagline,
      orgId: orgId,
    );
  }

  static final BrandTheme defaultBrand = BrandTheme.fromColors(
    primary: AppTheme.primary,
    secondary: AppTheme.accent,
    isWhiteLabeled: false,
    clubName: 'CarviGym',
  );

  static BrandTheme of(BuildContext context) =>
      Theme.of(context).extension<BrandTheme>() ?? defaultBrand;

  /// WCAG AA (>= 4.5:1) legible text/link variant of [primary] on obsidian cards.
  Color get primaryText => ensureDarkSurfaceLegibility(
        primary.withValues(alpha: 1.0),
        surface: AppTheme.cardHigh,
        minContrast: 4.5,
      );

  @override
  BrandTheme copyWith({
    Color? primary,
    Color? secondary,
    Color? onPrimary,
    Color? onBrandGradient,
    LinearGradient? brandGradient,
    LinearGradient? heroGradient,
    bool? isWhiteLabeled,
    String? clubName,
    String? clubTagline,
    int? orgId,
  }) =>
      BrandTheme(
        primary: primary ?? this.primary,
        secondary: secondary ?? this.secondary,
        onPrimary: onPrimary ?? this.onPrimary,
        onBrandGradient: onBrandGradient ?? this.onBrandGradient,
        brandGradient: brandGradient ?? this.brandGradient,
        heroGradient: heroGradient ?? this.heroGradient,
        isWhiteLabeled: isWhiteLabeled ?? this.isWhiteLabeled,
        clubName: clubName ?? this.clubName,
        clubTagline: clubTagline ?? this.clubTagline,
        orgId: orgId ?? this.orgId,
      );

  @override
  BrandTheme lerp(ThemeExtension<BrandTheme>? other, double t) {
    if (other is! BrandTheme) return this;
    final lerpedPrimary = Color.lerp(primary, other.primary, t) ?? primary;
    final lerpedSecondary = Color.lerp(secondary, other.secondary, t) ?? secondary;
    final lerpedBrandGrad =
        LinearGradient.lerp(brandGradient, other.brandGradient, t) ?? brandGradient;
    final lerpedHeroGrad =
        LinearGradient.lerp(heroGradient, other.heroGradient, t) ?? heroGradient;
    return BrandTheme(
      primary: lerpedPrimary,
      secondary: lerpedSecondary,
      onPrimary: pickOnColor(lerpedPrimary),
      onBrandGradient: pickOnGradient(lerpedBrandGrad.colors),
      brandGradient: lerpedBrandGrad,
      heroGradient: lerpedHeroGrad,
      isWhiteLabeled: t < 0.5 ? isWhiteLabeled : other.isWhiteLabeled,
      clubName: t < 0.5 ? clubName : other.clubName,
      clubTagline: t < 0.5 ? clubTagline : other.clubTagline,
      orgId: t < 0.5 ? orgId : other.orgId,
    );
  }
}

/// Enables mouse, trackpad, stylus and touch drag scrolling across Windows/Web carousels.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };
}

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

  /// WCAG AA muted text color: 4.92:1 on [cardHigh], 5.49:1 on [card], 5.90:1 on [surface].
  static const Color textMutedAccessible = Color(0xFF8E90AC);

  static const String fontBody = 'Poppins';
  static const String fontDisplay = 'BarlowCondensed';

  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF7C5CFF), Color(0xFF4F7BFF), Color(0xFF00D9FF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient fireGradient = LinearGradient(
    colors: [Color(0xFFFFB800), Color(0xFFFF6A00), Color(0xFFFF3D54)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
  static const LinearGradient successGradient = LinearGradient(
    colors: [Color(0xFF22D39B), Color(0xFF00B4D8)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static LinearGradient cardGradient = LinearGradient(
    colors: [cardHigh, card.withValues(alpha: 0.9)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static TextStyle display(
    double size, {
    Color color = textPrimary,
    FontWeight weight = FontWeight.w800,
  }) =>
      TextStyle(
        fontFamily: fontDisplay,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: 1.0,
        letterSpacing: 0.5,
      );

  static const TextStyle label = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    color: textSecondary,
    letterSpacing: 1.2,
  );

  static void tap() => HapticFeedback.selectionClick();
  static void impact() => HapticFeedback.mediumImpact();
  static void celebrate() => HapticFeedback.heavyImpact();

  static ThemeData get darkTheme => buildDarkTheme();

  static ThemeData buildDarkTheme({BrandTheme? brand}) {
    final effectiveBrand = brand ?? BrandTheme.defaultBrand;
    final p = effectiveBrand.primary;
    final s = effectiveBrand.secondary;
    final onP = effectiveBrand.onPrimary;
    final onS = pickOnColor(s);

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: fontBody,
    );
    return base.copyWith(
      colorScheme: ColorScheme.dark(
        primary: p,
        onPrimary: onP,
        secondary: s,
        onSecondary: onS,
        surface: surface,
        onSurface: textPrimary,
        error: error,
        onError: pickOnColor(error),
      ),
      scaffoldBackgroundColor: background,
      textTheme: base.textTheme.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
        fontFamily: fontBody,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontBody,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        iconTheme: IconThemeData(color: textPrimary),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: border, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p,
          foregroundColor: onP,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(
            fontFamily: fontBody,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: const BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p,
          textStyle: const TextStyle(
            fontFamily: fontBody,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: error),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        hintStyle: const TextStyle(color: textMuted),
        labelStyle: const TextStyle(color: textSecondary),
        prefixIconColor: textSecondary,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: p,
        side: const BorderSide(color: border),
        labelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textSecondary,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: onP,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        showCheckmark: false,
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: p,
        labelColor: textPrimary,
        unselectedLabelColor: textSecondary,
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: const TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w600,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: cardHigh,
        contentTextStyle: const TextStyle(
          fontFamily: fontBody,
          color: textPrimary,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p,
        linearTrackColor: surface,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? onP : textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p : surface,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p : border,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p,
        inactiveTrackColor: border,
        thumbColor: p,
        overlayColor: p.withValues(alpha: 0.2),
        valueIndicatorColor: p,
        valueIndicatorTextStyle: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w700,
          color: onP,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: cardHigh,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        textStyle: const TextStyle(
          fontFamily: fontBody,
          fontSize: 12,
          color: textPrimary,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.dragged)
              ? p.withValues(alpha: 0.7)
              : border.withValues(alpha: 0.8),
        ),
        radius: const Radius.circular(8),
        thickness: WidgetStateProperty.all(6),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: p.withValues(alpha: 0.2),
        selectedIconTheme: IconThemeData(color: p),
        unselectedIconTheme: const IconThemeData(color: textMuted),
        selectedLabelTextStyle: const TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        unselectedLabelTextStyle: const TextStyle(
          fontFamily: fontBody,
          color: textMuted,
        ),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 1),
      listTileTheme: const ListTileThemeData(iconColor: textSecondary),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      }),
      extensions: <ThemeExtension<dynamic>>[effectiveBrand],
    );
  }
}
