class ProgressionData {
  final String date;
  final double weight;
  final int reps;
  final double estimated1RM;

  ProgressionData({required this.date, required this.weight,
    required this.reps, required this.estimated1RM});

  factory ProgressionData.fromJson(Map<String, dynamic> json) => ProgressionData(
    date: json['date'] ?? '', weight: (json['weight'] ?? 0).toDouble(),
    reps: json['reps'] ?? 0, estimated1RM: (json['estimated1RM'] ?? 0).toDouble(),
  );
}

class VolumeData {
  final String weekLabel;
  final double totalVolume;

  VolumeData({required this.weekLabel, required this.totalVolume});

  factory VolumeData.fromJson(Map<String, dynamic> json) => VolumeData(
    weekLabel: json['weekLabel'] ?? '',
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
  );
}

class MuscleDistribution {
  final String muscleGroup;
  final double volume;
  final double percentage;

  MuscleDistribution({required this.muscleGroup, required this.volume, required this.percentage});

  factory MuscleDistribution.fromJson(Map<String, dynamic> json) => MuscleDistribution(
    muscleGroup: json['muscleGroup'],
    volume: (json['volume'] ?? 0).toDouble(),
    percentage: (json['percentage'] ?? 0).toDouble(),
  );
}

class PersonalRecord {
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final double best1RM;
  final double maxWeight;
  final int maxReps;

  PersonalRecord({required this.exerciseId, required this.exerciseName,
    required this.muscleGroup, required this.best1RM,
    required this.maxWeight, required this.maxReps});

  factory PersonalRecord.fromJson(Map<String, dynamic> json) => PersonalRecord(
    exerciseId: json['exerciseId'], exerciseName: json['exerciseName'],
    muscleGroup: json['muscleGroup'] ?? '',
    best1RM: (json['best1RM'] ?? 0).toDouble(),
    maxWeight: (json['maxWeight'] ?? 0).toDouble(),
    maxReps: json['maxReps'] ?? 0,
  );
}
