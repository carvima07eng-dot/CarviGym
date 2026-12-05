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
  final String? billingEmail;
  final String? trialTier;
  final DateTime? trialEndsAt;
  final bool isDemo;
  final int? parentOrganizationId;
  final String? siteLabel;
  final bool isPublicDirectory;
  final bool requireJoinApproval;
  final bool allowSelfCheckIn;
  final bool requireWaiverForAccess;
  final int lateCancelHours;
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
  final bool myShareWellnessWithCoach;
  final String? myParqClearanceStatus;
  final int myPtCreditsRemaining;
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
    this.billingEmail,
    this.trialTier,
    this.trialEndsAt,
    this.isDemo = false,
    this.parentOrganizationId,
    this.siteLabel,
    this.isPublicDirectory = false,
    this.requireJoinApproval = false,
    this.allowSelfCheckIn = true,
    this.requireWaiverForAccess = false,
    this.lateCancelHours = 0,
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
    this.myShareWellnessWithCoach = false,
    this.myParqClearanceStatus,
    this.myPtCreditsRemaining = 0,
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
  bool get isKioskStaff =>
      isStaff && (myMembershipStatus == null || myMembershipStatus == 'ACTIVE');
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
      billingEmail: j['billingEmail']?.toString(),
      trialTier: j['trialTier']?.toString(),
      trialEndsAt: _parseDateTime(j['trialEndsAt']),
      isDemo: j['isDemo'] as bool? ?? false,
      parentOrganizationId: (j['parentOrganizationId'] as num?)?.toInt(),
      siteLabel: j['siteLabel']?.toString(),
      isPublicDirectory: j['isPublicDirectory'] as bool? ?? false,
      requireJoinApproval: j['requireJoinApproval'] as bool? ?? false,
      allowSelfCheckIn: j['allowSelfCheckIn'] as bool? ?? true,
      requireWaiverForAccess: j['requireWaiverForAccess'] as bool? ?? false,
      lateCancelHours: (j['lateCancelHours'] as num?)?.toInt() ?? 0,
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
      myShareWellnessWithCoach: j['myShareWellnessWithCoach'] as bool? ?? false,
      myParqClearanceStatus: j['myParqClearanceStatus']?.toString(),
      myPtCreditsRemaining: (j['myPtCreditsRemaining'] as num?)?.toInt() ?? 0,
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
  final String audienceScope; // ALL | DEPARTMENT | COACH_CLIENTS | AT_RISK
  final String? targetDepartment;
  final int? targetCoachUserId;
  final String priority; // NORMAL | IMPORTANT | URGENT
  final DateTime? expiresAt;
  final String authorName;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final bool readByMe;
  final int readCount;
  final double readRatePct;

  const ClubAnnouncement({
    required this.id,
    required this.title,
    required this.content,
    required this.category,
    required this.pinned,
    this.audienceScope = 'ALL',
    this.targetDepartment,
    this.targetCoachUserId,
    this.priority = 'NORMAL',
    this.expiresAt,
    required this.authorName,
    required this.createdAt,
    this.updatedAt,
    this.readByMe = false,
    this.readCount = 0,
    this.readRatePct = 0.0,
  });

  bool get isUrgent => priority.toUpperCase() == 'URGENT';
  bool get isImportant => priority.toUpperCase() == 'IMPORTANT';

  factory ClubAnnouncement.fromJson(Map<String, dynamic> j) => ClubAnnouncement(
        id: (j['id'] as num?)?.toInt() ?? 0,
        title: j['title']?.toString() ?? '',
        content: j['content']?.toString() ?? '',
        category: j['category']?.toString() ?? 'GENERAL',
        pinned: j['pinned'] as bool? ?? false,
        audienceScope: j['audienceScope']?.toString() ?? 'ALL',
        targetDepartment: j['targetDepartment']?.toString(),
        targetCoachUserId: (j['targetCoachUserId'] as num?)?.toInt(),
        priority: j['priority']?.toString() ?? 'NORMAL',
        expiresAt: _parseDateTime(j['expiresAt']),
        authorName: j['authorName']?.toString() ?? '',
        createdAt: _parseDateTime(j['createdAt']) ?? DateTime.now(),
        updatedAt: _parseDateTime(j['updatedAt']),
        readByMe: j['readByMe'] as bool? ?? false,
        readCount: (j['readCount'] as num?)?.toInt() ?? 0,
        readRatePct: (j['readRatePct'] as num?)?.toDouble() ?? 0.0,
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
  final String action; // CHECK_IN | CHECK_OUT | ALREADY_CHECKED_IN | WAIVER_REQUIRED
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
  final bool waiverRequired;
  final String? parqClearanceStatus;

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
    this.waiverRequired = false,
    this.parqClearanceStatus,
  });

  bool get isCheckOut => action.toUpperCase() == 'CHECK_OUT';
  bool get isWaiverBlocked => waiverRequired || action.toUpperCase() == 'WAIVER_REQUIRED';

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
        waiverRequired: j['waiverRequired'] as bool? ?? false,
        parqClearanceStatus: j['parqClearanceStatus']?.toString(),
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
  final bool shareWellnessWithCoach;
  final bool currentlyInside;
  final DateTime? checkedInSince;
  final String? parqClearanceStatus;
  final int ptCreditsRemaining;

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
    this.shareWellnessWithCoach = false,
    this.currentlyInside = false,
    this.checkedInSince,
    this.parqClearanceStatus,
    this.ptCreditsRemaining = 0,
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
      shareWellnessWithCoach: j['shareWellnessWithCoach'] as bool? ?? false,
      currentlyInside: j['currentlyInside'] as bool? ?? false,
      checkedInSince: _parseDateTime(j['checkedInSince']),
      parqClearanceStatus: j['parqClearanceStatus']?.toString(),
      ptCreditsRemaining: (j['ptCreditsRemaining'] as num?)?.toInt() ?? 0,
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
  final double recoverableExpiredMrrEur;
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
    this.recoverableExpiredMrrEur = 0.0,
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
        recoverableExpiredMrrEur:
            (j['recoverableExpiredMrrEur'] as num?)?.toDouble() ?? 0.0,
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
  final String orgType;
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
    this.orgType = 'GYM',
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
        orgType: j['orgType']?.toString() ?? 'GYM',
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
        targetId: j['targetId'] is num
            ? (j['targetId'] as num).toInt()
            : int.tryParse(j['targetId']?.toString() ?? ''),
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

// ============================================================================
// WAVE 9B / 9D — ENTERPRISE v4.0 MODELS
// (Digital Waivers / PAR-Q+, PT Session Packs, 90d Check-In Analytics,
//  Automated Retention Playbooks & Win-Back Offers, Immutable Audit Logs)
// ============================================================================

class ParqQuestion {
  final String id;
  final String text;

  const ParqQuestion({
    required this.id,
    required this.text,
  });

  factory ParqQuestion.fromJson(Map<String, dynamic> j) => ParqQuestion(
        id: j['id']?.toString() ?? '',
        text: j['text']?.toString() ?? '',
      );
}

class WaiverAcceptance {
  final int id;
  final int organizationId;
  final int userId;
  final String memberName;
  final int waiverTemplateId;
  final int templateVersion;
  final String signedFullName;
  final String legalBodySha256;
  final bool parqFlagged;
  final String clearanceStatus; // CLEARED | MEDICAL_REVIEW_REQUIRED | RESTRICTED
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? emergencyContactRelation;
  final DateTime? acceptedAt;

  const WaiverAcceptance({
    required this.id,
    required this.organizationId,
    required this.userId,
    required this.memberName,
    required this.waiverTemplateId,
    required this.templateVersion,
    required this.signedFullName,
    this.legalBodySha256 = '',
    this.parqFlagged = false,
    this.clearanceStatus = 'CLEARED',
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.emergencyContactRelation,
    this.acceptedAt,
  });

  bool get isCleared => clearanceStatus.toUpperCase() == 'CLEARED';
  bool get needsMedicalReview =>
      clearanceStatus.toUpperCase() == 'MEDICAL_REVIEW_REQUIRED';

  factory WaiverAcceptance.fromJson(Map<String, dynamic> j) => WaiverAcceptance(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        memberName: j['memberName']?.toString() ?? '',
        waiverTemplateId: (j['waiverTemplateId'] as num?)?.toInt() ?? 0,
        templateVersion: (j['templateVersion'] as num?)?.toInt() ?? 1,
        signedFullName: j['signedFullName']?.toString() ?? '',
        legalBodySha256: j['legalBodySha256']?.toString() ?? '',
        parqFlagged: j['parqFlagged'] as bool? ?? false,
        clearanceStatus: j['clearanceStatus']?.toString() ?? 'CLEARED',
        emergencyContactName: j['emergencyContactName']?.toString(),
        emergencyContactPhone: j['emergencyContactPhone']?.toString(),
        emergencyContactRelation: j['emergencyContactRelation']?.toString(),
        acceptedAt: _parseDateTime(j['acceptedAt']),
      );
}

class WaiverTemplate {
  final int id;
  final int organizationId;
  final String title;
  final int versionNumber;
  final String legalBody;
  final String legalBodySha256;
  final bool requireParq;
  final bool requireEmergencyContact;
  final bool requireWaiverForAccess;
  final bool active;
  final List<ParqQuestion> parqQuestions;
  final bool mySignedCurrentVersion;
  final WaiverAcceptance? myAcceptance;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const WaiverTemplate({
    required this.id,
    required this.organizationId,
    required this.title,
    required this.versionNumber,
    required this.legalBody,
    this.legalBodySha256 = '',
    this.requireParq = true,
    this.requireEmergencyContact = true,
    this.requireWaiverForAccess = false,
    this.active = true,
    this.parqQuestions = const [],
    this.mySignedCurrentVersion = false,
    this.myAcceptance,
    this.createdAt,
    this.updatedAt,
  });

  factory WaiverTemplate.fromJson(Map<String, dynamic> j) => WaiverTemplate(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        title: j['title']?.toString() ?? 'Exención de Responsabilidad y PAR-Q+',
        versionNumber: (j['versionNumber'] as num?)?.toInt() ?? 1,
        legalBody: j['legalBody']?.toString() ?? '',
        legalBodySha256: j['legalBodySha256']?.toString() ?? '',
        requireParq: j['requireParq'] as bool? ?? true,
        requireEmergencyContact: j['requireEmergencyContact'] as bool? ?? true,
        requireWaiverForAccess: j['requireWaiverForAccess'] as bool? ?? false,
        active: j['active'] as bool? ?? true,
        parqQuestions: ((j['parqQuestions'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ParqQuestion.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        mySignedCurrentVersion: j['mySignedCurrentVersion'] as bool? ?? false,
        myAcceptance: j['myAcceptance'] is Map
            ? WaiverAcceptance.fromJson(
                Map<String, dynamic>.from(j['myAcceptance'] as Map),
              )
            : null,
        createdAt: _parseDateTime(j['createdAt']),
        updatedAt: _parseDateTime(j['updatedAt']),
      );
}

class MemberWaiverStatus {
  final int userId;
  final String username;
  final String displayName;
  final String role;
  final String membershipStatus;
  final bool signedCurrentVersion;
  final int? signedVersionNumber;
  final bool parqFlagged;
  final String? clearanceStatus;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? emergencyContactRelation;
  final DateTime? acceptedAt;

  const MemberWaiverStatus({
    required this.userId,
    required this.username,
    required this.displayName,
    this.role = 'MEMBER',
    this.membershipStatus = 'ACTIVE',
    this.signedCurrentVersion = false,
    this.signedVersionNumber,
    this.parqFlagged = false,
    this.clearanceStatus,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.emergencyContactRelation,
    this.acceptedAt,
  });

  String get name => displayName.trim().isNotEmpty ? displayName : username;
  bool get needsMedicalReview =>
      clearanceStatus?.toUpperCase() == 'MEDICAL_REVIEW_REQUIRED' ||
      (parqFlagged && clearanceStatus?.toUpperCase() != 'CLEARED');

  factory MemberWaiverStatus.fromJson(Map<String, dynamic> j) {
    final username = j['username']?.toString() ?? '';
    final display = j['displayName']?.toString();
    return MemberWaiverStatus(
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      username: username,
      displayName: (display != null && display.trim().isNotEmpty) ? display : username,
      role: j['role']?.toString() ?? 'MEMBER',
      membershipStatus: j['membershipStatus']?.toString() ?? 'ACTIVE',
      signedCurrentVersion: j['signedCurrentVersion'] as bool? ?? false,
      signedVersionNumber: (j['signedVersionNumber'] as num?)?.toInt(),
      parqFlagged: j['parqFlagged'] as bool? ?? false,
      clearanceStatus: j['clearanceStatus']?.toString(),
      emergencyContactName: j['emergencyContactName']?.toString(),
      emergencyContactPhone: j['emergencyContactPhone']?.toString(),
      emergencyContactRelation: j['emergencyContactRelation']?.toString(),
      acceptedAt: _parseDateTime(j['acceptedAt']),
    );
  }
}

class WaiverCompliance {
  final int organizationId;
  final int currentVersionNumber;
  final bool requireWaiverForAccess;
  final int totalMembers;
  final int signedCurrentCount;
  final int pendingSignatureCount;
  final int medicalReviewCount;
  final int clearedCount;
  final double compliancePct;
  final List<MemberWaiverStatus> members;

  const WaiverCompliance({
    required this.organizationId,
    required this.currentVersionNumber,
    this.requireWaiverForAccess = false,
    this.totalMembers = 0,
    this.signedCurrentCount = 0,
    this.pendingSignatureCount = 0,
    this.medicalReviewCount = 0,
    this.clearedCount = 0,
    this.compliancePct = 0.0,
    this.members = const [],
  });

  factory WaiverCompliance.fromJson(Map<String, dynamic> j) => WaiverCompliance(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        currentVersionNumber: (j['currentVersionNumber'] as num?)?.toInt() ?? 1,
        requireWaiverForAccess: j['requireWaiverForAccess'] as bool? ?? false,
        totalMembers: (j['totalMembers'] as num?)?.toInt() ?? 0,
        signedCurrentCount: (j['signedCurrentCount'] as num?)?.toInt() ?? 0,
        pendingSignatureCount: (j['pendingSignatureCount'] as num?)?.toInt() ?? 0,
        medicalReviewCount: (j['medicalReviewCount'] as num?)?.toInt() ?? 0,
        clearedCount: (j['clearedCount'] as num?)?.toInt() ?? 0,
        compliancePct: (j['compliancePct'] as num?)?.toDouble() ?? 0.0,
        members: ((j['members'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => MemberWaiverStatus.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class PtSessionPack {
  final int id;
  final int organizationId;
  final int userId;
  final String memberName;
  final int? coachUserId;
  final String? coachName;
  final String packName;
  final int totalCredits;
  final int remainingCredits;
  final int consumedCredits;
  final double priceEur;
  final double pricePerSessionEur;
  final String? expiresAt;
  final String status; // ACTIVE | EXHAUSTED | EXPIRED | CANCELLED
  final String? notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const PtSessionPack({
    required this.id,
    required this.organizationId,
    required this.userId,
    required this.memberName,
    this.coachUserId,
    this.coachName,
    required this.packName,
    required this.totalCredits,
    required this.remainingCredits,
    this.consumedCredits = 0,
    required this.priceEur,
    this.pricePerSessionEur = 0.0,
    this.expiresAt,
    this.status = 'ACTIVE',
    this.notes,
    this.createdAt,
    this.updatedAt,
  });

  bool get isActive => status.toUpperCase() == 'ACTIVE';
  bool get isLowBalance => isActive && remainingCredits > 0 && remainingCredits <= 2;

  factory PtSessionPack.fromJson(Map<String, dynamic> j) {
    final total = (j['totalCredits'] as num?)?.toInt() ?? 0;
    final rem = (j['remainingCredits'] as num?)?.toInt() ?? 0;
    final price = (j['priceEur'] as num?)?.toDouble() ?? 0.0;
    return PtSessionPack(
      id: (j['id'] as num?)?.toInt() ?? 0,
      organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      memberName: j['memberName']?.toString() ?? '',
      coachUserId: (j['coachUserId'] as num?)?.toInt(),
      coachName: j['coachName']?.toString(),
      packName: j['packName']?.toString() ?? 'Bono PT',
      totalCredits: total,
      remainingCredits: rem,
      consumedCredits: (j['consumedCredits'] as num?)?.toInt() ?? (total - rem).clamp(0, total),
      priceEur: price,
      pricePerSessionEur: (j['pricePerSessionEur'] as num?)?.toDouble() ??
          (total > 0 ? price / total : 0.0),
      expiresAt: j['expiresAt']?.toString(),
      status: j['status']?.toString() ?? 'ACTIVE',
      notes: j['notes']?.toString(),
      createdAt: _parseDateTime(j['createdAt']),
      updatedAt: _parseDateTime(j['updatedAt']),
    );
  }
}

class PtCreditTransaction {
  final int id;
  final int packId;
  final String packName;
  final int userId;
  final int deltaCredits;
  final int balanceAfter;
  final String transactionType;
  final String? reason;
  final int? actorUserId;
  final String? actorName;
  final DateTime? createdAt;

  const PtCreditTransaction({
    required this.id,
    required this.packId,
    required this.packName,
    required this.userId,
    required this.deltaCredits,
    required this.balanceAfter,
    required this.transactionType,
    this.reason,
    this.actorUserId,
    this.actorName,
    this.createdAt,
  });

  factory PtCreditTransaction.fromJson(Map<String, dynamic> j) => PtCreditTransaction(
        id: (j['id'] as num?)?.toInt() ?? 0,
        packId: (j['packId'] as num?)?.toInt() ?? 0,
        packName: j['packName']?.toString() ?? '',
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        deltaCredits: (j['deltaCredits'] as num?)?.toInt() ?? 0,
        balanceAfter: (j['balanceAfter'] as num?)?.toInt() ?? 0,
        transactionType: j['transactionType']?.toString() ?? 'CONSUME',
        reason: j['reason']?.toString(),
        actorUserId: (j['actorUserId'] as num?)?.toInt(),
        actorName: j['actorName']?.toString(),
        createdAt: _parseDateTime(j['createdAt']),
      );
}

class MyPtPacks {
  final int organizationId;
  final int totalRemainingCredits;
  final List<PtSessionPack> packs;
  final List<PtCreditTransaction> recentTransactions;

  const MyPtPacks({
    required this.organizationId,
    this.totalRemainingCredits = 0,
    this.packs = const [],
    this.recentTransactions = const [],
  });

  factory MyPtPacks.fromJson(Map<String, dynamic> j) => MyPtPacks(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        totalRemainingCredits: (j['totalRemainingCredits'] as num?)?.toInt() ?? 0,
        packs: ((j['packs'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => PtSessionPack.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        recentTransactions: ((j['recentTransactions'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => PtCreditTransaction.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class LowBalanceUpsell {
  final int packId;
  final int userId;
  final String memberName;
  final String packName;
  final int remainingCredits;
  final int totalCredits;
  final String? expiresAt;
  final String? coachName;

  const LowBalanceUpsell({
    required this.packId,
    required this.userId,
    required this.memberName,
    required this.packName,
    required this.remainingCredits,
    required this.totalCredits,
    this.expiresAt,
    this.coachName,
  });

  factory LowBalanceUpsell.fromJson(Map<String, dynamic> j) => LowBalanceUpsell(
        packId: (j['packId'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        memberName: j['memberName']?.toString() ?? '',
        packName: j['packName']?.toString() ?? '',
        remainingCredits: (j['remainingCredits'] as num?)?.toInt() ?? 0,
        totalCredits: (j['totalCredits'] as num?)?.toInt() ?? 0,
        expiresAt: j['expiresAt']?.toString(),
        coachName: j['coachName']?.toString(),
      );
}

class PtRevenueForecast {
  final int organizationId;
  final int activePacksCount;
  final int totalRemainingCredits;
  final int sessionsConsumed30d;
  final double deferredRevenueEur;
  final double recognizedRevenue30dEur;
  final double avgRevenuePerSessionEur;
  final List<LowBalanceUpsell> lowBalanceUpsellCandidates;

  const PtRevenueForecast({
    required this.organizationId,
    this.activePacksCount = 0,
    this.totalRemainingCredits = 0,
    this.sessionsConsumed30d = 0,
    this.deferredRevenueEur = 0.0,
    this.recognizedRevenue30dEur = 0.0,
    this.avgRevenuePerSessionEur = 0.0,
    this.lowBalanceUpsellCandidates = const [],
  });

  factory PtRevenueForecast.fromJson(Map<String, dynamic> j) => PtRevenueForecast(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        activePacksCount: (j['activePacksCount'] as num?)?.toInt() ?? 0,
        totalRemainingCredits: (j['totalRemainingCredits'] as num?)?.toInt() ?? 0,
        sessionsConsumed30d: (j['sessionsConsumed30d'] as num?)?.toInt() ?? 0,
        deferredRevenueEur: (j['deferredRevenueEur'] as num?)?.toDouble() ?? 0.0,
        recognizedRevenue30dEur: (j['recognizedRevenue30dEur'] as num?)?.toDouble() ?? 0.0,
        avgRevenuePerSessionEur: (j['avgRevenuePerSessionEur'] as num?)?.toDouble() ?? 0.0,
        lowBalanceUpsellCandidates: ((j['lowBalanceUpsellCandidates'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => LowBalanceUpsell.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class WeeklyCheckInTrendPoint {
  final String weekStart;
  final int checkIns;

  const WeeklyCheckInTrendPoint({
    required this.weekStart,
    required this.checkIns,
  });

  factory WeeklyCheckInTrendPoint.fromJson(Map<String, dynamic> j) =>
      WeeklyCheckInTrendPoint(
        weekStart: j['weekStart']?.toString() ?? '',
        checkIns: (j['checkIns'] as num?)?.toInt() ?? 0,
      );
}

class CheckInTimelineEntry {
  final int id;
  final String method;
  final DateTime checkedInAt;
  final DateTime? checkedOutAt;
  final int? durationMinutes;

  const CheckInTimelineEntry({
    required this.id,
    required this.method,
    required this.checkedInAt,
    this.checkedOutAt,
    this.durationMinutes,
  });

  factory CheckInTimelineEntry.fromJson(Map<String, dynamic> j) =>
      CheckInTimelineEntry(
        id: (j['id'] as num?)?.toInt() ?? 0,
        method: j['method']?.toString() ?? 'QR',
        checkedInAt: _parseDateTime(j['checkedInAt']) ?? DateTime.now(),
        checkedOutAt: _parseDateTime(j['checkedOutAt']),
        durationMinutes: (j['durationMinutes'] as num?)?.toInt(),
      );
}

class MemberCheckInAnalytics {
  final int organizationId;
  final int userId;
  final int totalCheckIns90d;
  final double avgWeeklyCheckIns;
  final int? avgSessionDurationMinutes;
  final String? preferredTimeSlot;
  final int classesAttended90d;
  final int classesNoShow90d;
  final double? classAttendanceRatePct;
  final List<WeeklyCheckInTrendPoint> weeklyTrend8w;
  final List<CheckInTimelineEntry> recentTimeline;

  const MemberCheckInAnalytics({
    required this.organizationId,
    required this.userId,
    this.totalCheckIns90d = 0,
    this.avgWeeklyCheckIns = 0.0,
    this.avgSessionDurationMinutes,
    this.preferredTimeSlot,
    this.classesAttended90d = 0,
    this.classesNoShow90d = 0,
    this.classAttendanceRatePct,
    this.weeklyTrend8w = const [],
    this.recentTimeline = const [],
  });

  factory MemberCheckInAnalytics.fromJson(Map<String, dynamic> j) =>
      MemberCheckInAnalytics(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        totalCheckIns90d: (j['totalCheckIns90d'] as num?)?.toInt() ?? 0,
        avgWeeklyCheckIns: (j['avgWeeklyCheckIns'] as num?)?.toDouble() ?? 0.0,
        avgSessionDurationMinutes: (j['avgSessionDurationMinutes'] as num?)?.toInt(),
        preferredTimeSlot: j['preferredTimeSlot']?.toString(),
        classesAttended90d: (j['classesAttended90d'] as num?)?.toInt() ?? 0,
        classesNoShow90d: (j['classesNoShow90d'] as num?)?.toInt() ?? 0,
        classAttendanceRatePct: (j['classAttendanceRatePct'] as num?)?.toDouble(),
        weeklyTrend8w: ((j['weeklyTrend8w'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => WeeklyCheckInTrendPoint.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        recentTimeline: ((j['recentTimeline'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => CheckInTimelineEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class RetentionPlaybook {
  final int id;
  final int organizationId;
  final String name;
  final String triggerType;
  final int inactivityDays;
  final String channel; // CHAT_NUDGE | WINBACK_OFFER
  final String messageTemplate;
  final bool active;
  final DateTime? updatedAt;

  const RetentionPlaybook({
    required this.id,
    required this.organizationId,
    required this.name,
    required this.triggerType,
    this.inactivityDays = 14,
    this.channel = 'CHAT_NUDGE',
    required this.messageTemplate,
    this.active = true,
    this.updatedAt,
  });

  factory RetentionPlaybook.fromJson(Map<String, dynamic> j) => RetentionPlaybook(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        name: j['name']?.toString() ?? '',
        triggerType: j['triggerType']?.toString() ?? 'INACTIVE_14D',
        inactivityDays: (j['inactivityDays'] as num?)?.toInt() ?? 14,
        channel: j['channel']?.toString() ?? 'CHAT_NUDGE',
        messageTemplate: j['messageTemplate']?.toString() ?? '',
        active: j['active'] as bool? ?? true,
        updatedAt: _parseDateTime(j['updatedAt']),
      );
}

class RetentionIntervention {
  final int id;
  final int organizationId;
  final int userId;
  final String memberName;
  final int? assignedStaffUserId;
  final String? assignedStaffName;
  final double? riskScore;
  final String status; // OPEN | REDEEMED | RESCUED | EXPIRED
  final String? offerCode;
  final String? offerType;
  final String? offerLabel;
  final String? offerExpiresAt;
  final String message;
  final int? chatMessageId;
  final DateTime? triggeredAt;
  final DateTime? resolvedAt;

  const RetentionIntervention({
    required this.id,
    required this.organizationId,
    required this.userId,
    required this.memberName,
    this.assignedStaffUserId,
    this.assignedStaffName,
    this.riskScore,
    required this.status,
    this.offerCode,
    this.offerType,
    this.offerLabel,
    this.offerExpiresAt,
    this.message = '',
    this.chatMessageId,
    this.triggeredAt,
    this.resolvedAt,
  });

  factory RetentionIntervention.fromJson(Map<String, dynamic> j) =>
      RetentionIntervention(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        memberName: j['memberName']?.toString() ?? '',
        assignedStaffUserId: (j['assignedStaffUserId'] as num?)?.toInt(),
        assignedStaffName: j['assignedStaffName']?.toString(),
        riskScore: (j['riskScore'] as num?)?.toDouble(),
        status: j['status']?.toString() ?? 'OPEN',
        offerCode: j['offerCode']?.toString(),
        offerType: j['offerType']?.toString(),
        offerLabel: j['offerLabel']?.toString(),
        offerExpiresAt: j['offerExpiresAt']?.toString(),
        message: j['message']?.toString() ?? '',
        chatMessageId: (j['chatMessageId'] as num?)?.toInt(),
        triggeredAt: _parseDateTime(j['triggeredAt']),
        resolvedAt: _parseDateTime(j['resolvedAt']),
      );
}

class RetentionSummary {
  final int organizationId;
  final double recoveredMrr30dEur;
  final int membersRescued30d;
  final int totalInterventions30d;
  final int openInterventions;
  final double rescueConversionPct;
  final List<RetentionPlaybook> playbooks;
  final List<RetentionIntervention> recentInterventions;

  const RetentionSummary({
    required this.organizationId,
    this.recoveredMrr30dEur = 0.0,
    this.membersRescued30d = 0,
    this.totalInterventions30d = 0,
    this.openInterventions = 0,
    this.rescueConversionPct = 0.0,
    this.playbooks = const [],
    this.recentInterventions = const [],
  });

  factory RetentionSummary.fromJson(Map<String, dynamic> j) => RetentionSummary(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        recoveredMrr30dEur: (j['recoveredMrr30dEur'] as num?)?.toDouble() ?? 0.0,
        membersRescued30d: (j['membersRescued30d'] as num?)?.toInt() ?? 0,
        totalInterventions30d: (j['totalInterventions30d'] as num?)?.toInt() ?? 0,
        openInterventions: (j['openInterventions'] as num?)?.toInt() ?? 0,
        rescueConversionPct: (j['rescueConversionPct'] as num?)?.toDouble() ?? 0.0,
        playbooks: ((j['playbooks'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RetentionPlaybook.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        recentInterventions: ((j['recentInterventions'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RetentionIntervention.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class BatchOutreachResult {
  final int sentCount;
  final int skippedCooldownCount;
  final int skippedIneligibleCount;
  final List<RetentionIntervention> interventions;

  const BatchOutreachResult({
    this.sentCount = 0,
    this.skippedCooldownCount = 0,
    this.skippedIneligibleCount = 0,
    this.interventions = const [],
  });

  factory BatchOutreachResult.fromJson(Map<String, dynamic> j) =>
      BatchOutreachResult(
        sentCount: (j['sentCount'] as num?)?.toInt() ?? 0,
        skippedCooldownCount: (j['skippedCooldownCount'] as num?)?.toInt() ?? 0,
        skippedIneligibleCount: (j['skippedIneligibleCount'] as num?)?.toInt() ?? 0,
        interventions: ((j['interventions'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RetentionIntervention.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class OrganizationAuditLog {
  final int id;
  final int organizationId;
  final int? actorUserId;
  final String actorName;
  final String actorUsername;
  final String action;
  final String? targetType;
  final int? targetId;
  final String summary;
  final String? metadataJson;
  final String? ipAddress;
  final DateTime? createdAt;

  const OrganizationAuditLog({
    required this.id,
    required this.organizationId,
    this.actorUserId,
    required this.actorName,
    this.actorUsername = '',
    required this.action,
    this.targetType,
    this.targetId,
    required this.summary,
    this.metadataJson,
    this.ipAddress,
    this.createdAt,
  });

  factory OrganizationAuditLog.fromJson(Map<String, dynamic> j) =>
      OrganizationAuditLog(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        actorUserId: (j['actorUserId'] as num?)?.toInt(),
        actorName: j['actorName']?.toString() ?? 'Sistema',
        actorUsername: j['actorUsername']?.toString() ?? '',
        action: j['action']?.toString() ?? '',
        targetType: j['targetType']?.toString(),
        targetId: j['targetId'] is num
            ? (j['targetId'] as num).toInt()
            : int.tryParse(j['targetId']?.toString() ?? ''),
        summary: j['summary']?.toString() ?? '',
        metadataJson: j['metadataJson']?.toString(),
        ipAddress: j['ipAddress']?.toString(),
        createdAt: _parseDateTime(j['createdAt']),
      );
}

class AuditLogPage {
  final List<OrganizationAuditLog> items;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;
  final int retentionDays;

  const AuditLogPage({
    this.items = const [],
    this.page = 0,
    this.size = 25,
    this.totalElements = 0,
    this.totalPages = 0,
    this.retentionDays = 90,
  });

  factory AuditLogPage.fromJson(Map<String, dynamic> j) => AuditLogPage(
        items: ((j['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => OrganizationAuditLog.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        page: (j['page'] as num?)?.toInt() ?? 0,
        size: (j['size'] as num?)?.toInt() ?? 25,
        totalElements: (j['totalElements'] as num?)?.toInt() ?? 0,
        totalPages: (j['totalPages'] as num?)?.toInt() ?? 0,
        retentionDays: (j['retentionDays'] as num?)?.toInt() ?? 90,
      );
}
