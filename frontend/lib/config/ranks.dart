import 'package:flutter/material.dart';

enum RankTier { bronze, silver, gold, platinum, diamond, elite }

class TierStyle {
  final String name;
  final List<Color> colors;
  final Color glow;
  const TierStyle(this.name, this.colors, this.glow);

  LinearGradient get gradient => LinearGradient(
    colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight);
  Color get main => colors.first;
}

const Map<RankTier, TierStyle> tierStyles = {
  RankTier.bronze: TierStyle('Bronce', [Color(0xFFE8A165), Color(0xFF9A5424)], Color(0xFFCD7F32)),
  RankTier.silver: TierStyle('Plata', [Color(0xFFF1F4F9), Color(0xFF8E9AAF)], Color(0xFFC0C8D6)),
  RankTier.gold: TierStyle('Oro', [Color(0xFFFFE27A), Color(0xFFE09A00)], Color(0xFFFFC53D)),
  RankTier.platinum: TierStyle('Platino', [Color(0xFFA6F7EA), Color(0xFF14A99A)], Color(0xFF3FE0CB)),
  RankTier.diamond: TierStyle('Diamante', [Color(0xFF9AD8FF), Color(0xFF3D62FF)], Color(0xFF5B8CFF)),
  RankTier.elite: TierStyle('Élite', [Color(0xFFFF8BE3), Color(0xFF7A3DFF)], Color(0xFFD35CFF)),
};

/// Mirrors backend com.carvigym.api.ranking.entity.Rank.
class RankInfo {
  final String code;
  final RankTier tier;
  final int division; // 1-3, 0 for single-division tiers
  final int minPoints;
  const RankInfo(this.code, this.tier, this.division, this.minPoints);

  TierStyle get style => tierStyles[tier]!;
  String get numeral => const ['', 'I', 'II', 'III'][division];
  String get label => division == 0 ? style.name : '${style.name} $numeral';

  static const List<RankInfo> all = [
    RankInfo('BRONZE_1', RankTier.bronze, 1, 0),
    RankInfo('BRONZE_2', RankTier.bronze, 2, 100),
    RankInfo('BRONZE_3', RankTier.bronze, 3, 200),
    RankInfo('SILVER_1', RankTier.silver, 1, 400),
    RankInfo('SILVER_2', RankTier.silver, 2, 600),
    RankInfo('SILVER_3', RankTier.silver, 3, 800),
    RankInfo('GOLD_1', RankTier.gold, 1, 1100),
    RankInfo('GOLD_2', RankTier.gold, 2, 1400),
    RankInfo('GOLD_3', RankTier.gold, 3, 1700),
    RankInfo('PLATINUM_1', RankTier.platinum, 1, 2100),
    RankInfo('PLATINUM_2', RankTier.platinum, 2, 2500),
    RankInfo('PLATINUM_3', RankTier.platinum, 3, 3000),
    RankInfo('DIAMOND', RankTier.diamond, 0, 4000),
    RankInfo('ELITE', RankTier.elite, 0, 5500),
  ];

  static RankInfo of(String code) =>
      all.firstWhere((r) => r.code == code, orElse: () => all.first);

  int get index => all.indexOf(this);
  RankInfo? get next => index + 1 < all.length ? all[index + 1] : null;
}

/// Mirrors backend MuscleGroup, in display order.
const Map<String, String> muscleNames = {
  'CHEST': 'Pecho', 'BACK': 'Espalda', 'LATS': 'Dorsales', 'SHOULDERS': 'Hombros',
  'TRAPS': 'Trapecio', 'BICEPS': 'Bíceps', 'TRICEPS': 'Tríceps', 'FOREARMS': 'Antebrazos',
  'ABS': 'Abdomen', 'CORE': 'Core', 'QUADRICEPS': 'Cuádriceps', 'HAMSTRINGS': 'Isquios',
  'GLUTES': 'Glúteos', 'CALVES': 'Gemelos',
};

String muscleName(String code) => muscleNames[code] ?? code;

const Map<String, String> categoryNames = {
  'COMPOUND': 'Compuesto', 'ISOLATION': 'Aislamiento',
};

String categoryName(String code) => categoryNames[code] ?? code;
