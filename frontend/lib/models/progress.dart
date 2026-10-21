class LevelInfo {
  final int level;
  final int totalXp;
  final int levelXp;
  final int levelXpNeeded;

  const LevelInfo({required this.level, required this.totalXp, required this.levelXp,
    required this.levelXpNeeded});

  double get fraction => levelXpNeeded == 0 ? 0 : (levelXp / levelXpNeeded).clamp(0.0, 1.0);

  factory LevelInfo.fromJson(Map<String, dynamic> json) => LevelInfo(
    level: json['level'] ?? 1,
    totalXp: ((json['totalXp'] ?? 0) as num).toInt(),
    levelXp: ((json['levelXp'] ?? 0) as num).toInt(),
    levelXpNeeded: ((json['levelXpNeeded'] ?? 200) as num).toInt(),
  );
}

class XpItem {
  final String label;
  final int amount;
  const XpItem(this.label, this.amount);

  factory XpItem.fromJson(Map<String, dynamic> json) => XpItem(json['label'] ?? '', json['amount'] ?? 0);
}

/// What a finished workout earned.
class XpAward {
  final int total;
  final double multiplier;
  final List<XpItem> items;
  final int levelBefore;
  final int levelAfter;
  final LevelInfo level;
  final String league;

  const XpAward({required this.total, required this.multiplier, required this.items,
    required this.levelBefore, required this.levelAfter, required this.level, required this.league});

  bool get leveledUp => levelAfter > levelBefore;

  factory XpAward.fromJson(Map<String, dynamic> json) => XpAward(
    total: json['total'] ?? 0,
    multiplier: (json['multiplier'] ?? 1.0).toDouble(),
    items: ((json['items'] ?? []) as List).map((e) => XpItem.fromJson(e)).toList(),
    levelBefore: json['levelBefore'] ?? 1,
    levelAfter: json['levelAfter'] ?? 1,
    level: LevelInfo.fromJson(json['level'] ?? const {}),
    league: json['league'] ?? 'BRONZE',
  );
}

class XpEvent {
  final int amount;
  final String description;
  final DateTime? createdAt;
  const XpEvent(this.amount, this.description, this.createdAt);

  factory XpEvent.fromJson(Map<String, dynamic> json) => XpEvent(
    json['amount'] ?? 0, json['description'] ?? '',
    json['createdAt'] != null ? DateTime.tryParse(json['createdAt']) : null);
}

class Progress {
  final LevelInfo level;
  final int weekXp;
  final String league;
  final int leaguePosition;
  final int leagueSize;
  final DateTime? weekEndsAt;
  final String? lastResult;
  final String? lastResultFrom;
  final int? lastResultPosition;
  final String? lastResultWeek;
  final List<XpEvent> recentEvents;

  const Progress({required this.level, required this.weekXp, required this.league,
    required this.leaguePosition, required this.leagueSize, this.weekEndsAt, this.lastResult,
    this.lastResultFrom, this.lastResultPosition, this.lastResultWeek, this.recentEvents = const []});

  factory Progress.fromJson(Map<String, dynamic> json) => Progress(
    level: LevelInfo.fromJson(json['level'] ?? const {}),
    weekXp: ((json['weekXp'] ?? 0) as num).toInt(),
    league: json['league'] ?? 'BRONZE',
    leaguePosition: json['leaguePosition'] ?? 0,
    leagueSize: json['leagueSize'] ?? 0,
    weekEndsAt: json['weekEndsAt'] != null ? DateTime.tryParse(json['weekEndsAt']) : null,
    lastResult: json['lastResult'],
    lastResultFrom: json['lastResultFrom'],
    lastResultPosition: json['lastResultPosition'],
    lastResultWeek: json['lastResultWeek'],
    recentEvents: ((json['recentEvents'] ?? []) as List).map((e) => XpEvent.fromJson(e)).toList(),
  );
}

class LeagueStanding {
  final int position;
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final int weekXp;
  final int level;
  /// PROMOTE, DEMOTE or SAFE.
  final String zone;
  final bool me;

  const LeagueStanding({required this.position, required this.userId, required this.username,
    this.displayName, this.profileImageUrl, required this.weekXp, required this.level,
    required this.zone, required this.me});

  String get name => (displayName != null && displayName!.isNotEmpty) ? displayName! : username;

  factory LeagueStanding.fromJson(Map<String, dynamic> json) => LeagueStanding(
    position: json['position'] ?? 0,
    userId: json['userId'],
    username: json['username'] ?? '',
    displayName: json['displayName'],
    profileImageUrl: json['profileImageUrl'],
    weekXp: ((json['weekXp'] ?? 0) as num).toInt(),
    level: json['level'] ?? 1,
    zone: json['zone'] ?? 'SAFE',
    me: json['me'] ?? false,
  );
}

class LeagueTable {
  final String league;
  final DateTime? weekEndsAt;
  final int promoteCount;
  final int demoteCount;
  final List<LeagueStanding> standings;

  const LeagueTable({required this.league, this.weekEndsAt, required this.promoteCount,
    required this.demoteCount, required this.standings});

  factory LeagueTable.fromJson(Map<String, dynamic> json) => LeagueTable(
    league: json['league'] ?? 'BRONZE',
    weekEndsAt: json['weekEndsAt'] != null ? DateTime.tryParse(json['weekEndsAt']) : null,
    promoteCount: json['promoteCount'] ?? 0,
    demoteCount: json['demoteCount'] ?? 0,
    standings: ((json['standings'] ?? []) as List).map((e) => LeagueStanding.fromJson(e)).toList(),
  );
}
