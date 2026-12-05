class Routine {
  final int id;
  final int creatorId;
  final String creatorUsername;
  final String name;
  final String? description;
  final bool isPublic;
  final int timesImported;
  final String? createdAt;
  final int? assignedByUserId;
  final String? assignedByName;
  final int? assignedByOrgId;
  final String? assignedByOrgName;
  final int? sourceRoutineId;
  final String? coachNote;
  final int? targetDaysPerWeek;
  final DateTime? assignedAt;
  final int? organizationId;
  final bool isClubTemplate;
  final List<RoutineExercise> exercises;

  Routine({
    required this.id,
    required this.creatorId,
    required this.creatorUsername,
    required this.name,
    this.description,
    this.isPublic = false,
    this.timesImported = 0,
    this.createdAt,
    this.assignedByUserId,
    this.assignedByName,
    this.assignedByOrgId,
    this.assignedByOrgName,
    this.sourceRoutineId,
    this.coachNote,
    this.targetDaysPerWeek,
    this.assignedAt,
    this.organizationId,
    this.isClubTemplate = false,
    this.exercises = const [],
  });

  bool get isCoachAssigned => assignedByUserId != null;

  factory Routine.fromJson(Map<String, dynamic> json) => Routine(
        id: (json['id'] as num?)?.toInt() ?? 0,
        creatorId: (json['creatorId'] as num?)?.toInt() ?? 0,
        creatorUsername: json['creatorUsername']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        description: json['description']?.toString(),
        isPublic: json['isPublic'] as bool? ?? false,
        timesImported: (json['timesImported'] as num?)?.toInt() ?? 0,
        createdAt: json['createdAt']?.toString(),
        assignedByUserId: (json['assignedByUserId'] as num?)?.toInt(),
        assignedByName: json['assignedByName']?.toString(),
        assignedByOrgId: (json['assignedByOrgId'] as num?)?.toInt(),
        assignedByOrgName: json['assignedByOrgName']?.toString(),
        sourceRoutineId: (json['sourceRoutineId'] as num?)?.toInt(),
        coachNote: json['coachNote']?.toString(),
        targetDaysPerWeek: (json['targetDaysPerWeek'] as num?)?.toInt(),
        assignedAt: json['assignedAt'] != null
            ? DateTime.tryParse(json['assignedAt'].toString())
            : null,
        organizationId: (json['organizationId'] as num?)?.toInt(),
        isClubTemplate: json['isClubTemplate'] as bool? ?? false,
        exercises: (json['exercises'] as List?)
                ?.whereType<Map>()
                .map((e) => RoutineExercise.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
      );
}

class RoutineExercise {
  final int? id;
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final int orderIndex;
  final int targetSets;
  final String targetReps;
  final double? targetWeight;
  final int restSeconds;
  final String? supersetGroup;
  final String? notes;

  RoutineExercise({
    this.id,
    required this.exerciseId,
    required this.exerciseName,
    required this.muscleGroup,
    required this.orderIndex,
    required this.targetSets,
    required this.targetReps,
    this.targetWeight,
    this.restSeconds = 90,
    this.supersetGroup,
    this.notes,
  });

  factory RoutineExercise.fromJson(Map<String, dynamic> json) => RoutineExercise(
        id: (json['id'] as num?)?.toInt(),
        exerciseId: (json['exerciseId'] as num?)?.toInt() ?? 0,
        exerciseName: json['exerciseName']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        orderIndex: (json['orderIndex'] as num?)?.toInt() ?? 0,
        targetSets: (json['targetSets'] as num?)?.toInt() ?? 3,
        targetReps: json['targetReps']?.toString() ?? '10',
        targetWeight: (json['targetWeight'] as num?)?.toDouble(),
        restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 90,
        supersetGroup: json['supersetGroup']?.toString(),
        notes: json['notes']?.toString(),
      );
}
