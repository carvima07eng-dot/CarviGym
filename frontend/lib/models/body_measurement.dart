DateTime? _parseDateTime(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString());

class BodyMeasurement {
  final int id;
  final String measuredOn;
  final double? weightKg;
  final double? bodyFatPct;
  final double? neckCm;
  final double? shouldersCm;
  final double? chestCm;
  final double? waistCm;
  final double? hipsCm;
  final double? leftBicepCm;
  final double? rightBicepCm;
  final double? leftThighCm;
  final double? rightThighCm;
  final double? leftCalfCm;
  final double? rightCalfCm;
  final String? notes;
  final DateTime? createdAt;

  const BodyMeasurement({
    required this.id,
    required this.measuredOn,
    this.weightKg,
    this.bodyFatPct,
    this.neckCm,
    this.shouldersCm,
    this.chestCm,
    this.waistCm,
    this.hipsCm,
    this.leftBicepCm,
    this.rightBicepCm,
    this.leftThighCm,
    this.rightThighCm,
    this.leftCalfCm,
    this.rightCalfCm,
    this.notes,
    this.createdAt,
  });

  DateTime? get measuredDate => DateTime.tryParse(measuredOn);

  double? get avgBicepCm => _avgPair(leftBicepCm, rightBicepCm);
  double? get avgThighCm => _avgPair(leftThighCm, rightThighCm);
  double? get avgCalfCm => _avgPair(leftCalfCm, rightCalfCm);

  static double? _avgPair(double? a, double? b) {
    if (a != null && b != null) return (a + b) / 2.0;
    return a ?? b;
  }

  factory BodyMeasurement.fromJson(Map<String, dynamic> j) => BodyMeasurement(
        id: (j['id'] as num?)?.toInt() ?? 0,
        measuredOn: j['measuredOn']?.toString() ?? '',
        weightKg: (j['weightKg'] as num?)?.toDouble(),
        bodyFatPct: (j['bodyFatPct'] as num?)?.toDouble(),
        neckCm: (j['neckCm'] as num?)?.toDouble(),
        shouldersCm: (j['shouldersCm'] as num?)?.toDouble(),
        chestCm: (j['chestCm'] as num?)?.toDouble(),
        waistCm: (j['waistCm'] as num?)?.toDouble(),
        hipsCm: (j['hipsCm'] as num?)?.toDouble(),
        leftBicepCm: (j['leftBicepCm'] as num?)?.toDouble(),
        rightBicepCm: (j['rightBicepCm'] as num?)?.toDouble(),
        leftThighCm: (j['leftThighCm'] as num?)?.toDouble(),
        rightThighCm: (j['rightThighCm'] as num?)?.toDouble(),
        leftCalfCm: (j['leftCalfCm'] as num?)?.toDouble(),
        rightCalfCm: (j['rightCalfCm'] as num?)?.toDouble(),
        notes: j['notes']?.toString(),
        createdAt: _parseDateTime(j['createdAt']),
      );
}

class BodyMeasurementDeltas {
  final double? weightVsBaselineKg;
  final double? weightVsPreviousKg;
  final double? bodyFatVsBaselinePct;
  final double? bodyFatVsPreviousPct;
  final double? waistVsBaselineCm;
  final double? waistVsPreviousCm;
  final double? chestVsBaselineCm;
  final double? chestVsPreviousCm;
  final double? armsAvgVsBaselineCm;
  final double? armsAvgVsPreviousCm;
  final double? thighsAvgVsBaselineCm;
  final double? thighsAvgVsPreviousCm;

  const BodyMeasurementDeltas({
    this.weightVsBaselineKg,
    this.weightVsPreviousKg,
    this.bodyFatVsBaselinePct,
    this.bodyFatVsPreviousPct,
    this.waistVsBaselineCm,
    this.waistVsPreviousCm,
    this.chestVsBaselineCm,
    this.chestVsPreviousCm,
    this.armsAvgVsBaselineCm,
    this.armsAvgVsPreviousCm,
    this.thighsAvgVsBaselineCm,
    this.thighsAvgVsPreviousCm,
  });

  factory BodyMeasurementDeltas.fromJson(Map<String, dynamic> j) =>
      BodyMeasurementDeltas(
        weightVsBaselineKg: (j['weightVsBaselineKg'] as num?)?.toDouble(),
        weightVsPreviousKg: (j['weightVsPreviousKg'] as num?)?.toDouble(),
        bodyFatVsBaselinePct: (j['bodyFatVsBaselinePct'] as num?)?.toDouble(),
        bodyFatVsPreviousPct: (j['bodyFatVsPreviousPct'] as num?)?.toDouble(),
        waistVsBaselineCm: (j['waistVsBaselineCm'] as num?)?.toDouble(),
        waistVsPreviousCm: (j['waistVsPreviousCm'] as num?)?.toDouble(),
        chestVsBaselineCm: (j['chestVsBaselineCm'] as num?)?.toDouble(),
        chestVsPreviousCm: (j['chestVsPreviousCm'] as num?)?.toDouble(),
        armsAvgVsBaselineCm: (j['armsAvgVsBaselineCm'] as num?)?.toDouble(),
        armsAvgVsPreviousCm: (j['armsAvgVsPreviousCm'] as num?)?.toDouble(),
        thighsAvgVsBaselineCm: (j['thighsAvgVsBaselineCm'] as num?)?.toDouble(),
        thighsAvgVsPreviousCm: (j['thighsAvgVsPreviousCm'] as num?)?.toDouble(),
      );
}

class BodyMeasurementOverview {
  final BodyMeasurement? latest;
  final BodyMeasurement? baseline;
  final BodyMeasurementDeltas? deltas;
  final double? bicepSymmetryPct;
  final double? thighSymmetryPct;
  final double? calfSymmetryPct;
  final List<BodyMeasurement> history;

  const BodyMeasurementOverview({
    this.latest,
    this.baseline,
    this.deltas,
    this.bicepSymmetryPct,
    this.thighSymmetryPct,
    this.calfSymmetryPct,
    this.history = const [],
  });

  bool get isEmpty => latest == null && history.isEmpty;

  factory BodyMeasurementOverview.fromJson(Map<String, dynamic> j) =>
      BodyMeasurementOverview(
        latest: j['latest'] is Map
            ? BodyMeasurement.fromJson(Map<String, dynamic>.from(j['latest'] as Map))
            : null,
        baseline: j['baseline'] is Map
            ? BodyMeasurement.fromJson(Map<String, dynamic>.from(j['baseline'] as Map))
            : null,
        deltas: j['deltas'] is Map
            ? BodyMeasurementDeltas.fromJson(Map<String, dynamic>.from(j['deltas'] as Map))
            : null,
        bicepSymmetryPct: (j['bicepSymmetryPct'] as num?)?.toDouble(),
        thighSymmetryPct: (j['thighSymmetryPct'] as num?)?.toDouble(),
        calfSymmetryPct: (j['calfSymmetryPct'] as num?)?.toDouble(),
        history: ((j['history'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => BodyMeasurement.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}
