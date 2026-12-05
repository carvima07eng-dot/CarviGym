/// Display labels mirroring backend `Equipment`, `Difficulty`, and `MovementPattern`.
const Map<String, String> equipmentLabels = {
  'BARBELL': 'Barra',
  'DUMBBELL': 'Mancuernas',
  'CABLE': 'Polea',
  'MACHINE': 'Máquina',
  'BODYWEIGHT': 'Peso corporal',
  'KETTLEBELL': 'Kettlebell',
  'BAND': 'Banda',
  'OTHER': 'Otro',
};

const Map<String, String> difficultyLabels = {
  'BEGINNER': 'Principiante',
  'INTERMEDIATE': 'Intermedio',
  'ADVANCED': 'Avanzado',
};

const Map<String, String> movementPatternLabels = {
  'PUSH_HORIZONTAL': 'Empuje horizontal',
  'PUSH_VERTICAL': 'Empuje vertical',
  'PULL_HORIZONTAL': 'Tirón horizontal',
  'PULL_VERTICAL': 'Tirón vertical',
  'SQUAT': 'Sentadilla',
  'HINGE': 'Bisagra de cadera',
  'LUNGE': 'Zancada / Unilateral',
  'CARRY': 'Acarreo',
  'CORE': 'Core / Estabilidad',
  'ISOLATION': 'Aislamiento',
};

String equipmentLabel(String? code) {
  if (code == null || code.trim().isEmpty) return '';
  final key = code.trim().toUpperCase();
  return equipmentLabels[key] ?? code;
}

String difficultyLabel(String? code) {
  if (code == null || code.trim().isEmpty) return '';
  final key = code.trim().toUpperCase();
  return difficultyLabels[key] ?? code;
}

String movementPatternLabel(String? code) {
  if (code == null || code.trim().isEmpty) return '';
  final key = code.trim().toUpperCase();
  return movementPatternLabels[key] ?? code;
}

class Exercise {
  final int id;
  final String name;
  final String muscleGroup;
  final String category;
  final String? description;
  final String? imageUrl;
  final String? equipment;
  final String? difficulty;
  final String? movementPattern;
  final int? defaultRestSeconds;
  final bool isDefault;
  final bool isFavorite;
  final bool archived;

  Exercise({
    required this.id,
    required this.name,
    required this.muscleGroup,
    required this.category,
    this.description,
    this.imageUrl,
    this.equipment,
    this.difficulty,
    this.movementPattern,
    this.defaultRestSeconds,
    this.isDefault = true,
    this.isFavorite = false,
    this.archived = false,
  });

  bool get isCustom => !isDefault;

  Exercise copyWith({
    int? id,
    String? name,
    String? muscleGroup,
    String? category,
    String? description,
    String? imageUrl,
    String? equipment,
    String? difficulty,
    String? movementPattern,
    int? defaultRestSeconds,
    bool? isDefault,
    bool? isFavorite,
    bool? archived,
  }) =>
      Exercise(
        id: id ?? this.id,
        name: name ?? this.name,
        muscleGroup: muscleGroup ?? this.muscleGroup,
        category: category ?? this.category,
        description: description ?? this.description,
        imageUrl: imageUrl ?? this.imageUrl,
        equipment: equipment ?? this.equipment,
        difficulty: difficulty ?? this.difficulty,
        movementPattern: movementPattern ?? this.movementPattern,
        defaultRestSeconds: defaultRestSeconds ?? this.defaultRestSeconds,
        isDefault: isDefault ?? this.isDefault,
        isFavorite: isFavorite ?? this.isFavorite,
        archived: archived ?? this.archived,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'muscleGroup': muscleGroup,
        'category': category,
        if (description != null) 'description': description,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (equipment != null) 'equipment': equipment,
        if (difficulty != null) 'difficulty': difficulty,
        if (movementPattern != null) 'movementPattern': movementPattern,
        if (defaultRestSeconds != null) 'defaultRestSeconds': defaultRestSeconds,
        'isDefault': isDefault,
        'isFavorite': isFavorite,
        'archived': archived,
      };

  factory Exercise.fromJson(Map<String, dynamic> json) => Exercise(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: json['name']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        category: json['category']?.toString() ?? '',
        description: json['description']?.toString(),
        imageUrl: json['imageUrl']?.toString(),
        equipment: json['equipment']?.toString(),
        difficulty: json['difficulty']?.toString(),
        movementPattern: json['movementPattern']?.toString(),
        defaultRestSeconds: (json['defaultRestSeconds'] as num?)?.toInt(),
        isDefault: json['isDefault'] as bool? ?? true,
        isFavorite: json['isFavorite'] as bool? ?? false,
        archived: json['archived'] as bool? ?? false,
      );
}
