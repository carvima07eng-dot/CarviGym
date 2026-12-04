class LevelInfo {
  final int level;
  final int totalXp;
  final int levelXp;
  final int levelXpNeeded;

  const LevelInfo({required this.level, required this.totalXp, required this.levelXp,
    required this.levelXpNeeded});

  double get fraction => levelXpNeeded == 0 ? 0 : (levelXp / levelXpNeeded).clamp(0.0, 1.0);

  factory LevelInfo.fromJson(Map<String, dynamic> json) => LevelInfo(
        level: (json['level'] as num?)?.toInt() ?? 1,
        totalXp: (json['totalXp'] as num?)?.toInt() ?? 0,
        levelXp: (json['levelXp'] as num?)?.toInt() ?? 0,
        levelXpNeeded: (json['levelXpNeeded'] as num?)?.toInt() ?? 200,
      );
}

class XpItem {
  final String label;
  final int amount;
  const XpItem(this.label, this.amount);

  factory XpItem.fromJson(Map<String, dynamic> json) => XpItem(
        json['label']?.toString() ?? '',
        (json['amount'] as num?)?.toInt() ?? 0,
      );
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
        total: (json['total'] as num?)?.toInt() ?? 0,
        multiplier: (json['multiplier'] as num?)?.toDouble() ?? 1.0,
        items: ((json['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => XpItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        levelBefore: (json['levelBefore'] as num?)?.toInt() ?? 1,
        levelAfter: (json['levelAfter'] as num?)?.toInt() ?? 1,
        level: LevelInfo.fromJson(
          json['level'] is Map ? Map<String, dynamic>.from(json['level'] as Map) : const {},
        ),
        league: json['league']?.toString() ?? 'BRONZE',
      );
}

class XpEvent {
  final int amount;
  final String description;
  final DateTime? createdAt;
  const XpEvent(this.amount, this.description, this.createdAt);

  factory XpEvent.fromJson(Map<String, dynamic> json) => XpEvent(
        (json['amount'] as num?)?.toInt() ?? 0,
        json['description']?.toString() ?? '',
        json['createdAt'] != null ? DateTime.tryParse(json['createdAt'].toString()) : null,
      );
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
        level: LevelInfo.fromJson(
          json['level'] is Map ? Map<String, dynamic>.from(json['level'] as Map) : const {},
        ),
        weekXp: (json['weekXp'] as num?)?.toInt() ?? 0,
        league: json['league']?.toString() ?? 'BRONZE',
        leaguePosition: (json['leaguePosition'] as num?)?.toInt() ?? 0,
        leagueSize: (json['leagueSize'] as num?)?.toInt() ?? 0,
        weekEndsAt: json['weekEndsAt'] != null ? DateTime.tryParse(json['weekEndsAt'].toString()) : null,
        lastResult: json['lastResult']?.toString(),
        lastResultFrom: json['lastResultFrom']?.toString(),
        lastResultPosition: (json['lastResultPosition'] as num?)?.toInt(),
        lastResultWeek: json['lastResultWeek']?.toString(),
        recentEvents: ((json['recentEvents'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => XpEvent.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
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
        position: (json['position'] as num?)?.toInt() ?? 0,
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
        weekXp: (json['weekXp'] as num?)?.toInt() ?? 0,
        level: (json['level'] as num?)?.toInt() ?? 1,
        zone: json['zone']?.toString() ?? 'SAFE',
        me: json['me'] as bool? ?? false,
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
        league: json['league']?.toString() ?? 'BRONZE',
        weekEndsAt: json['weekEndsAt'] != null ? DateTime.tryParse(json['weekEndsAt'].toString()) : null,
        promoteCount: (json['promoteCount'] as num?)?.toInt() ?? 0,
        demoteCount: (json['demoteCount'] as num?)?.toInt() ?? 0,
        standings: ((json['standings'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => LeagueStanding.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}
