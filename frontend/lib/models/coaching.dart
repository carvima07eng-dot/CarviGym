import 'body_measurement.dart';
import 'organization.dart';
import 'program.dart';
import 'recovery.dart';
import 'routine.dart';
import 'stats.dart';
import 'wellness.dart';
import 'workout.dart';

DateTime? _tryParseDateTime(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString());

class CoachSummary {
  final int userId;
  final String username;
  final String displayName;
  final String? profileImageUrl;
  final String role;
  final String? specialty;
  final int capacity;
  final int assignedClients;
  final double utilizationPct;

  const CoachSummary({
    required this.userId,
    required this.username,
    required this.displayName,
    this.profileImageUrl,
    required this.role,
    this.specialty,
    required this.capacity,
    required this.assignedClients,
    required this.utilizationPct,
  });

  String get name => displayName.trim().isNotEmpty ? displayName : username;

  factory CoachSummary.fromJson(Map<String, dynamic> j) {
    final username = j['username']?.toString() ?? '';
    final display = j['displayName']?.toString();
    return CoachSummary(
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      username: username,
      displayName: (display != null && display.trim().isNotEmpty) ? display : username,
      profileImageUrl: j['profileImageUrl']?.toString(),
      role: j['role']?.toString() ?? 'COACH',
      specialty: j['specialty']?.toString(),
      capacity: (j['capacity'] as num?)?.toInt() ?? 20,
      assignedClients: (j['assignedClients'] as num?)?.toInt() ?? 0,
      utilizationPct: (j['utilizationPct'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class ClientRosterCard {
  final int userId;
  final String username;
  final String displayName;
  final String? profileImageUrl;
  final String membershipStatus;
  final String? department;
  final int? assignedCoachUserId;
  final String? assignedCoachName;
  final int? targetWorkoutsPerWeek;
  final int workoutsThisWeek;
  final int workoutsLast30d;
  final int weeklyAdherencePct;
  final int? currentStreak;
  final int? latestReadinessScore;
  final DateTime? lastWorkoutAt;
  final DateTime? lastCoachCheckinAt;
  final int pinnedNotesCount;
  final String? activeAssignedRoutineName;
  final String churnRiskLevel;
  final int churnRiskScore;

  const ClientRosterCard({
    required this.userId,
    required this.username,
    required this.displayName,
    this.profileImageUrl,
    required this.membershipStatus,
    this.department,
    this.assignedCoachUserId,
    this.assignedCoachName,
    this.targetWorkoutsPerWeek,
    required this.workoutsThisWeek,
    required this.workoutsLast30d,
    required this.weeklyAdherencePct,
    this.currentStreak,
    this.latestReadinessScore,
    this.lastWorkoutAt,
    this.lastCoachCheckinAt,
    required this.pinnedNotesCount,
    this.activeAssignedRoutineName,
    required this.churnRiskLevel,
    required this.churnRiskScore,
  });

  String get name => displayName.trim().isNotEmpty ? displayName : username;

  factory ClientRosterCard.fromJson(Map<String, dynamic> j) {
    final username = j['username']?.toString() ?? '';
    final display = j['displayName']?.toString();
    return ClientRosterCard(
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      username: username,
      displayName: (display != null && display.trim().isNotEmpty) ? display : username,
      profileImageUrl: j['profileImageUrl']?.toString(),
      membershipStatus: j['membershipStatus']?.toString() ?? 'ACTIVE',
      department: j['department']?.toString(),
      assignedCoachUserId: (j['assignedCoachUserId'] as num?)?.toInt(),
      assignedCoachName: j['assignedCoachName']?.toString(),
      targetWorkoutsPerWeek: (j['targetWorkoutsPerWeek'] as num?)?.toInt(),
      workoutsThisWeek: (j['workoutsThisWeek'] as num?)?.toInt() ?? 0,
      workoutsLast30d: (j['workoutsLast30d'] as num?)?.toInt() ?? 0,
      weeklyAdherencePct: (j['weeklyAdherencePct'] as num?)?.toInt() ?? 0,
      currentStreak: (j['currentStreak'] as num?)?.toInt(),
      latestReadinessScore: (j['latestReadinessScore'] as num?)?.toInt(),
      lastWorkoutAt: _tryParseDateTime(j['lastWorkoutAt']),
      lastCoachCheckinAt: _tryParseDateTime(j['lastCoachCheckinAt']),
      pinnedNotesCount: (j['pinnedNotesCount'] as num?)?.toInt() ?? 0,
      activeAssignedRoutineName: j['activeAssignedRoutineName']?.toString(),
      churnRiskLevel: j['churnRiskLevel']?.toString() ?? 'LOW',
      churnRiskScore: (j['churnRiskScore'] as num?)?.toInt() ?? 0,
    );
  }
}

class CoachingRoster {
  final int organizationId;
  final List<CoachSummary> coaches;
  final List<ClientRosterCard> clients;

  const CoachingRoster({
    required this.organizationId,
    required this.coaches,
    required this.clients,
  });

  factory CoachingRoster.fromJson(Map<String, dynamic> j) => CoachingRoster(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        coaches: ((j['coaches'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => CoachSummary.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        clients: ((j['clients'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ClientRosterCard.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class CoachingNote {
  final int id;
  final int organizationId;
  final int clientUserId;
  final String clientName;
  final int authorUserId;
  final String authorName;
  final String category; // GENERAL | TECHNIQUE | NUTRITION | INJURY | CHECKIN | GOAL
  final String visibility; // STAFF_ONLY | SHARED_WITH_CLIENT
  final String content;
  final bool pinned;
  final int? relatedWorkoutId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const CoachingNote({
    required this.id,
    required this.organizationId,
    required this.clientUserId,
    required this.clientName,
    required this.authorUserId,
    required this.authorName,
    required this.category,
    required this.visibility,
    required this.content,
    this.pinned = false,
    this.relatedWorkoutId,
    this.createdAt,
    this.updatedAt,
  });

  bool get isSharedWithClient => visibility == 'SHARED_WITH_CLIENT';

  factory CoachingNote.fromJson(Map<String, dynamic> j) => CoachingNote(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        clientUserId: (j['clientUserId'] as num?)?.toInt() ?? 0,
        clientName: j['clientName']?.toString() ?? '',
        authorUserId: (j['authorUserId'] as num?)?.toInt() ?? 0,
        authorName: j['authorName']?.toString() ?? '',
        category: j['category']?.toString() ?? 'GENERAL',
        visibility: j['visibility']?.toString() ?? 'STAFF_ONLY',
        content: j['content']?.toString() ?? '',
        pinned: j['pinned'] as bool? ?? false,
        relatedWorkoutId: (j['relatedWorkoutId'] as num?)?.toInt(),
        createdAt: _tryParseDateTime(j['createdAt']),
        updatedAt: _tryParseDateTime(j['updatedAt']),
      );
}

class CoachingNudge {
  final int id;
  final int organizationId;
  final int clientUserId;
  final int senderUserId;
  final String senderName;
  final String nudgeType; // CHECKIN | PRAISE | RETENTION | TECHNIQUE | GOAL_REVIEW
  final String message;
  final int? chatMessageId;
  final DateTime? createdAt;

  const CoachingNudge({
    required this.id,
    required this.organizationId,
    required this.clientUserId,
    required this.senderUserId,
    required this.senderName,
    required this.nudgeType,
    required this.message,
    this.chatMessageId,
    this.createdAt,
  });

  factory CoachingNudge.fromJson(Map<String, dynamic> j) => CoachingNudge(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        clientUserId: (j['clientUserId'] as num?)?.toInt() ?? 0,
        senderUserId: (j['senderUserId'] as num?)?.toInt() ?? 0,
        senderName: j['senderName']?.toString() ?? '',
        nudgeType: j['nudgeType']?.toString() ?? 'CHECKIN',
        message: j['message']?.toString() ?? '',
        chatMessageId: (j['chatMessageId'] as num?)?.toInt(),
        createdAt: _tryParseDateTime(j['createdAt']),
      );
}

class AssignedRoutineAdherence {
  final Routine routine;
  final int targetDaysPerWeek;
  final int completedThisWeek;
  final int completedLast30d;
  final int weeklyAdherencePct;

  const AssignedRoutineAdherence({
    required this.routine,
    required this.targetDaysPerWeek,
    required this.completedThisWeek,
    required this.completedLast30d,
    required this.weeklyAdherencePct,
  });

  factory AssignedRoutineAdherence.fromJson(Map<String, dynamic> j) =>
      AssignedRoutineAdherence(
        routine: Routine.fromJson(
          j['routine'] is Map ? Map<String, dynamic>.from(j['routine'] as Map) : const {},
        ),
        targetDaysPerWeek: (j['targetDaysPerWeek'] as num?)?.toInt() ?? 3,
        completedThisWeek: (j['completedThisWeek'] as num?)?.toInt() ?? 0,
        completedLast30d: (j['completedLast30d'] as num?)?.toInt() ?? 0,
        weeklyAdherencePct: (j['weeklyAdherencePct'] as num?)?.toInt() ?? 0,
      );
}

class ClientDossier {
  final int organizationId;
  final int userId;
  final String username;
  final String displayName;
  final String? profileImageUrl;
  final String? fitnessGoal;
  final String? experienceLevel;
  final String membershipStatus;
  final String? department;
  final int? assignedCoachUserId;
  final String? assignedCoachName;
  final int? targetWorkoutsPerWeek;
  final double? targetWeightKg;
  final int? targetCalories;
  final int? targetProteinG;
  final String? bodyGoalSummary;
  final String? goalTargetDate;
  final DateTime? lastCoachCheckinAt;
  final int? currentStreak;
  final bool wellnessConsentGranted;
  final String? waiverStatus;
  final bool parqRiskFlagged;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? emergencyContactRelation;
  final int ptCreditsRemaining;
  final List<PtSessionPack> activePtPacks;
  final TrainingProgram? activeProgram;
  final BodyMeasurementOverview? bodyMeasurements;
  final MemberCheckInAnalytics? checkInAnalytics;
  final List<WorkoutSummary> recentWorkouts;
  final List<PersonalRecord> personalRecords;
  final Recovery? recovery;
  final List<DailyWellness> recentWellness7d;
  final List<AssignedRoutineAdherence> assignedRoutines;
  final List<CoachingNote> notes;
  final List<CoachingNudge> recentNudges;

  const ClientDossier({
    required this.organizationId,
    required this.userId,
    required this.username,
    required this.displayName,
    this.profileImageUrl,
    this.fitnessGoal,
    this.experienceLevel,
    required this.membershipStatus,
    this.department,
    this.assignedCoachUserId,
    this.assignedCoachName,
    this.targetWorkoutsPerWeek,
    this.targetWeightKg,
    this.targetCalories,
    this.targetProteinG,
    this.bodyGoalSummary,
    this.goalTargetDate,
    this.lastCoachCheckinAt,
    this.currentStreak,
    this.wellnessConsentGranted = false,
    this.waiverStatus,
    this.parqRiskFlagged = false,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.emergencyContactRelation,
    this.ptCreditsRemaining = 0,
    this.activePtPacks = const [],
    this.activeProgram,
    this.bodyMeasurements,
    this.checkInAnalytics,
    this.recentWorkouts = const [],
    this.personalRecords = const [],
    this.recovery,
    this.recentWellness7d = const [],
    this.assignedRoutines = const [],
    this.notes = const [],
    this.recentNudges = const [],
  });

  String get name => displayName.trim().isNotEmpty ? displayName : username;

  factory ClientDossier.fromJson(Map<String, dynamic> j) {
    final username = j['username']?.toString() ?? '';
    final display = j['displayName']?.toString();
    return ClientDossier(
      organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
      userId: (j['userId'] as num?)?.toInt() ?? 0,
      username: username,
      displayName: (display != null && display.trim().isNotEmpty) ? display : username,
      profileImageUrl: j['profileImageUrl']?.toString(),
      fitnessGoal: j['fitnessGoal']?.toString(),
      experienceLevel: j['experienceLevel']?.toString(),
      membershipStatus: j['membershipStatus']?.toString() ?? 'ACTIVE',
      department: j['department']?.toString(),
      assignedCoachUserId: (j['assignedCoachUserId'] as num?)?.toInt(),
      assignedCoachName: j['assignedCoachName']?.toString(),
      targetWorkoutsPerWeek: (j['targetWorkoutsPerWeek'] as num?)?.toInt(),
      targetWeightKg: (j['targetWeightKg'] as num?)?.toDouble(),
      targetCalories: (j['targetCalories'] as num?)?.toInt(),
      targetProteinG: (j['targetProteinG'] as num?)?.toInt(),
      bodyGoalSummary: j['bodyGoalSummary']?.toString(),
      goalTargetDate: j['goalTargetDate']?.toString(),
      lastCoachCheckinAt: _tryParseDateTime(j['lastCoachCheckinAt']),
      currentStreak: (j['currentStreak'] as num?)?.toInt(),
      wellnessConsentGranted: j['wellnessConsentGranted'] as bool? ?? false,
      waiverStatus: j['waiverStatus']?.toString(),
      parqRiskFlagged: j['parqRiskFlagged'] as bool? ?? false,
      emergencyContactName: j['emergencyContactName']?.toString(),
      emergencyContactPhone: j['emergencyContactPhone']?.toString(),
      emergencyContactRelation: j['emergencyContactRelation']?.toString(),
      ptCreditsRemaining: (j['ptCreditsRemaining'] as num?)?.toInt() ?? 0,
      activePtPacks: ((j['activePtPacks'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => PtSessionPack.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      activeProgram: j['activeProgram'] is Map
          ? TrainingProgram.fromJson(
              Map<String, dynamic>.from(j['activeProgram'] as Map),
            )
          : null,
      bodyMeasurements: j['bodyMeasurements'] is Map
          ? BodyMeasurementOverview.fromJson(
              Map<String, dynamic>.from(j['bodyMeasurements'] as Map),
            )
          : null,
      checkInAnalytics: j['checkInAnalytics'] is Map
          ? MemberCheckInAnalytics.fromJson(
              Map<String, dynamic>.from(j['checkInAnalytics'] as Map),
            )
          : null,
      recentWorkouts: ((j['recentWorkouts'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => WorkoutSummary.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      personalRecords: ((j['personalRecords'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => PersonalRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      recovery: j['recovery'] is Map
          ? Recovery.fromJson(Map<String, dynamic>.from(j['recovery'] as Map))
          : null,
      recentWellness7d: ((j['recentWellness7d'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => DailyWellness.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      assignedRoutines: ((j['assignedRoutines'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => AssignedRoutineAdherence.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      notes: ((j['notes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => CoachingNote.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      recentNudges: ((j['recentNudges'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => CoachingNudge.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class TrainerUtilization {
  final int coachUserId;
  final String coachName;
  final String? specialty;
  final int assignedClients;
  final int capacity;
  final double utilizationPct;
  final double avgClientWorkouts30d;
  final int atRiskClients;
  final int notesLast30d;
  final int nudgesLast30d;

  const TrainerUtilization({
    required this.coachUserId,
    required this.coachName,
    this.specialty,
    required this.assignedClients,
    required this.capacity,
    required this.utilizationPct,
    required this.avgClientWorkouts30d,
    required this.atRiskClients,
    required this.notesLast30d,
    required this.nudgesLast30d,
  });

  factory TrainerUtilization.fromJson(Map<String, dynamic> j) => TrainerUtilization(
        coachUserId: (j['coachUserId'] as num?)?.toInt() ?? 0,
        coachName: j['coachName']?.toString() ?? '',
        specialty: j['specialty']?.toString(),
        assignedClients: (j['assignedClients'] as num?)?.toInt() ?? 0,
        capacity: (j['capacity'] as num?)?.toInt() ?? 20,
        utilizationPct: (j['utilizationPct'] as num?)?.toDouble() ?? 0.0,
        avgClientWorkouts30d: (j['avgClientWorkouts30d'] as num?)?.toDouble() ?? 0.0,
        atRiskClients: (j['atRiskClients'] as num?)?.toInt() ?? 0,
        notesLast30d: (j['notesLast30d'] as num?)?.toInt() ?? 0,
        nudgesLast30d: (j['nudgesLast30d'] as num?)?.toInt() ?? 0,
      );
}

class CoachingAnalytics {
  final int organizationId;
  final int coachedMemberCount;
  final int uncoachedMemberCount;
  final double coachedRetentionPct;
  final double uncoachedRetentionPct;
  final double retentionLiftPct;
  final double coachedAvgWorkouts30d;
  final double uncoachedAvgWorkouts30d;
  final List<TrainerUtilization> trainers;

  const CoachingAnalytics({
    required this.organizationId,
    required this.coachedMemberCount,
    required this.uncoachedMemberCount,
    required this.coachedRetentionPct,
    required this.uncoachedRetentionPct,
    required this.retentionLiftPct,
    required this.coachedAvgWorkouts30d,
    required this.uncoachedAvgWorkouts30d,
    this.trainers = const [],
  });

  factory CoachingAnalytics.fromJson(Map<String, dynamic> j) => CoachingAnalytics(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        coachedMemberCount: (j['coachedMemberCount'] as num?)?.toInt() ?? 0,
        uncoachedMemberCount: (j['uncoachedMemberCount'] as num?)?.toInt() ?? 0,
        coachedRetentionPct: (j['coachedRetentionPct'] as num?)?.toDouble() ?? 0.0,
        uncoachedRetentionPct: (j['uncoachedRetentionPct'] as num?)?.toDouble() ?? 0.0,
        retentionLiftPct: (j['retentionLiftPct'] as num?)?.toDouble() ?? 0.0,
        coachedAvgWorkouts30d: (j['coachedAvgWorkouts30d'] as num?)?.toDouble() ?? 0.0,
        uncoachedAvgWorkouts30d: (j['uncoachedAvgWorkouts30d'] as num?)?.toDouble() ?? 0.0,
        trainers: ((j['trainers'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => TrainerUtilization.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class MyCoachingPlan {
  final int organizationId;
  final int? coachUserId;
  final String? coachName;
  final String? coachSpecialty;
  final String? coachAvatarUrl;
  final int? targetWorkoutsPerWeek;
  final double? targetWeightKg;
  final int? targetCalories;
  final int? targetProteinG;
  final String? bodyGoalSummary;
  final String? goalTargetDate;
  final DateTime? lastCoachCheckinAt;
  final List<AssignedRoutineAdherence> assignedRoutines;
  final List<CoachingNote> sharedNotes;
  final List<CoachingNudge> recentNudges;

  const MyCoachingPlan({
    required this.organizationId,
    this.coachUserId,
    this.coachName,
    this.coachSpecialty,
    this.coachAvatarUrl,
    this.targetWorkoutsPerWeek,
    this.targetWeightKg,
    this.targetCalories,
    this.targetProteinG,
    this.bodyGoalSummary,
    this.goalTargetDate,
    this.lastCoachCheckinAt,
    this.assignedRoutines = const [],
    this.sharedNotes = const [],
    this.recentNudges = const [],
  });

  bool get hasAssignedCoach => coachUserId != null;

  factory MyCoachingPlan.fromJson(Map<String, dynamic> j) => MyCoachingPlan(
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        coachUserId: (j['coachUserId'] as num?)?.toInt(),
        coachName: j['coachName']?.toString(),
        coachSpecialty: j['coachSpecialty']?.toString(),
        coachAvatarUrl: j['coachAvatarUrl']?.toString(),
        targetWorkoutsPerWeek: (j['targetWorkoutsPerWeek'] as num?)?.toInt(),
        targetWeightKg: (j['targetWeightKg'] as num?)?.toDouble(),
        targetCalories: (j['targetCalories'] as num?)?.toInt(),
        targetProteinG: (j['targetProteinG'] as num?)?.toInt(),
        bodyGoalSummary: j['bodyGoalSummary']?.toString(),
        goalTargetDate: j['goalTargetDate']?.toString(),
        lastCoachCheckinAt: _tryParseDateTime(j['lastCoachCheckinAt']),
        assignedRoutines: ((j['assignedRoutines'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => AssignedRoutineAdherence.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        sharedNotes: ((j['sharedNotes'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => CoachingNote.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        recentNudges: ((j['recentNudges'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => CoachingNudge.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}
