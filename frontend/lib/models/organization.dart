import 'boss.dart';
import 'coaching.dart';

DateTime? _parseDateTime(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString());

class OrganizationSummary {
  final int id;
  final String name;
  final String slug;
  final String orgType; // GYM | CORPORATE | STUDIO | CHAIN
  final String inviteCode;
  final String? tagline;
  final String? description;
  final String? city;
  final String? address;
  final String? logoUrl;
  final String brandColor;
  final String secondaryColor;
  final String subscriptionTier; // STARTER | PRO | ENTERPRISE
  final String effectiveSubscriptionTier; // STARTER | PRO | ENTERPRISE
  final String billingCycle; // MONTHLY | ANNUAL
  final String? trialTier;
  final DateTime? trialEndsAt;
  final bool isDemo;
  final int? parentOrganizationId;
  final String? siteLabel;
  final bool requireJoinApproval;
  final int maxMembers;
  final int maxStaffSeats;
  final int maxCapacity;
  final double monthlyFeeEur;
  final int memberCount;
  final int currentOccupancy;
  final String? myRole; // OWNER | ADMIN | COACH | MEMBER
  final String? myMembershipStatus; // ACTIVE | TRIAL | PENDING | PAUSED | EXPIRED | LEFT
  final String? myPlanName;
  final String? myDepartment;
  final bool myShareWellnessAggregate;
  final String? myPassToken;
  final String? myQrPayload;
  final List<String> includedFeatures;
  final String? defaultDepartments;
  final int? billableSeatsUsed;
  final int? staffCount;

  const OrganizationSummary({
    required this.id,
    required this.name,
    required this.slug,
    required this.orgType,
    required this.inviteCode,
    this.tagline,
    this.description,
    this.city,
    this.address,
    this.logoUrl,
    this.brandColor = '#7C5CFF',
    this.secondaryColor = '#00D9FF',
    this.subscriptionTier = 'PRO',
    String? effectiveSubscriptionTier,
    this.billingCycle = 'MONTHLY',
    this.trialTier,
    this.trialEndsAt,
    this.isDemo = false,
    this.parentOrganizationId,
    this.siteLabel,
    this.requireJoinApproval = false,
    this.maxMembers = 500,
    this.maxStaffSeats = 15,
    this.maxCapacity = 80,
    this.monthlyFeeEur = 49.0,
    this.memberCount = 0,
    this.currentOccupancy = 0,
    this.myRole,
    this.myMembershipStatus,
    this.myPlanName,
    this.myDepartment,
    this.myShareWellnessAggregate = false,
    this.myPassToken,
    this.myQrPayload,
    this.includedFeatures = const [],
    this.defaultDepartments,
    this.billableSeatsUsed,
    this.staffCount,
  }) : effectiveSubscriptionTier = effectiveSubscriptionTier ?? subscriptionTier;

  bool get isCorporate => orgType == 'CORPORATE';
  bool get isStudio => orgType == 'STUDIO';
  bool get isChain => orgType == 'CHAIN';
  bool get isStaff => myRole == 'OWNER' || myRole == 'ADMIN' || myRole == 'COACH';
  bool get isOperationalStaff => isStaff && myMembershipStatus == 'ACTIVE';
  bool get isAdmin => myRole == 'OWNER' || myRole == 'ADMIN';
  bool get isOwner => myRole == 'OWNER';
  bool get isTrialActive =>
      trialTier != null && trialEndsAt != null && trialEndsAt!.isAfter(DateTime.now());

  /// Convenience aliases for feature-gating and UI display.
  String get effectiveTier => effectiveSubscriptionTier;
  List<String> get enabledFeatures => includedFeatures;
  int get maxStaff => maxStaffSeats;
  bool hasFeature(String feature) => includedFeatures.contains(feature);

  String get memberLabel => switch (orgType.toUpperCase()) {
        'CORPORATE' => 'Empleados',
        'STUDIO' => 'Atletas',
        _ => 'Socios',
      };

  String get kpiMode => isCorporate ? 'WELLBEING' : 'MRR';

  factory OrganizationSummary.fromJson(Map<String, dynamic> j) {
    final baseTier = j['subscriptionTier']?.toString() ?? 'PRO';
    final effectiveTier = j['effectiveSubscriptionTier']?.toString() ??
        j['effectiveTier']?.toString() ??
        baseTier;
    final rawFeatures = j['includedFeatures'] ?? j['enabledFeatures'];
    return OrganizationSummary(
      id: (j['id'] as num?)?.toInt() ?? 0,
      name: j['name']?.toString() ?? '',
      slug: j['slug']?.toString() ?? '',
      orgType: j['orgType']?.toString() ?? 'GYM',
      inviteCode: j['inviteCode']?.toString() ?? '',
      tagline: j['tagline']?.toString(),
      description: j['description']?.toString(),
      city: j['city']?.toString(),
      address: j['address']?.toString(),
      logoUrl: j['logoUrl']?.toString(),
      brandColor: j['brandColor']?.toString() ?? '#7C5CFF',
      secondaryColor: j['secondaryColor']?.toString() ?? '#00D9FF',
      subscriptionTier: baseTier,
      effectiveSubscriptionTier: effectiveTier,
      billingCycle: j['billingCycle']?.toString() ?? 'MONTHLY',
      trialTier: j['trialTier']?.toString(),
      trialEndsAt: _parseDateTime(j['trialEndsAt']),
      isDemo: j['isDemo'] as bool? ?? false,
      parentOrganizationId: (j['parentOrganizationId'] as num?)?.toInt(),
      siteLabel: j['siteLabel']?.toString(),
      requireJoinApproval: j['requireJoinApproval'] as bool? ?? false,
      maxMembers: (j['maxMembers'] as num?)?.toInt() ?? 500,
      maxStaffSeats:
          (j['maxStaffSeats'] as num?)?.toInt() ?? (j['maxStaff'] as num?)?.toInt() ?? 15,
      maxCapacity: (j['maxCapacity'] as num?)?.toInt() ?? 80,
      monthlyFeeEur: (j['monthlyFeeEur'] as num?)?.toDouble() ?? 49.0,
      memberCount: (j['memberCount'] as num?)?.toInt() ?? 0,
      currentOccupancy: (j['currentOccupancy'] as num?)?.toInt() ?? 0,
      myRole: j['myRole']?.toString(),
      myMembershipStatus: j['myMembershipStatus']?.toString(),
      myPlanName: j['myPlanName']?.toString(),
      myDepartment: j['myDepartment']?.toString(),
      myShareWellnessAggregate: j['myShareWellnessAggregate'] as bool? ?? false,
      myPassToken: j['myPassToken']?.toString(),
      myQrPayload: j['myQrPayload']?.toString(),
      includedFeatures: rawFeatures is List
          ? rawFeatures.map((e) => e.toString()).toList()
          : const [],
      defaultDepartments: j['defaultDepartments']?.toString(),
      billableSeatsUsed: (j['billableSeatsUsed'] as num?)?.toInt(),
      staffCount: (j['staffCount'] as num?)?.toInt(),
    );
  }
}

typedef GymClass = GymClassItem;

class GymClassItem {
  final int id;
  final String title;
  final String? description;
  final String category;
  final String coachName;
  final int? coachUserId;
  final String? room;
  final DateTime startTime;
  final int durationMinutes;
  final int capacity;
  final int confirmedCount;
  final int waitlistCount;
  final String? myBookingStatus; // CONFIRMED | WAITLISTED | CANCELLED | ATTENDED | NO_SHOW
  final bool full;
  final String? recurrenceGroupId;

  const GymClassItem({
    required this.id,
    required this.title,
    this.description,
    required this.category,
    required this.coachName,
    this.coachUserId,
    this.room,
    required this.startTime,
    required this.durationMinutes,
    required this.capacity,
    required this.confirmedCount,
    required this.waitlistCount,
    this.myBookingStatus,
    required this.full,
    this.recurrenceGroupId,
  });

  bool get isBooked => myBookingStatus == 'CONFIRMED' || myBookingStatus == 'WAITLISTED';
  bool get isAttended => myBookingStatus == 'ATTENDED';
  bool get isNoShow => myBookingStatus == 'NO_SHOW';
  bool get isAttendanceFinalized => isAttended || isNoShow;
  bool get isRecurring => recurrenceGroupId != null && recurrenceGroupId!.isNotEmpty;

  factory GymClassItem.fromJson(Map<String, dynamic> j) => GymClassItem(
        id: (j['id'] as num?)?.toInt() ?? 0,
        title: j['title']?.toString() ?? '',
        description: j['description']?.toString(),
        category: j['category']?.toString() ?? 'STRENGTH',
        coachName: j['coachName']?.toString() ?? '',
        coachUserId: (j['coachUserId'] as num?)?.toInt(),
        room: j['room']?.toString(),
        startTime: _parseDateTime(j['startTime']) ?? DateTime.now(),
        durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 50,
        capacity: (j['capacity'] as num?)?.toInt() ?? 20,
        confirmedCount: (j['confirmedCount'] as num?)?.toInt() ?? 0,
        waitlistCount: (j['waitlistCount'] as num?)?.toInt() ?? 0,
        myBookingStatus: j['myBookingStatus']?.toString(),
        full: j['full'] as bool? ?? false,
        recurrenceGroupId: j['recurrenceGroupId']?.toString(),
      );
}

class ClubAnnouncement {
  final int id;
  final String title;
  final String content;
  final String category;
  final bool pinned;
  final String authorName;
  final DateTime createdAt;

  const ClubAnnouncement({
    required this.id,
    required this.title,
    required this.content,
    required this.category,
    required this.pinned,
    required this.authorName,
    required this.createdAt,
  });

  factory ClubAnnouncement.fromJson(Map<String, dynamic> j) => ClubAnnouncement(
        id: (j['id'] as num?)?.toInt() ?? 0,
        title: j['title']?.toString() ?? '',
        content: j['content']?.toString() ?? '',
        category: j['category']?.toString() ?? 'GENERAL',
        pinned: j['pinned'] as bool? ?? false,
        authorName: j['authorName']?.toString() ?? '',
        createdAt: _parseDateTime(j['createdAt']) ?? DateTime.now(),
      );
}

class ClubLeaderboardEntry {
  final int position;
  final int userId;
  final String username;
  final String displayName;
  final String? profileImageUrl;
  final String? department;
  final int workouts30d;
  final int checkIns30d;
  final double volume30d;
  final int? avgFormScore;
  final bool me;

  const ClubLeaderboardEntry({
    required this.position,
    required this.userId,
    required this.username,
    required this.displayName,
    this.profileImageUrl,
    this.department,
    required this.workouts30d,
    required this.checkIns30d,
    required this.volume30d,
    this.avgFormScore,
    required this.me,
  });

  factory ClubLeaderboardEntry.fromJson(Map<String, dynamic> j) {
    final username = j['username']?.toString() ?? '';
    final display = j['displayName']?.toString();
    return ClubLeaderboardEntry(
      position: (j['position'] as num?)?.toInt() ?? 1,
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      username: username,
      displayName: (display != null && display.trim().isNotEmpty) ? display : username,
      profileImageUrl: j['profileImageUrl']?.toString(),
      department: j['department']?.toString(),
      workouts30d: (j['workouts30d'] as num?)?.toInt() ?? 0,
      checkIns30d: (j['checkIns30d'] as num?)?.toInt() ?? 0,
      volume30d: (j['volume30d'] as num?)?.toDouble() ?? 0.0,
      avgFormScore: (j['avgFormScore'] as num?)?.toInt(),
      me: j['me'] as bool? ?? false,
    );
  }
}

class OrganizationDetail {
  final OrganizationSummary organization;
  final int occupancyPercent;
  final int checkInsToday;
  final List<GymClassItem> upcomingClasses;
  final List<ClubAnnouncement> announcements;
  final List<ClubLeaderboardEntry> leaderboard;
  final MyCoachingPlan? myCoachingPlan;

  const OrganizationDetail({
    required this.organization,
    required this.occupancyPercent,
    required this.checkInsToday,
    required this.upcomingClasses,
    required this.announcements,
    required this.leaderboard,
    this.myCoachingPlan,
  });

  factory OrganizationDetail.fromJson(Map<String, dynamic> j) => OrganizationDetail(
        organization: OrganizationSummary.fromJson(
          j['organization'] is Map
              ? Map<String, dynamic>.from(j['organization'] as Map)
              : const {},
        ),
        occupancyPercent: (j['occupancyPercent'] as num?)?.toInt() ?? 0,
        checkInsToday: (j['checkInsToday'] as num?)?.toInt() ?? 0,
        upcomingClasses: ((j['upcomingClasses'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => GymClassItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        announcements: ((j['announcements'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ClubAnnouncement.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        leaderboard: ((j['leaderboard'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ClubLeaderboardEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        myCoachingPlan: j['myCoachingPlan'] is Map
            ? MyCoachingPlan.fromJson(Map<String, dynamic>.from(j['myCoachingPlan'] as Map))
            : null,
      );
}

class CheckInResult {
  final bool accessGranted;
  final String action; // CHECK_IN | CHECK_OUT
  final bool alreadyCheckedIn;
  final String message;
  final int memberUserId;
  final String memberName;
  final String planName;
  final String membershipStatus;
  final String method;
  final DateTime? checkedInAt;
  final int currentOccupancy;
  final int maxCapacity;
  final int occupancyPercent;
  final bool capacityWarning;
  final int? currentStreak;
  final String? churnRiskLevel;
  final String? churnAlert;

  const CheckInResult({
    required this.accessGranted,
    this.action = 'CHECK_IN',
    this.alreadyCheckedIn = false,
    required this.message,
    required this.memberUserId,
    required this.memberName,
    required this.planName,
    required this.membershipStatus,
    required this.method,
    this.checkedInAt,
    required this.currentOccupancy,
    required this.maxCapacity,
    this.occupancyPercent = 0,
    this.capacityWarning = false,
    this.currentStreak,
    this.churnRiskLevel,
    this.churnAlert,
  });

  bool get isCheckOut => action.toUpperCase() == 'CHECK_OUT';

  factory CheckInResult.fromJson(Map<String, dynamic> j) => CheckInResult(
        accessGranted: j['accessGranted'] as bool? ?? false,
        action: j['action']?.toString() ?? 'CHECK_IN',
        alreadyCheckedIn: j['alreadyCheckedIn'] as bool? ?? false,
        message: j['message']?.toString() ?? '',
        memberUserId: (j['memberUserId'] as num?)?.toInt() ?? 0,
        memberName: j['memberName']?.toString() ?? '',
        planName: j['planName']?.toString() ?? '',
        membershipStatus: j['membershipStatus']?.toString() ?? 'ACTIVE',
        method: j['method']?.toString() ?? 'QR',
        checkedInAt: _parseDateTime(j['checkedInAt']),
        currentOccupancy: (j['currentOccupancy'] as num?)?.toInt() ?? 0,
        maxCapacity: (j['maxCapacity'] as num?)?.toInt() ?? 80,
        occupancyPercent: (j['occupancyPercent'] as num?)?.toInt() ?? 0,
        capacityWarning: j['capacityWarning'] as bool? ?? false,
        currentStreak: (j['currentStreak'] as num?)?.toInt(),
        churnRiskLevel: j['churnRiskLevel']?.toString(),
        churnAlert: j['churnAlert']?.toString(),
      );
}

typedef OrganizationMember = OrganizationMemberItem;

class OrganizationMemberItem {
  final int userId;
  final String username;
  final String displayName;
  final String? profileImageUrl;
  final String role;
  final String membershipStatus;
  final String planName;
  final double monthlyPriceEur;
  final String? department;
  final String passToken;
  final DateTime? renewalDate;
  final DateTime? joinedAt;
  final DateTime? lastActivityAt;
  final DateTime? lastOutreachAt;
  final DateTime? lastCoachCheckinAt;
  final int sessionsLast30Days;
  final int checkInsLast30Days;
  final int? avgFormScore;
  final int? currentStreak;
  final int daysInactive;
  final int churnRiskScore;
  final String churnRiskLevel; // LOW | MEDIUM | HIGH | CRITICAL
  final String churnReason;
  final int? assignedCoachUserId;
  final String? assignedCoachName;
  final String? coachSpecialty;
  final int? coachingCapacity;
  final int? targetWorkoutsPerWeek;
  final bool shareWellnessAggregate;

  const OrganizationMemberItem({
    required this.userId,
    required this.username,
    required this.displayName,
    this.profileImageUrl,
    required this.role,
    required this.membershipStatus,
    required this.planName,
    required this.monthlyPriceEur,
    this.department,
    this.passToken = '',
    this.renewalDate,
    this.joinedAt,
    this.lastActivityAt,
    this.lastOutreachAt,
    this.lastCoachCheckinAt,
    required this.sessionsLast30Days,
    required this.checkInsLast30Days,
    this.avgFormScore,
    this.currentStreak,
    required this.daysInactive,
    required this.churnRiskScore,
    required this.churnRiskLevel,
    required this.churnReason,
    this.assignedCoachUserId,
    this.assignedCoachName,
    this.coachSpecialty,
    this.coachingCapacity,
    this.targetWorkoutsPerWeek,
    this.shareWellnessAggregate = false,
  });

  factory OrganizationMemberItem.fromJson(Map<String, dynamic> j) {
    final username = j['username']?.toString() ?? '';
    final display = j['displayName']?.toString();
    return OrganizationMemberItem(
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      username: username,
      displayName: (display != null && display.trim().isNotEmpty) ? display : username,
      profileImageUrl: j['profileImageUrl']?.toString(),
      role: j['role']?.toString() ?? 'MEMBER',
      membershipStatus: j['membershipStatus']?.toString() ?? 'ACTIVE',
      planName: j['planName']?.toString() ?? 'Plan Ilimitado',
      monthlyPriceEur: (j['monthlyPriceEur'] as num?)?.toDouble() ?? 0.0,
      department: j['department']?.toString(),
      passToken: j['passToken']?.toString() ?? '',
      renewalDate: _parseDateTime(j['renewalDate']),
      joinedAt: _parseDateTime(j['joinedAt']),
      lastActivityAt: _parseDateTime(j['lastActivityAt']),
      lastOutreachAt: _parseDateTime(j['lastOutreachAt']),
      lastCoachCheckinAt: _parseDateTime(j['lastCoachCheckinAt']),
      sessionsLast30Days: (j['sessionsLast30Days'] as num?)?.toInt() ?? 0,
      checkInsLast30Days: (j['checkInsLast30Days'] as num?)?.toInt() ?? 0,
      avgFormScore: (j['avgFormScore'] as num?)?.toInt(),
      currentStreak: (j['currentStreak'] as num?)?.toInt(),
      daysInactive: (j['daysInactive'] as num?)?.toInt() ?? 0,
      churnRiskScore: (j['churnRiskScore'] as num?)?.toInt() ?? 0,
      churnRiskLevel: j['churnRiskLevel']?.toString() ?? 'LOW',
      churnReason: j['churnReason']?.toString() ?? '',
      assignedCoachUserId: (j['assignedCoachUserId'] as num?)?.toInt(),
      assignedCoachName: j['assignedCoachName']?.toString(),
      coachSpecialty: j['coachSpecialty']?.toString(),
      coachingCapacity: (j['coachingCapacity'] as num?)?.toInt(),
      targetWorkoutsPerWeek: (j['targetWorkoutsPerWeek'] as num?)?.toInt(),
      shareWellnessAggregate: j['shareWellnessAggregate'] as bool? ?? false,
    );
  }
}

typedef DepartmentLeaderboardEntry = DepartmentStat;

class DepartmentStat {
  final String department;
  final int members;
  final int activeMembers;
  final int totalWorkouts30d;
  final double participationPct;

  const DepartmentStat({
    required this.department,
    required this.members,
    required this.activeMembers,
    required this.totalWorkouts30d,
    required this.participationPct,
  });

  factory DepartmentStat.fromJson(Map<String, dynamic> j) => DepartmentStat(
        department: j['department']?.toString() ?? '',
        members: (j['members'] as num?)?.toInt() ?? 0,
        activeMembers: (j['activeMembers'] as num?)?.toInt() ?? 0,
        totalWorkouts30d: (j['totalWorkouts30d'] as num?)?.toInt() ?? 0,
        participationPct: (j['participationPct'] as num?)?.toDouble() ?? 0.0,
      );
}

class PeakHourStat {
  final int hour;
  final String label;
  final int checkIns;

  const PeakHourStat({required this.hour, required this.label, required this.checkIns});

  factory PeakHourStat.fromJson(Map<String, dynamic> j) => PeakHourStat(
        hour: (j['hour'] as num?)?.toInt() ?? 0,
        label: j['label']?.toString() ?? '',
        checkIns: (j['checkIns'] as num?)?.toInt() ?? 0,
      );
}

typedef RecentCheckIn = RecentCheckInItem;

class RecentCheckInItem {
  final int id;
  final int userId;
  final String memberName;
  final String method;
  final DateTime checkedInAt;
  final DateTime? checkedOutAt;

  const RecentCheckInItem({
    required this.id,
    required this.userId,
    required this.memberName,
    required this.method,
    required this.checkedInAt,
    this.checkedOutAt,
  });

  bool get isActiveInside => checkedOutAt == null;

  factory RecentCheckInItem.fromJson(Map<String, dynamic> j) => RecentCheckInItem(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        memberName: j['memberName']?.toString() ?? '',
        method: j['method']?.toString() ?? 'QR',
        checkedInAt: _parseDateTime(j['checkedInAt']) ?? DateTime.now(),
        checkedOutAt: _parseDateTime(j['checkedOutAt']),
      );
}

class B2bDashboard {
  final OrganizationSummary organization;
  final int totalMembers;
  final int activeMembers;
  final int trialMembers;
  final int expiredMembers;
  final double estimatedMrrEur;
  final double mrrAtRiskEur;
  final double saasPlanMonthlyEur;
  final int liveOccupancy;
  final int occupancyPercent;
  final int checkInsToday;
  final int checkInsLast7Days;
  final double retentionRatePct;
  final double activeParticipationPct;
  final int? avgVerifiedFormScore;
  final int atRiskCount;
  final int activeMemberSeats;
  final int maxMemberSeats;
  final int activeStaffSeats;
  final int maxStaffSeats;
  final int childSitesCount;
  final List<OrganizationMemberItem> members;
  final List<OrganizationMemberItem> atRiskMembers;
  final List<RecentCheckInItem> recentCheckIns;
  final List<DepartmentStat> departments;
  final List<PeakHourStat> peakHours;

  const B2bDashboard({
    required this.organization,
    required this.totalMembers,
    required this.activeMembers,
    required this.trialMembers,
    required this.expiredMembers,
    required this.estimatedMrrEur,
    required this.mrrAtRiskEur,
    required this.saasPlanMonthlyEur,
    required this.liveOccupancy,
    required this.occupancyPercent,
    required this.checkInsToday,
    required this.checkInsLast7Days,
    required this.retentionRatePct,
    required this.activeParticipationPct,
    this.avgVerifiedFormScore,
    required this.atRiskCount,
    this.activeMemberSeats = 0,
    this.maxMemberSeats = 500,
    this.activeStaffSeats = 0,
    this.maxStaffSeats = 15,
    this.childSitesCount = 0,
    required this.members,
    required this.atRiskMembers,
    required this.recentCheckIns,
    required this.departments,
    required this.peakHours,
  });

  factory B2bDashboard.fromJson(Map<String, dynamic> j) => B2bDashboard(
        organization: OrganizationSummary.fromJson(
          j['organization'] is Map
              ? Map<String, dynamic>.from(j['organization'] as Map)
              : const {},
        ),
        totalMembers: (j['totalMembers'] as num?)?.toInt() ?? 0,
        activeMembers: (j['activeMembers'] as num?)?.toInt() ?? 0,
        trialMembers: (j['trialMembers'] as num?)?.toInt() ?? 0,
        expiredMembers: (j['expiredMembers'] as num?)?.toInt() ?? 0,
        estimatedMrrEur: (j['estimatedMrrEur'] as num?)?.toDouble() ?? 0.0,
        mrrAtRiskEur: (j['mrrAtRiskEur'] as num?)?.toDouble() ?? 0.0,
        saasPlanMonthlyEur: (j['saasPlanMonthlyEur'] as num?)?.toDouble() ?? 249.0,
        liveOccupancy: (j['liveOccupancy'] as num?)?.toInt() ?? 0,
        occupancyPercent: (j['occupancyPercent'] as num?)?.toInt() ?? 0,
        checkInsToday: (j['checkInsToday'] as num?)?.toInt() ?? 0,
        checkInsLast7Days: (j['checkInsLast7Days'] as num?)?.toInt() ?? 0,
        retentionRatePct: (j['retentionRatePct'] as num?)?.toDouble() ?? 100.0,
        activeParticipationPct: (j['activeParticipationPct'] as num?)?.toDouble() ?? 0.0,
        avgVerifiedFormScore: (j['avgVerifiedFormScore'] as num?)?.toInt(),
        atRiskCount: (j['atRiskCount'] as num?)?.toInt() ?? 0,
        activeMemberSeats: (j['activeMemberSeats'] as num?)?.toInt() ?? 0,
        maxMemberSeats: (j['maxMemberSeats'] as num?)?.toInt() ?? 500,
        activeStaffSeats: (j['activeStaffSeats'] as num?)?.toInt() ?? 0,
        maxStaffSeats: (j['maxStaffSeats'] as num?)?.toInt() ?? 15,
        childSitesCount: (j['childSitesCount'] as num?)?.toInt() ?? 0,
        members: ((j['members'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => OrganizationMemberItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        atRiskMembers: ((j['atRiskMembers'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => OrganizationMemberItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        recentCheckIns: ((j['recentCheckIns'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RecentCheckInItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        departments: ((j['departments'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => DepartmentStat.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        peakHours: ((j['peakHours'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => PeakHourStat.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class BossWallboardData {
  final int bossId;
  final String name;
  final String title;
  final String theme;
  final double currentHp;
  final double maxHp;
  final double hpPercent;
  final bool defeated;
  final double clubTotalDamage;
  final List<BossHit> recentClubHits;

  const BossWallboardData({
    required this.bossId,
    required this.name,
    required this.title,
    required this.theme,
    required this.currentHp,
    required this.maxHp,
    required this.hpPercent,
    required this.defeated,
    required this.clubTotalDamage,
    this.recentClubHits = const [],
  });

  double get hpFraction => maxHp <= 0 ? 0.0 : (currentHp / maxHp).clamp(0.0, 1.0);

  factory BossWallboardData.fromJson(Map<String, dynamic> j) => BossWallboardData(
        bossId: (j['bossId'] as num?)?.toInt() ?? 0,
        name: j['name']?.toString() ?? 'Boss Semanal',
        title: j['title']?.toString() ?? '',
        theme: j['theme']?.toString() ?? 'FIRE',
        currentHp: (j['currentHp'] as num?)?.toDouble() ?? 0.0,
        maxHp: (j['maxHp'] as num?)?.toDouble() ?? 1.0,
        hpPercent: (j['hpPercent'] as num?)?.toDouble() ?? 0.0,
        defeated: j['defeated'] as bool? ?? false,
        clubTotalDamage: (j['clubTotalDamage'] as num?)?.toDouble() ?? 0.0,
        recentClubHits: ((j['recentClubHits'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => BossHit.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class WallboardData {
  final int organizationId;
  final String name;
  final String? tagline;
  final String? logoUrl;
  final String brandColor;
  final String secondaryColor;
  final String? joinQrPayload;
  final int liveOccupancy;
  final int maxCapacity;
  final int occupancyPercent;
  final int checkInsToday;
  final String? leaderboardWindow;
  final List<ClubLeaderboardEntry> leaderboard;
  final List<GymClassItem> upcomingClasses;
  final List<ClubAnnouncement> announcements;
  final BossWallboardData? bossFight;
  final DateTime? generatedAt;

  const WallboardData({
    required this.organizationId,
    required this.name,
    this.tagline,
    this.logoUrl,
    this.brandColor = '#7C5CFF',
    this.secondaryColor = '#00D9FF',
    this.joinQrPayload,
    required this.liveOccupancy,
    required this.maxCapacity,
    required this.occupancyPercent,
    required this.checkInsToday,
    this.leaderboardWindow,
    this.leaderboard = const [],
    this.upcomingClasses = const [],
    this.announcements = const [],
    this.bossFight,
    this.generatedAt,
  });

  factory WallboardData.fromJson(Map<String, dynamic> j) => WallboardData(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        name: j['name']?.toString() ?? '',
        tagline: j['tagline']?.toString(),
        logoUrl: j['logoUrl']?.toString(),
        brandColor: j['brandColor']?.toString() ?? '#7C5CFF',
        secondaryColor: j['secondaryColor']?.toString() ?? '#00D9FF',
        joinQrPayload: j['joinQrPayload']?.toString(),
        liveOccupancy: (j['liveOccupancy'] as num?)?.toInt() ?? 0,
        maxCapacity: (j['maxCapacity'] as num?)?.toInt() ?? 80,
        occupancyPercent: (j['occupancyPercent'] as num?)?.toInt() ?? 0,
        checkInsToday: (j['checkInsToday'] as num?)?.toInt() ?? 0,
        leaderboardWindow: j['leaderboardWindow']?.toString(),
        leaderboard: ((j['leaderboard'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ClubLeaderboardEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        upcomingClasses: ((j['upcomingClasses'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => GymClassItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        announcements: ((j['announcements'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ClubAnnouncement.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        bossFight: j['bossFight'] is Map
            ? BossWallboardData.fromJson(Map<String, dynamic>.from(j['bossFight'] as Map))
            : null,
        generatedAt: _parseDateTime(j['generatedAt']),
      );
}

class OrgLiveEvent {
  final int organizationId;
  final String eventType;
  final String summary;
  final int? actorUserId;
  final int? targetId;
  final int? liveOccupancy;
  final int? occupancyPercent;
  final DateTime? occurredAt;

  const OrgLiveEvent({
    required this.organizationId,
    required this.eventType,
    required this.summary,
    this.actorUserId,
    this.targetId,
    this.liveOccupancy,
    this.occupancyPercent,
    this.occurredAt,
  });

  factory OrgLiveEvent.fromJson(Map<String, dynamic> j) => OrgLiveEvent(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        eventType: j['eventType']?.toString() ?? '',
        summary: j['summary']?.toString() ?? '',
        actorUserId: (j['actorUserId'] as num?)?.toInt(),
        targetId: (j['targetId'] as num?)?.toInt(),
        liveOccupancy: (j['liveOccupancy'] as num?)?.toInt(),
        occupancyPercent: (j['occupancyPercent'] as num?)?.toInt(),
        occurredAt: _parseDateTime(j['occurredAt']),
      );
}

class DepartmentWellbeing {
  final String department;
  final int totalMembers;
  final int activeMembers14d;
  final double participationPct;
  final int optedInCount;
  final int wellbeingSampleSize;
  final bool suppressed;
  final String? suppressionReason;
  final double? avgSleepHours;
  final double? avgEnergyLevel;
  final double? avgStressLevel;
  final double? avgReadinessScore;
  final double? burnoutRiskPct;
  final int? totalWorkouts30d;
  final int? totalSteps30d;

  const DepartmentWellbeing({
    required this.department,
    required this.totalMembers,
    required this.activeMembers14d,
    required this.participationPct,
    required this.optedInCount,
    required this.wellbeingSampleSize,
    required this.suppressed,
    this.suppressionReason,
    this.avgSleepHours,
    this.avgEnergyLevel,
    this.avgStressLevel,
    this.avgReadinessScore,
    this.burnoutRiskPct,
    this.totalWorkouts30d,
    this.totalSteps30d,
  });

  factory DepartmentWellbeing.fromJson(Map<String, dynamic> j) => DepartmentWellbeing(
        department: j['department']?.toString() ?? '',
        totalMembers: (j['totalMembers'] as num?)?.toInt() ?? 0,
        activeMembers14d: (j['activeMembers14d'] as num?)?.toInt() ?? 0,
        participationPct: (j['participationPct'] as num?)?.toDouble() ?? 0.0,
        optedInCount: (j['optedInCount'] as num?)?.toInt() ?? 0,
        wellbeingSampleSize: (j['wellbeingSampleSize'] as num?)?.toInt() ?? 0,
        suppressed: j['suppressed'] as bool? ?? false,
        suppressionReason: j['suppressionReason']?.toString(),
        avgSleepHours: (j['avgSleepHours'] as num?)?.toDouble(),
        avgEnergyLevel: (j['avgEnergyLevel'] as num?)?.toDouble(),
        avgStressLevel: (j['avgStressLevel'] as num?)?.toDouble(),
        avgReadinessScore: (j['avgReadinessScore'] as num?)?.toDouble(),
        burnoutRiskPct: (j['burnoutRiskPct'] as num?)?.toDouble(),
        totalWorkouts30d: (j['totalWorkouts30d'] as num?)?.toInt(),
        totalSteps30d: (j['totalSteps30d'] as num?)?.toInt(),
      );
}

class HrRoi {
  final int coveredEmployees;
  final double dailyAbsenteeismCostEur;
  final double baselineAbsenteeismDaysPerEmployee;
  final double estimatedAbsenteeismReductionPct;
  final double estimatedDaysSavedPerYear;
  final double estimatedAnnualSavingsEur;
  final double annualPlatformCostEur;
  final double netAnnualValueEur;
  final double roiMultiple;
  final String methodologyNote;

  const HrRoi({
    required this.coveredEmployees,
    required this.dailyAbsenteeismCostEur,
    required this.baselineAbsenteeismDaysPerEmployee,
    required this.estimatedAbsenteeismReductionPct,
    required this.estimatedDaysSavedPerYear,
    required this.estimatedAnnualSavingsEur,
    required this.annualPlatformCostEur,
    required this.netAnnualValueEur,
    required this.roiMultiple,
    required this.methodologyNote,
  });

  factory HrRoi.fromJson(Map<String, dynamic> j) => HrRoi(
        coveredEmployees: (j['coveredEmployees'] as num?)?.toInt() ?? 0,
        dailyAbsenteeismCostEur: (j['dailyAbsenteeismCostEur'] as num?)?.toDouble() ?? 180.0,
        baselineAbsenteeismDaysPerEmployee:
            (j['baselineAbsenteeismDaysPerEmployee'] as num?)?.toDouble() ?? 9.5,
        estimatedAbsenteeismReductionPct:
            (j['estimatedAbsenteeismReductionPct'] as num?)?.toDouble() ?? 0.0,
        estimatedDaysSavedPerYear:
            (j['estimatedDaysSavedPerYear'] as num?)?.toDouble() ?? 0.0,
        estimatedAnnualSavingsEur:
            (j['estimatedAnnualSavingsEur'] as num?)?.toDouble() ?? 0.0,
        annualPlatformCostEur: (j['annualPlatformCostEur'] as num?)?.toDouble() ?? 0.0,
        netAnnualValueEur: (j['netAnnualValueEur'] as num?)?.toDouble() ?? 0.0,
        roiMultiple: (j['roiMultiple'] as num?)?.toDouble() ?? 0.0,
        methodologyNote: j['methodologyNote']?.toString() ?? '',
      );
}

class HrDashboard {
  final int organizationId;
  final String organizationName;
  final int kAnonymityThreshold;
  final int totalEmployees;
  final int activeEmployees14d;
  final double activeParticipationPct;
  final int optedInEmployees;
  final double optInRatePct;
  final int optedInWithWellbeingLogs30d;
  final bool orgWellbeingSuppressed;
  final String? orgSuppressionReason;
  final double? avgSleepHours;
  final double? avgEnergyLevel;
  final double? avgStressLevel;
  final double? avgReadinessScore;
  final double? burnoutRiskPct;
  final int totalSteps30d;
  final double avgDailySteps;
  final List<DepartmentWellbeing> departments;
  final HrRoi? roi;
  final DateTime? generatedAt;

  const HrDashboard({
    required this.organizationId,
    required this.organizationName,
    this.kAnonymityThreshold = 5,
    required this.totalEmployees,
    required this.activeEmployees14d,
    required this.activeParticipationPct,
    required this.optedInEmployees,
    required this.optInRatePct,
    required this.optedInWithWellbeingLogs30d,
    required this.orgWellbeingSuppressed,
    this.orgSuppressionReason,
    this.avgSleepHours,
    this.avgEnergyLevel,
    this.avgStressLevel,
    this.avgReadinessScore,
    this.burnoutRiskPct,
    required this.totalSteps30d,
    required this.avgDailySteps,
    this.departments = const [],
    this.roi,
    this.generatedAt,
  });

  factory HrDashboard.fromJson(Map<String, dynamic> j) => HrDashboard(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        organizationName: j['organizationName']?.toString() ?? '',
        kAnonymityThreshold: (j['kAnonymityThreshold'] as num?)?.toInt() ?? 5,
        totalEmployees: (j['totalEmployees'] as num?)?.toInt() ?? 0,
        activeEmployees14d: (j['activeEmployees14d'] as num?)?.toInt() ?? 0,
        activeParticipationPct: (j['activeParticipationPct'] as num?)?.toDouble() ?? 0.0,
        optedInEmployees: (j['optedInEmployees'] as num?)?.toInt() ?? 0,
        optInRatePct: (j['optInRatePct'] as num?)?.toDouble() ?? 0.0,
        optedInWithWellbeingLogs30d:
            (j['optedInWithWellbeingLogs30d'] as num?)?.toInt() ?? 0,
        orgWellbeingSuppressed: j['orgWellbeingSuppressed'] as bool? ?? false,
        orgSuppressionReason: j['orgSuppressionReason']?.toString(),
        avgSleepHours: (j['avgSleepHours'] as num?)?.toDouble(),
        avgEnergyLevel: (j['avgEnergyLevel'] as num?)?.toDouble(),
        avgStressLevel: (j['avgStressLevel'] as num?)?.toDouble(),
        avgReadinessScore: (j['avgReadinessScore'] as num?)?.toDouble(),
        burnoutRiskPct: (j['burnoutRiskPct'] as num?)?.toDouble(),
        totalSteps30d: (j['totalSteps30d'] as num?)?.toInt() ?? 0,
        avgDailySteps: (j['avgDailySteps'] as num?)?.toDouble() ?? 0.0,
        departments: ((j['departments'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => DepartmentWellbeing.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        roi: j['roi'] is Map
            ? HrRoi.fromJson(Map<String, dynamic>.from(j['roi'] as Map))
            : null,
        generatedAt: _parseDateTime(j['generatedAt']),
      );
}

class DepartmentChallengeStanding {
  final int position;
  final String department;
  final int participants;
  final double totalScore;
  final double averageScorePerParticipant;

  const DepartmentChallengeStanding({
    required this.position,
    required this.department,
    required this.participants,
    required this.totalScore,
    required this.averageScorePerParticipant,
  });

  factory DepartmentChallengeStanding.fromJson(Map<String, dynamic> j) =>
      DepartmentChallengeStanding(
        position: (j['position'] as num?)?.toInt() ?? 1,
        department: j['department']?.toString() ?? '',
        participants: (j['participants'] as num?)?.toInt() ?? 0,
        totalScore: (j['totalScore'] as num?)?.toDouble() ?? 0.0,
        averageScorePerParticipant:
            (j['averageScorePerParticipant'] as num?)?.toDouble() ?? 0.0,
      );
}

class SubscriptionPlan {
  final String tier; // STARTER | PRO | ENTERPRISE
  final String name;
  final String tagline;
  final double monthlyPriceEur;
  final double annualPriceEur;
  final int annualSavingsPct;
  final int maxMemberSeats;
  final int maxStaffSeats;
  final List<String> features;
  final List<String> featureLabels;
  final bool recommended;

  const SubscriptionPlan({
    required this.tier,
    required this.name,
    required this.tagline,
    required this.monthlyPriceEur,
    required this.annualPriceEur,
    required this.annualSavingsPct,
    required this.maxMemberSeats,
    required this.maxStaffSeats,
    this.features = const [],
    this.featureLabels = const [],
    this.recommended = false,
  });

  factory SubscriptionPlan.fromJson(Map<String, dynamic> j) => SubscriptionPlan(
        tier: j['tier']?.toString() ?? 'STARTER',
        name: j['name']?.toString() ?? '',
        tagline: j['tagline']?.toString() ?? '',
        monthlyPriceEur: (j['monthlyPriceEur'] as num?)?.toDouble() ?? 0.0,
        annualPriceEur: (j['annualPriceEur'] as num?)?.toDouble() ?? 0.0,
        annualSavingsPct: (j['annualSavingsPct'] as num?)?.toInt() ?? 0,
        maxMemberSeats: (j['maxMemberSeats'] as num?)?.toInt() ?? 100,
        maxStaffSeats: (j['maxStaffSeats'] as num?)?.toInt() ?? 3,
        features: ((j['features'] as List?) ?? const []).map((e) => e.toString()).toList(),
        featureLabels:
            ((j['featureLabels'] as List?) ?? const []).map((e) => e.toString()).toList(),
        recommended: j['recommended'] as bool? ?? false,
      );
}

class QuoteRequest {
  final int id;
  final int? organizationId;
  final String orgType;
  final String requestedTier;
  final String billingCycle;
  final int estimatedSeats;
  final int locationsCount;
  final String companyName;
  final String contactName;
  final String contactEmail;
  final double estimatedMonthlyEur;
  final double estimatedAnnualEur;
  final String? notes;
  final String status;
  final DateTime? createdAt;

  const QuoteRequest({
    required this.id,
    this.organizationId,
    required this.orgType,
    required this.requestedTier,
    required this.billingCycle,
    required this.estimatedSeats,
    required this.locationsCount,
    required this.companyName,
    required this.contactName,
    required this.contactEmail,
    required this.estimatedMonthlyEur,
    required this.estimatedAnnualEur,
    this.notes,
    required this.status,
    this.createdAt,
  });

  factory QuoteRequest.fromJson(Map<String, dynamic> j) => QuoteRequest(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt(),
        orgType: j['orgType']?.toString() ?? 'GYM',
        requestedTier: j['requestedTier']?.toString() ?? 'PRO',
        billingCycle: j['billingCycle']?.toString() ?? 'ANNUAL',
        estimatedSeats: (j['estimatedSeats'] as num?)?.toInt() ?? 0,
        locationsCount: (j['locationsCount'] as num?)?.toInt() ?? 1,
        companyName: j['companyName']?.toString() ?? '',
        contactName: j['contactName']?.toString() ?? '',
        contactEmail: j['contactEmail']?.toString() ?? '',
        estimatedMonthlyEur: (j['estimatedMonthlyEur'] as num?)?.toDouble() ?? 0.0,
        estimatedAnnualEur: (j['estimatedAnnualEur'] as num?)?.toDouble() ?? 0.0,
        notes: j['notes']?.toString(),
        status: j['status']?.toString() ?? 'NEW',
        createdAt: _parseDateTime(j['createdAt']),
      );
}

class ClassAttendee {
  final int userId;
  final String displayName;
  final String username;
  final String? profileImageUrl;
  final String status; // CONFIRMED | WAITLISTED | CANCELLED | ATTENDED | NO_SHOW
  final String? membershipStatus;
  final DateTime? bookedAt;
  final DateTime? attendanceMarkedAt;

  const ClassAttendee({
    required this.userId,
    required this.displayName,
    required this.username,
    this.profileImageUrl,
    required this.status,
    this.membershipStatus,
    this.bookedAt,
    this.attendanceMarkedAt,
  });

  String get name => displayName.trim().isNotEmpty ? displayName : username;
  bool get isAttended => status == 'ATTENDED';
  bool get isNoShow => status == 'NO_SHOW';
  bool get isWaitlisted => status == 'WAITLISTED';
  bool get isConfirmed => status == 'CONFIRMED';

  factory ClassAttendee.fromJson(Map<String, dynamic> j) {
    final username = j['username']?.toString() ?? '';
    final display = j['displayName']?.toString();
    return ClassAttendee(
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      displayName:
          (display != null && display.trim().isNotEmpty) ? display : username,
      username: username,
      profileImageUrl: j['profileImageUrl']?.toString(),
      status: j['status']?.toString() ?? 'CONFIRMED',
      membershipStatus: j['membershipStatus']?.toString(),
      bookedAt: _parseDateTime(j['bookedAt']),
      attendanceMarkedAt: _parseDateTime(j['attendanceMarkedAt']),
    );
  }
}

class ClassRoster {
  final GymClassItem classInfo;
  final int confirmedCount;
  final int waitlistCount;
  final int attendedCount;
  final int noShowCount;
  final List<ClassAttendee> attendees;

  const ClassRoster({
    required this.classInfo,
    this.confirmedCount = 0,
    this.waitlistCount = 0,
    this.attendedCount = 0,
    this.noShowCount = 0,
    this.attendees = const [],
  });

  factory ClassRoster.fromJson(Map<String, dynamic> j) => ClassRoster(
        classInfo: GymClassItem.fromJson(
          j['classInfo'] is Map
              ? Map<String, dynamic>.from(j['classInfo'] as Map)
              : const {},
        ),
        confirmedCount: (j['confirmedCount'] as num?)?.toInt() ?? 0,
        waitlistCount: (j['waitlistCount'] as num?)?.toInt() ?? 0,
        attendedCount: (j['attendedCount'] as num?)?.toInt() ?? 0,
        noShowCount: (j['noShowCount'] as num?)?.toInt() ?? 0,
        attendees: ((j['attendees'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ClassAttendee.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}
