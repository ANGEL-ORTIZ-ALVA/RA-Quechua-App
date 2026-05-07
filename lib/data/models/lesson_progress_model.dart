/// Progreso del usuario en una lección específica.
/// Sistema de estrellas 1-3 según el score:
///   ⭐⭐⭐ = 90-100% (Excelente)
///   ⭐⭐   = 70-89%  (Bueno)
///   ⭐     = 50-69%  (Regular)
///   Sin estrella = < 50% (Intentar de nuevo)
class LessonProgressModel {
  final int? id;
  final int userId;
  final int lessonId;
  final bool isCompleted;
  final double bestScore;
  final int attempts;
  final int stars;       // 0-3
  final int xpEarned;
  final String? lastAttempt;

  LessonProgressModel({
    this.id,
    required this.userId,
    required this.lessonId,
    this.isCompleted = false,
    this.bestScore = 0.0,
    this.attempts = 0,
    this.stars = 0,
    this.xpEarned = 0,
    this.lastAttempt,
  });

  /// Calcula estrellas según el score (0-100).
  static int calculateStars(double score) {
    if (score >= 90) return 3;
    if (score >= 70) return 2;
    if (score >= 50) return 1;
    return 0;
  }

  /// String visual de estrellas para mostrar en UI.
  String get starsDisplay {
    return '⭐' * stars + '☆' * (3 - stars);
  }

  factory LessonProgressModel.fromMap(Map<String, dynamic> map) {
    return LessonProgressModel(
      id: map['id'] as int?,
      userId: map['user_id'] as int,
      lessonId: map['lesson_id'] as int,
      isCompleted: (map['is_completed'] as int) == 1,
      bestScore: (map['best_score'] as num).toDouble(),
      attempts: map['attempts'] as int,
      stars: map['stars'] as int? ?? 0,
      xpEarned: map['xp_earned'] as int? ?? 0,
      lastAttempt: map['last_attempt'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'user_id': userId,
      'lesson_id': lessonId,
      'is_completed': isCompleted ? 1 : 0,
      'best_score': bestScore,
      'attempts': attempts,
      'stars': stars,
      'xp_earned': xpEarned,
      'last_attempt': lastAttempt,
    };
  }

  LessonProgressModel copyWith({
    bool? isCompleted,
    double? bestScore,
    int? attempts,
    int? stars,
    int? xpEarned,
    String? lastAttempt,
  }) {
    return LessonProgressModel(
      id: id,
      userId: userId,
      lessonId: lessonId,
      isCompleted: isCompleted ?? this.isCompleted,
      bestScore: bestScore ?? this.bestScore,
      attempts: attempts ?? this.attempts,
      stars: stars ?? this.stars,
      xpEarned: xpEarned ?? this.xpEarned,
      lastAttempt: lastAttempt ?? this.lastAttempt,
    );
  }

  @override
  String toString() =>
      'LessonProgressModel{lessonId: $lessonId, completed: $isCompleted, '
          'score: $bestScore, stars: $stars, xp: $xpEarned}';
}