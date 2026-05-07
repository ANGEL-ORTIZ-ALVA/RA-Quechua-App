/// Modelo de Lección
/// Cada módulo contiene múltiples lecciones progresivas.
/// Una lección es la unidad mínima de aprendizaje (tipo Duolingo).
class LessonModel {
  final int? id;
  final int moduleId;
  final String title;         // Ej: "Pronombres singulares"
  final String titleQuechua;  // Ej: "Huk runakuna"
  final String theory;        // Explicación breve (1-3 párrafos)
  final String lessonType;    // 'vocabulary' | 'grammar' | 'suffix' | 'numbers' | 'conversation'
  final int orderIndex;
  final int xpReward;         // XP al completar (gamificación)

  LessonModel({
    this.id,
    required this.moduleId,
    required this.title,
    required this.titleQuechua,
    required this.theory,
    required this.lessonType,
    required this.orderIndex,
    this.xpReward = 10,
  });

  factory LessonModel.fromMap(Map<String, dynamic> map) {
    return LessonModel(
      id: map['id'] as int?,
      moduleId: map['module_id'] as int,
      title: map['title'] as String,
      titleQuechua: map['title_quechua'] as String,
      theory: map['theory'] as String,
      lessonType: map['lesson_type'] as String,
      orderIndex: map['order_index'] as int,
      xpReward: map['xp_reward'] as int? ?? 10,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'module_id': moduleId,
      'title': title,
      'title_quechua': titleQuechua,
      'theory': theory,
      'lesson_type': lessonType,
      'order_index': orderIndex,
      'xp_reward': xpReward,
    };
  }

  @override
  String toString() => 'LessonModel{id: $id, title: $title, type: $lessonType}';
}