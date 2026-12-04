class ProgressionData {
  final String date;
  final double weight;
  final int reps;
  final double estimated1RM;

  ProgressionData({
    required this.date,
    required this.weight,
    required this.reps,
    required this.estimated1RM,
  });

  factory ProgressionData.fromJson(Map<String, dynamic> json) => ProgressionData(
        date: json['date']?.toString() ?? '',
        weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
        reps: (json['reps'] as num?)?.toInt() ?? 0,
        estimated1RM: (json['estimated1RM'] as num?)?.toDouble() ?? 0.0,
      );
}

class VolumeData {
  final String weekLabel;
  final double totalVolume;

  VolumeData({required this.weekLabel, required this.totalVolume});

  factory VolumeData.fromJson(Map<String, dynamic> json) => VolumeData(
        weekLabel: json['weekLabel']?.toString() ?? '',
        totalVolume: (json['totalVolume'] as num?)?.toDouble() ?? 0.0,
      );
}

class MuscleDistribution {
  final String muscleGroup;
  final double volume;
  final double percentage;

  MuscleDistribution({
    required this.muscleGroup,
    required this.volume,
    required this.percentage,
  });

  factory MuscleDistribution.fromJson(Map<String, dynamic> json) => MuscleDistribution(
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        volume: (json['volume'] as num?)?.toDouble() ?? 0.0,
        percentage: (json['percentage'] as num?)?.toDouble() ?? 0.0,
      );
}

class PersonalRecord {
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final double best1RM;
  final double maxWeight;
  final int maxReps;
  final bool verified;
  final int? bestFormScore;

  PersonalRecord({
    required this.exerciseId,
    required this.exerciseName,
    required this.muscleGroup,
    required this.best1RM,
    required this.maxWeight,
    required this.maxReps,
    this.verified = false,
    this.bestFormScore,
  });

  factory PersonalRecord.fromJson(Map<String, dynamic> json) => PersonalRecord(
        exerciseId: (json['exerciseId'] as num?)?.toInt() ?? 0,
        exerciseName: json['exerciseName']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        best1RM: (json['best1RM'] as num?)?.toDouble() ?? 0.0,
        maxWeight: (json['maxWeight'] as num?)?.toDouble() ?? 0.0,
        maxReps: (json['maxReps'] as num?)?.toInt() ?? 0,
        verified: json['verified'] as bool? ?? false,
        bestFormScore: (json['bestFormScore'] as num?)?.toInt(),
      );
}
