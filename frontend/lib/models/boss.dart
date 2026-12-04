class BossContributor {
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final double totalDamage;
  final int hits;
  final int criticalHits;
  final double sharePercent;
  final bool me;

  const BossContributor({
    required this.userId,
    required this.username,
    this.displayName,
    this.profileImageUrl,
    required this.totalDamage,
    required this.hits,
    required this.criticalHits,
    required this.sharePercent,
    this.me = false,
  });

  String get name => (displayName != null && displayName!.isNotEmpty) ? displayName! : username;

  factory BossContributor.fromJson(Map<String, dynamic> json) => BossContributor(
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
        totalDamage: (json['totalDamage'] as num?)?.toDouble() ?? 0.0,
        hits: (json['hits'] as num?)?.toInt() ?? 0,
        criticalHits: (json['criticalHits'] as num?)?.toInt() ?? 0,
        sharePercent: (json['sharePercent'] as num?)?.toDouble() ?? 0.0,
        me: json['me'] as bool? ?? false,
      );
}

class BossHit {
  final int id;
  final int bossId;
  final String bossName;
  final double bossCurrentHp;
  final double bossMaxHp;
  final bool bossDefeated;
  final bool justDefeated;
  final int userId;
  final String username;
  final String? displayName;
  final double damage;
  final bool critical;
  final bool verifiedBonus;
  final bool readinessBuff;
  final int rewardXp;
  final String headline;
  final String? createdAt;

  const BossHit({
    required this.id,
    required this.bossId,
    required this.bossName,
    required this.bossCurrentHp,
    required this.bossMaxHp,
    required this.bossDefeated,
    required this.justDefeated,
    required this.userId,
    required this.username,
    this.displayName,
    required this.damage,
    required this.critical,
    required this.verifiedBonus,
    this.readinessBuff = false,
    this.rewardXp = 0,
    required this.headline,
    this.createdAt,
  });

  factory BossHit.fromJson(Map<String, dynamic> json) => BossHit(
        id: (json['id'] as num?)?.toInt() ?? 0,
        bossId: (json['bossId'] as num?)?.toInt() ?? 0,
        bossName: json['bossName']?.toString() ?? '',
        bossCurrentHp: (json['bossCurrentHp'] as num?)?.toDouble() ?? 0.0,
        bossMaxHp: (json['bossMaxHp'] as num?)?.toDouble() ?? 1.0,
        bossDefeated: json['bossDefeated'] as bool? ?? false,
        justDefeated: json['justDefeated'] as bool? ?? false,
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        damage: (json['damage'] as num?)?.toDouble() ?? 0.0,
        critical: json['critical'] as bool? ?? false,
        verifiedBonus: json['verifiedBonus'] as bool? ?? false,
        readinessBuff: json['readinessBuff'] as bool? ?? false,
        rewardXp: (json['rewardXp'] as num?)?.toInt() ?? 0,
        headline: json['headline']?.toString() ?? '',
        createdAt: json['createdAt']?.toString(),
      );
}

class BossFight {
  final int id;
  final String weekStart;
  final String? weekEndsAt;
  final String name;
  final String title;
  final String theme;
  final double maxHp;
  final double currentHp;
  final double hpPercent;
  final bool defeated;
  final String? defeatedAt;
  final int rewardXp;
  final int totalContributors;
  final double myDamage;
  final List<BossContributor> leaderboard;
  final List<BossHit> recentHits;

  const BossFight({
    required this.id,
    required this.weekStart,
    this.weekEndsAt,
    required this.name,
    required this.title,
    required this.theme,
    required this.maxHp,
    required this.currentHp,
    required this.hpPercent,
    required this.defeated,
    this.defeatedAt,
    required this.rewardXp,
    required this.totalContributors,
    required this.myDamage,
    this.leaderboard = const [],
    this.recentHits = const [],
  });

  double get hpFraction => maxHp <= 0 ? 0.0 : (currentHp / maxHp).clamp(0.0, 1.0);

  factory BossFight.fromJson(Map<String, dynamic> json) => BossFight(
        id: (json['id'] as num?)?.toInt() ?? 0,
        weekStart: json['weekStart']?.toString() ?? '',
        weekEndsAt: json['weekEndsAt']?.toString(),
        name: json['name']?.toString() ?? 'Boss Semanal',
        title: json['title']?.toString() ?? '',
        theme: json['theme']?.toString() ?? 'FIRE',
        maxHp: (json['maxHp'] as num?)?.toDouble() ?? 1.0,
        currentHp: (json['currentHp'] as num?)?.toDouble() ?? 0.0,
        hpPercent: (json['hpPercent'] as num?)?.toDouble() ?? 0.0,
        defeated: json['defeated'] as bool? ?? false,
        defeatedAt: json['defeatedAt']?.toString(),
        rewardXp: (json['rewardXp'] as num?)?.toInt() ?? 250,
        totalContributors: (json['totalContributors'] as num?)?.toInt() ?? 0,
        myDamage: (json['myDamage'] as num?)?.toDouble() ?? 0.0,
        leaderboard: (json['leaderboard'] as List?)
                ?.whereType<Map>()
                .map((e) => BossContributor.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        recentHits: (json['recentHits'] as List?)
                ?.whereType<Map>()
                .map((e) => BossHit.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
      );
}
