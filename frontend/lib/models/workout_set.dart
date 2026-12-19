/// Classification of a logged set in CarviGym Workout Science v4.0.
///
/// Mirrors backend `com.carvigym.api.workout.entity.SetType`.
enum SetType {
  normal('NORMAL', '', 'Serie efectiva'),
  warmup('WARMUP', 'W', 'Calentamiento'),
  dropset('DROPSET', 'D', 'Drop-set'),
  failure('FAILURE', 'F', 'Al fallo');

  final String apiValue;
  final String badge;
  final String label;

  const SetType(this.apiValue, this.badge, this.label);

  bool get isWorking => this != SetType.warmup;

  static SetType parse(Object? raw) {
    final normalized = raw?.toString().trim().toUpperCase();
    return switch (normalized) {
      'WARMUP' => SetType.warmup,
      'DROPSET' => SetType.dropset,
      'FAILURE' => SetType.failure,
      _ => SetType.normal,
    };
  }
}

/// Formats decimal RPE cleanly: whole numbers omit `.0` (`9`), half-steps keep `.5` (`8.5`).
String formatRpe(double rpe) =>
    rpe == rpe.roundToDouble() ? rpe.toStringAsFixed(0) : rpe.toStringAsFixed(1);

class WorkoutSet {
  final int id;
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final int setNumber;
  final double weight;
  final int reps;
  final double? rpe;
  final SetType setType;
  final String? supersetGroup;
  final String? notes;
  final double? estimated1RM;
  final int? formScore;
  final bool verified;
  final double? avgVelocity;
  final String? formFeedback;
  final String? completedAt;

  WorkoutSet({
    required this.id,
    required this.exerciseId,
    required this.exerciseName,
    this.muscleGroup = '',
    required this.setNumber,
    required this.weight,
    required this.reps,
    this.rpe,
    this.setType = SetType.normal,
    this.supersetGroup,
    this.notes,
    this.estimated1RM,
    this.formScore,
    this.verified = false,
    this.avgVelocity,
    this.formFeedback,
    this.completedAt,
  });

  bool get isWorking => setType != SetType.warmup;

  WorkoutSet copyWith({
    int? id,
    int? exerciseId,
    String? exerciseName,
    String? muscleGroup,
    int? setNumber,
    double? weight,
    int? reps,
    double? rpe,
    bool clearRpe = false,
    SetType? setType,
    String? supersetGroup,
    bool clearSupersetGroup = false,
    String? notes,
    bool clearNotes = false,
    double? estimated1RM,
    bool clearEstimated1RM = false,
    int? formScore,
    bool? verified,
    double? avgVelocity,
    String? formFeedback,
    String? completedAt,
  }) =>
      WorkoutSet(
        id: id ?? this.id,
        exerciseId: exerciseId ?? this.exerciseId,
        exerciseName: exerciseName ?? this.exerciseName,
        muscleGroup: muscleGroup ?? this.muscleGroup,
        setNumber: setNumber ?? this.setNumber,
        weight: weight ?? this.weight,
        reps: reps ?? this.reps,
        rpe: clearRpe ? null : (rpe ?? this.rpe),
        setType: setType ?? this.setType,
        supersetGroup:
            clearSupersetGroup ? null : (supersetGroup ?? this.supersetGroup),
        notes: clearNotes ? null : (notes ?? this.notes),
        estimated1RM:
            clearEstimated1RM ? null : (estimated1RM ?? this.estimated1RM),
        formScore: formScore ?? this.formScore,
        verified: verified ?? this.verified,
        avgVelocity: avgVelocity ?? this.avgVelocity,
        formFeedback: formFeedback ?? this.formFeedback,
        completedAt: completedAt ?? this.completedAt,
      );

  factory WorkoutSet.fromJson(Map<String, dynamic> json) => WorkoutSet(
        id: (json['id'] as num?)?.toInt() ?? 0,
        exerciseId: (json['exerciseId'] as num?)?.toInt() ?? 0,
        exerciseName: json['exerciseName']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        setNumber: (json['setNumber'] as num?)?.toInt() ?? 0,
        weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
        reps: (json['reps'] as num?)?.toInt() ?? 0,
        rpe: (json['rpe'] as num?)?.toDouble(),
        setType: SetType.parse(json['setType']),
        supersetGroup: json['supersetGroup']?.toString(),
        notes: json['notes']?.toString(),
        estimated1RM: (json['estimated1RM'] as num?)?.toDouble(),
        formScore: (json['formScore'] as num?)?.toInt(),
        verified: json['verified'] as bool? ?? false,
        avgVelocity: (json['avgVelocity'] as num?)?.toDouble(),
        formFeedback: json['formFeedback']?.toString(),
        completedAt: json['completedAt']?.toString(),
      );
}

class WorkoutSetRequest {
  final String? operationId;
  final int exerciseId;
  final double weight;
  final int reps;
  final double? rpe;
  final SetType setType;
  final String? supersetGroup;
  final String? notes;
  final int? formScore;
  final double? avgVelocity;
  final String? formFeedback;

  WorkoutSetRequest({
    this.operationId,
    required this.exerciseId,
    required this.weight,
    required this.reps,
    this.rpe,
    this.setType = SetType.normal,
    this.supersetGroup,
    this.notes,
    this.formScore,
    this.avgVelocity,
    this.formFeedback,
  });

  factory WorkoutSetRequest.fromJson(Map<String, dynamic> json) =>
      WorkoutSetRequest(
        operationId: json['operationId'] as String?,
        exerciseId: json['exerciseId'] as int,
        weight: (json['weight'] as num).toDouble(),
        reps: json['reps'] as int,
        rpe: (json['rpe'] as num?)?.toDouble(),
        setType: SetType.parse(json['setType']),
        supersetGroup: json['supersetGroup'] as String?,
        notes: json['notes'] as String?,
        formScore: json['formScore'] as int?,
        avgVelocity: (json['avgVelocity'] as num?)?.toDouble(),
        formFeedback: json['formFeedback'] as String?,
      );

  Map<String, dynamic> toJson() => {
        if (operationId != null) 'operationId': operationId,
        'exerciseId': exerciseId,
        'weight': weight,
        'reps': reps,
        'setType': setType.apiValue,
        if (rpe != null) 'rpe': rpe,
        if (supersetGroup != null && supersetGroup!.trim().isNotEmpty)
          'supersetGroup': supersetGroup!.trim().toUpperCase(),
        if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
        if (formScore != null) 'formScore': formScore,
        if (avgVelocity != null) 'avgVelocity': avgVelocity,
        if (formFeedback != null && formFeedback!.isNotEmpty)
          'formFeedback': formFeedback,
      };
}

class WorkoutSetUpdateRequest {
  final double? weight;
  final int? reps;
  final double? rpe;
  final SetType? setType;
  final String? supersetGroup;
  final String? notes;
  final int? formScore;
  final double? avgVelocity;
  final String? formFeedback;

  const WorkoutSetUpdateRequest({
    this.weight,
    this.reps,
    this.rpe,
    this.setType,
    this.supersetGroup,
    this.notes,
    this.formScore,
    this.avgVelocity,
    this.formFeedback,
  });

  Map<String, dynamic> toJson() => {
        if (weight != null) 'weight': weight,
        if (reps != null) 'reps': reps,
        'rpe': rpe,
        if (setType != null) 'setType': setType!.apiValue,
        'supersetGroup': (supersetGroup != null && supersetGroup!.trim().isNotEmpty)
            ? supersetGroup!.trim().toUpperCase()
            : null,
        'notes': (notes != null && notes!.trim().isNotEmpty) ? notes!.trim() : null,
        if (formScore != null) 'formScore': formScore,
        if (avgVelocity != null) 'avgVelocity': avgVelocity,
        if (formFeedback != null) 'formFeedback': formFeedback,
      };
}
