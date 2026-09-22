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
    id: json['id'], name: json['name'],
    muscleGroup: json['muscleGroup'], category: json['category'],
    description: json['description'], imageUrl: json['imageUrl'],
    isDefault: json['isDefault'] ?? true,
  );
}
