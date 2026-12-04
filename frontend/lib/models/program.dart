DateTime? _parseDateTime(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString());

/// Spanish display labels mirroring backend `ProgramGoal` enum.
String programGoalLabel(String goal) => switch (goal.trim().toUpperCase()) {
      'HYPERTROPHY' => 'Hipertrofia',
      'STRENGTH' => 'Fuerza Máxima',
      'FAT_LOSS' => 'Pérdida de Grasa',
      'ATHLETIC' => 'Rendimiento Atlético',
      'POWERBUILDING' => 'Powerbuilding',
      _ => goal,
    };

class ProgramDay {
  final int id;
  final int weekNumber;
  final int dayNumber;
  final String title;
  final String focusMuscles;
  final bool isDeload;
  final double intensityRpeTarget;
  final double volumeMultiplier;
  final int? routineId;
  final String? routineName;
  final int? completedWorkoutId;
  final DateTime? completedAt;
  final bool completed;

  const ProgramDay({
    required this.id,
    required this.weekNumber,
    required this.dayNumber,
    required this.title,
    this.focusMuscles = '',
    this.isDeload = false,
    this.intensityRpeTarget = 7.5,
    this.volumeMultiplier = 1.0,
    this.routineId,
    this.routineName,
    this.completedWorkoutId,
    this.completedAt,
    this.completed = false,
  });

  List<String> get focusMuscleList => focusMuscles
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  factory ProgramDay.fromJson(Map<String, dynamic> j) => ProgramDay(
        id: (j['id'] as num?)?.toInt() ?? 0,
        weekNumber: (j['weekNumber'] as num?)?.toInt() ?? 1,
        dayNumber: (j['dayNumber'] as num?)?.toInt() ?? 1,
        title: j['title']?.toString() ?? '',
        focusMuscles: j['focusMuscles']?.toString() ?? '',
        isDeload: j['isDeload'] as bool? ?? j['deload'] as bool? ?? false,
        intensityRpeTarget: (j['intensityRpeTarget'] as num?)?.toDouble() ?? 7.5,
        volumeMultiplier: (j['volumeMultiplier'] as num?)?.toDouble() ?? 1.0,
        routineId: (j['routineId'] as num?)?.toInt(),
        routineName: j['routineName']?.toString(),
        completedWorkoutId: (j['completedWorkoutId'] as num?)?.toInt(),
        completedAt: _parseDateTime(j['completedAt']),
        completed: j['completed'] as bool? ?? false,
      );
}

class ProgramWeek {
  final int weekNumber;
  final bool isDeload;
  final double intensityRpeTarget;
  final double volumeMultiplier;
  final int completedDays;
  final int totalDays;
  final bool completed;
  final List<ProgramDay> days;

  const ProgramWeek({
    required this.weekNumber,
    this.isDeload = false,
    this.intensityRpeTarget = 7.5,
    this.volumeMultiplier = 1.0,
    this.completedDays = 0,
    this.totalDays = 0,
    this.completed = false,
    this.days = const [],
  });

  double get progress =>
      totalDays <= 0 ? 0.0 : (completedDays / totalDays).clamp(0.0, 1.0);

  factory ProgramWeek.fromJson(Map<String, dynamic> j) => ProgramWeek(
        weekNumber: (j['weekNumber'] as num?)?.toInt() ?? 1,
        isDeload: j['isDeload'] as bool? ?? j['deload'] as bool? ?? false,
        intensityRpeTarget: (j['intensityRpeTarget'] as num?)?.toDouble() ?? 7.5,
        volumeMultiplier: (j['volumeMultiplier'] as num?)?.toDouble() ?? 1.0,
        completedDays: (j['completedDays'] as num?)?.toInt() ?? 0,
        totalDays: (j['totalDays'] as num?)?.toInt() ?? 0,
        completed: j['completed'] as bool? ?? false,
        days: ((j['days'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ProgramDay.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class TrainingProgram {
  final int id;
  final int userId;
  final int? organizationId;
  final String? organizationName;
  final int? assignedByUserId;
  final String? assignedByName;
  final String name;
  final String? description;
  final String goal; // HYPERTROPHY | STRENGTH | FAT_LOSS | ATHLETIC | POWERBUILDING
  final int durationWeeks;
  final int daysPerWeek;
  final int currentWeek;
  final int? deloadWeek;
  final bool active;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? createdAt;
  final int completedDays;
  final int totalDays;
  final double adherencePct;
  final ProgramDay? nextDay;
  final List<ProgramWeek> weeks;
  final List<ProgramDay> days;
  final int? xpAwarded;

  const TrainingProgram({
    required this.id,
    this.userId = 0,
    this.organizationId,
    this.organizationName,
    this.assignedByUserId,
    this.assignedByName,
    required this.name,
    this.description,
    this.goal = 'HYPERTROPHY',
    this.durationWeeks = 6,
    this.daysPerWeek = 4,
    this.currentWeek = 1,
    this.deloadWeek,
    this.active = true,
    this.startedAt,
    this.completedAt,
    this.createdAt,
    this.completedDays = 0,
    this.totalDays = 0,
    this.adherencePct = 0.0,
    this.nextDay,
    this.weeks = const [],
    this.days = const [],
    this.xpAwarded,
  });

  bool get isAssignedByCoach => assignedByUserId != null;
  bool get isCompleted =>
      completedAt != null || (totalDays > 0 && completedDays >= totalDays);
  String get goalLabel => programGoalLabel(goal);
  double get progress =>
      totalDays <= 0 ? 0.0 : (completedDays / totalDays).clamp(0.0, 1.0);

  factory TrainingProgram.fromJson(Map<String, dynamic> j) => TrainingProgram(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        organizationId: (j['organizationId'] as num?)?.toInt(),
        organizationName: j['organizationName']?.toString(),
        assignedByUserId: (j['assignedByUserId'] as num?)?.toInt(),
        assignedByName: j['assignedByName']?.toString(),
        name: j['name']?.toString() ?? '',
        description: j['description']?.toString(),
        goal: j['goal']?.toString() ?? 'HYPERTROPHY',
        durationWeeks: (j['durationWeeks'] as num?)?.toInt() ?? 6,
        daysPerWeek: (j['daysPerWeek'] as num?)?.toInt() ?? 4,
        currentWeek: (j['currentWeek'] as num?)?.toInt() ?? 1,
        deloadWeek: (j['deloadWeek'] as num?)?.toInt(),
        active: j['active'] as bool? ?? false,
        startedAt: _parseDateTime(j['startedAt']),
        completedAt: _parseDateTime(j['completedAt']),
        createdAt: _parseDateTime(j['createdAt']),
        completedDays: (j['completedDays'] as num?)?.toInt() ?? 0,
        totalDays: (j['totalDays'] as num?)?.toInt() ?? 0,
        adherencePct: (j['adherencePct'] as num?)?.toDouble() ?? 0.0,
        nextDay: j['nextDay'] is Map
            ? ProgramDay.fromJson(Map<String, dynamic>.from(j['nextDay'] as Map))
            : null,
        weeks: ((j['weeks'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ProgramWeek.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        days: ((j['days'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ProgramDay.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        xpAwarded: (j['xpAwarded'] as num?)?.toInt(),
      );
}
