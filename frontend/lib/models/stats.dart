import '../widgets/charts/strength_standards_card.dart';
import '../widgets/charts/workout_heatmap.dart';

class ProgressionData {
  final int? workoutId;
  final String date;
  final double weight;
  final int reps;
  final double estimated1RM;

  ProgressionData({
    this.workoutId,
    required this.date,
    required this.weight,
    required this.reps,
    required this.estimated1RM,
  });

  factory ProgressionData.fromJson(Map<String, dynamic> json) => ProgressionData(
        workoutId: (json['workoutId'] as num?)?.toInt(),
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

class PrSparklinePoint {
  final String date;
  final double estimated1RM;

  const PrSparklinePoint({
    required this.date,
    required this.estimated1RM,
  });

  DateTime? get parsedDate => DateTime.tryParse(date);

  factory PrSparklinePoint.fromJson(Map<String, dynamic> json) => PrSparklinePoint(
        date: json['date']?.toString() ?? '',
        estimated1RM: (json['estimated1RM'] as num?)?.toDouble() ?? 0.0,
      );
}

class PersonalRecord {
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final double best1RM;
  final double? previousBest1RM;
  final double? delta1RM;
  final double? deltaPercent;
  final int prCount;
  final List<PrSparklinePoint> sparkline;
  final double maxWeight;
  final int maxReps;
  final bool verified;
  final int? bestFormScore;

  PersonalRecord({
    required this.exerciseId,
    required this.exerciseName,
    required this.muscleGroup,
    required this.best1RM,
    this.previousBest1RM,
    this.delta1RM,
    this.deltaPercent,
    this.prCount = 1,
    this.sparkline = const [],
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
        previousBest1RM: (json['previousBest1RM'] as num?)?.toDouble(),
        delta1RM: (json['delta1RM'] as num?)?.toDouble(),
        deltaPercent: (json['deltaPercent'] as num?)?.toDouble(),
        prCount: (json['prCount'] as num?)?.toInt() ?? 1,
        sparkline: ((json['sparkline'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => PrSparklinePoint.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        maxWeight: (json['maxWeight'] as num?)?.toDouble() ?? 0.0,
        maxReps: (json['maxReps'] as num?)?.toInt() ?? 0,
        verified: json['verified'] as bool? ?? false,
        bestFormScore: (json['bestFormScore'] as num?)?.toInt(),
      );
}

/// [HeatmapDayItem] subclass that preserves the day's Wellness `readinessScore`
/// through `HeatmapDay.toHeatmapDayItem()` without breaking pure-UI chart widgets.
class ReadinessHeatmapDayItem extends HeatmapDayItem {
  final int? readinessScore;

  const ReadinessHeatmapDayItem({
    required super.date,
    super.workoutCount = 0,
    super.volumeKg = 0.0,
    super.totalSets = 0,
    super.intensity,
    this.readinessScore,
  });
}

class HeatmapDay {
  final String date;
  final int workouts;
  final int sets;
  final double volumeKg;
  final int intensityLevel;
  final int? readinessScore;

  const HeatmapDay({
    required this.date,
    this.workouts = 0,
    this.sets = 0,
    this.volumeKg = 0.0,
    this.intensityLevel = 0,
    this.readinessScore,
  });

  DateTime? get parsedDate => DateTime.tryParse(date);

  ReadinessHeatmapDayItem toHeatmapDayItem() => ReadinessHeatmapDayItem(
        date: parsedDate ?? DateTime.now(),
        workoutCount: workouts,
        volumeKg: volumeKg,
        totalSets: sets,
        intensity: intensityLevel,
        readinessScore: readinessScore,
      );

  factory HeatmapDay.fromJson(Map<String, dynamic> j) => HeatmapDay(
        date: j['date']?.toString() ?? '',
        workouts: (j['workouts'] as num?)?.toInt() ?? 0,
        sets: (j['sets'] as num?)?.toInt() ?? 0,
        volumeKg: (j['volumeKg'] as num?)?.toDouble() ?? 0.0,
        intensityLevel: (j['intensityLevel'] as num?)?.toInt() ?? 0,
        readinessScore: (j['readinessScore'] as num?)?.toInt(),
      );
}

class TrainingHeatmap {
  final int weeks;
  final String? startDate;
  final String? endDate;
  final int totalWorkouts;
  final double totalVolumeKg;
  final int activeDays;
  final int longestStreakInWindow;
  final double bestDayVolumeKg;
  final List<HeatmapDay> days;

  const TrainingHeatmap({
    this.weeks = 16,
    this.startDate,
    this.endDate,
    this.totalWorkouts = 0,
    this.totalVolumeKg = 0.0,
    this.activeDays = 0,
    this.longestStreakInWindow = 0,
    this.bestDayVolumeKg = 0.0,
    this.days = const [],
  });

  DateTime? get parsedEndDate =>
      endDate == null ? null : DateTime.tryParse(endDate!);

  List<ReadinessHeatmapDayItem> toHeatmapDayItems() => days
      .where((d) => d.parsedDate != null)
      .map((d) => d.toHeatmapDayItem())
      .toList();

  Map<String, int> get readinessByDateKey => {
        for (final d in days)
          if (d.parsedDate != null && d.readinessScore != null)
            formatHeatmapDateKey(d.parsedDate!): d.readinessScore!,
      };

  factory TrainingHeatmap.fromJson(Map<String, dynamic> j) => TrainingHeatmap(
        weeks: (j['weeks'] as num?)?.toInt() ?? 16,
        startDate: j['startDate']?.toString(),
        endDate: j['endDate']?.toString(),
        totalWorkouts: (j['totalWorkouts'] as num?)?.toInt() ?? 0,
        totalVolumeKg: (j['totalVolumeKg'] as num?)?.toDouble() ?? 0.0,
        activeDays: (j['activeDays'] as num?)?.toInt() ?? 0,
        longestStreakInWindow: (j['longestStreakInWindow'] as num?)?.toInt() ?? 0,
        bestDayVolumeKg: (j['bestDayVolumeKg'] as num?)?.toDouble() ?? 0.0,
        days: ((j['days'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => HeatmapDay.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class LiftStandard {
  final String liftKey;
  final String liftName;
  final String muscleGroup;
  final double best1RmKg;
  final double bodyWeightRatio;
  final String tier;
  final double tierProgressPct;
  final String? nextTierName;
  final double kgToNextTier;
  final bool verified;

  const LiftStandard({
    required this.liftKey,
    required this.liftName,
    required this.muscleGroup,
    this.best1RmKg = 0.0,
    this.bodyWeightRatio = 0.0,
    this.tier = 'NOVICE',
    this.tierProgressPct = 0.0,
    this.nextTierName,
    this.kgToNextTier = 0.0,
    this.verified = false,
  });

  LiftStandardItem toLiftStandardItem() => LiftStandardItem(
        name: liftName,
        estimated1RmKg: best1RmKg,
        bodyWeightRatio: bodyWeightRatio,
        tier: tier,
        nextTier: nextTierName,
        kgToNextTier:
            kgToNextTier.isFinite && kgToNextTier > 0 ? kgToNextTier : null,
        tierProgress: tierProgressPct.isFinite
            ? (tierProgressPct / 100.0).clamp(0.0, 1.0)
            : 0.0,
        verified: verified,
      );

  factory LiftStandard.fromJson(Map<String, dynamic> j) => LiftStandard(
        liftKey: j['liftKey']?.toString() ?? '',
        liftName: j['liftName']?.toString() ?? '',
        muscleGroup: j['muscleGroup']?.toString() ?? '',
        best1RmKg: (j['best1RmKg'] as num?)?.toDouble() ?? 0.0,
        bodyWeightRatio: (j['bodyWeightRatio'] as num?)?.toDouble() ?? 0.0,
        tier: j['tier']?.toString() ?? 'NOVICE',
        tierProgressPct: (j['tierProgressPct'] as num?)?.toDouble() ?? 0.0,
        nextTierName: j['nextTierName']?.toString(),
        kgToNextTier: (j['kgToNextTier'] as num?)?.toDouble() ?? 0.0,
        verified: j['verified'] as bool? ?? false,
      );
}

class StrengthStandards {
  final double bodyWeightKg;
  final int overallScore;
  final String overallTier;
  final double powerTotalKg;
  final double dotsScore;
  final List<LiftStandard> lifts;

  const StrengthStandards({
    this.bodyWeightKg = 0.0,
    this.overallScore = 0,
    this.overallTier = 'NOVICE',
    this.powerTotalKg = 0.0,
    this.dotsScore = 0.0,
    this.lifts = const [],
  });

  List<LiftStandardItem> toLiftStandardItems() =>
      lifts.map((l) => l.toLiftStandardItem()).toList();

  factory StrengthStandards.fromJson(Map<String, dynamic> j) => StrengthStandards(
        bodyWeightKg: (j['bodyWeightKg'] as num?)?.toDouble() ?? 0.0,
        overallScore: (j['overallScore'] as num?)?.toInt() ?? 0,
        overallTier: j['overallTier']?.toString() ?? 'NOVICE',
        powerTotalKg: (j['powerTotalKg'] as num?)?.toDouble() ?? 0.0,
        dotsScore: (j['dotsScore'] as num?)?.toDouble() ?? 0.0,
        lifts: ((j['lifts'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => LiftStandard.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}
