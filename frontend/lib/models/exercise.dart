class Exercise {
  final int id;
  final String name;
  final String muscleGroup;
  final String category;
  final String? description;
  final String? imageUrl;
  final bool isDefault;

  Exercise({
    required this.id, required this.name, required this.muscleGroup,
    required this.category, this.description, this.imageUrl, this.isDefault = true,
  });

  factory Exercise.fromJson(Map<String, dynamic> json) => Exercise(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: json['name']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        category: json['category']?.toString() ?? '',
        description: json['description']?.toString(),
        imageUrl: json['imageUrl']?.toString(),
        isDefault: json['isDefault'] as bool? ?? true,
      );
}
