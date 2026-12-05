import 'package:flutter/material.dart';
import 'theme.dart';

/// Responsive layout tier thresholds for CarviGym v4.0.0.
abstract final class AppBreakpoints {
  static const double mobileMax = 679.0;
  static const double tablet = 680.0;
  static const double desktop = 1024.0;
  static const double wide = 1400.0;

  static bool isMobile(double width) => width < tablet;
  static bool isTablet(double width) => width >= tablet && width < desktop;
  static bool isDesktop(double width) => width >= desktop;
  static bool isWide(double width) => width >= wide;
}

/// Strict 4pt spatial rhythm grid.
abstract final class AppSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
  static const double hero = 32.0;
}

/// Consistent obsidian surface corner radii.
abstract final class AppRadii {
  static const double chip = 10.0;
  static const double control = 14.0;
  static const double cardSm = 18.0;
  static const double card = 22.0;
  static const double hero = 28.0;
  static const double sheet = 30.0;
  static const double dock = 30.0;
  static const double pill = 999.0;
}

/// Tactile motion timing & spring curves (always pair with reduced-motion guard).
abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 520);
  static const Duration stagger = Duration(milliseconds: 35);

  static const Curve curveStandard = Curves.easeOutCubic;
  static const Curve curveSpring = Curves.easeOutBack;

  /// Returns [Duration.zero] when the platform requests reduced motion.
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Semantic typography scale strictly restricted to bundled font weights:
/// - `Poppins`: 400 (Regular), 500 (Medium), 600 (SemiBold), 700 (Bold)
/// - `BarlowCondensed`: 600 (SemiBold), 700 (Bold), 800 (ExtraBold)
///
/// Enforces a hard readability floor of `>= 11px` across all labels & captions.
abstract final class AppText {
  static const TextStyle heroDisplay = TextStyle(
    fontFamily: AppTheme.fontDisplay,
    fontSize: 38,
    fontWeight: FontWeight.w800,
    height: 1.0,
    letterSpacing: 0.4,
    color: AppTheme.textPrimary,
  );

  static const TextStyle kpiLarge = TextStyle(
    fontFamily: AppTheme.fontDisplay,
    fontSize: 28,
    fontWeight: FontWeight.w800,
    height: 1.05,
    letterSpacing: 0.3,
    color: AppTheme.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: AppTheme.fontBody,
    fontSize: 17.5,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: -0.25,
    color: AppTheme.textPrimary,
  );

  static const TextStyle cardTitle = TextStyle(
    fontFamily: AppTheme.fontBody,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: -0.1,
    color: AppTheme.textPrimary,
  );

  static const TextStyle body = TextStyle(
    fontFamily: AppTheme.fontBody,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.45,
    color: AppTheme.textPrimary,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: AppTheme.fontBody,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 1.35,
    color: AppTheme.textSecondary,
  );

  static const TextStyle overline = TextStyle(
    fontFamily: AppTheme.fontBody,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 1.2,
    color: AppTheme.textSecondary,
  );
}
