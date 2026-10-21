import 'package:flutter/material.dart';

class LeagueStyle {
  final String code;
  final String label;
  final List<Color> colors;
  final IconData icon;
  const LeagueStyle(this.code, this.label, this.colors, this.icon);

  Color get glow => colors.first;
  LinearGradient get gradient =>
      LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight);
}

/// Weekly leagues, lowest first; mirrors the backend League enum.
const leagues = [
  LeagueStyle('BRONZE', 'Bronce', [Color(0xFFE6A774), Color(0xFF8A4B22)], Icons.shield_rounded),
  LeagueStyle('SILVER', 'Plata', [Color(0xFFEFF3F8), Color(0xFF8592A3)], Icons.bolt_rounded),
  LeagueStyle('GOLD', 'Oro', [Color(0xFFFFE27A), Color(0xFFE09A00)], Icons.star_rounded),
  LeagueStyle('SAPPHIRE', 'Zafiro', [Color(0xFF6CB6FF), Color(0xFF1E4FD8)], Icons.water_drop_rounded),
  LeagueStyle('RUBY', 'Rubí', [Color(0xFFFF7A98), Color(0xFFB0103A)], Icons.local_fire_department_rounded),
  LeagueStyle('EMERALD', 'Esmeralda', [Color(0xFF5BEBB0), Color(0xFF0B8F5E)], Icons.eco_rounded),
  LeagueStyle('DIAMOND', 'Diamante', [Color(0xFFB9F3FF), Color(0xFF7C5CFF)], Icons.diamond_rounded),
];

LeagueStyle leagueStyle(String code) =>
    leagues.firstWhere((l) => l.code == code, orElse: () => leagues.first);

int leagueIndex(String code) {
  final i = leagues.indexWhere((l) => l.code == code);
  return i < 0 ? 0 : i;
}
