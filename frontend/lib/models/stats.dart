class ProgressionData {
  final String date;
  final double estimated1RM;
  final double maxWeight;
  final int maxReps;

  ProgressionData({required this.date, required this.estimated1RM,
    required this.maxWeight, required this.maxReps});

  factory ProgressionData.fromJson(Map<String, dynamic> json) => ProgressionData(
    date: json['date'], estimated1RM: (json['estimated1RM'] ?? 0).toDouble(),
    maxWeight: (json['maxWeight'] ?? 0).toDouble(), maxReps: json['maxReps'] ?? 0,
  );
}

class VolumeData {
  final String weekStart;
  final double totalVolume;
  final int totalSets;

  VolumeData({required this.weekStart, required this.totalVolume, required this.totalSets});

  factory VolumeData.fromJson(Map<String, dynamic> json) => VolumeData(
    weekStart: json['weekStart'],
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
    totalSets: json['totalSets'] ?? 0,
  );
}

class MuscleDistribution {
  final String muscleGroup;
  final int totalSets;
  final double totalVolume;
  final double percentage;

  MuscleDistribution({required this.muscleGroup, required this.totalSets,
    required this.totalVolume, required this.percentage});

  factory MuscleDistribution.fromJson(Map<String, dynamic> json) => MuscleDistribution(
    muscleGroup: json['muscleGroup'],
    totalSets: json['totalSets'] ?? 0,
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
    percentage: (json['percentage'] ?? 0).toDouble(),
  );
}

class PersonalRecord {
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final double maxWeight;
  final double max1RM;
  final String? achievedAt;

  PersonalRecord({required this.exerciseId, required this.exerciseName,
    required this.muscleGroup, required this.maxWeight,
    required this.max1RM, this.achievedAt});

  factory PersonalRecord.fromJson(Map<String, dynamic> json) => PersonalRecord(
    exerciseId: json['exerciseId'], exerciseName: json['exerciseName'],
    muscleGroup: json['muscleGroup'] ?? '',
    maxWeight: (json['maxWeight'] ?? 0).toDouble(),
    max1RM: (json['max1RM'] ?? 0).toDouble(),
    achievedAt: json['achievedAt'],
  );
}
