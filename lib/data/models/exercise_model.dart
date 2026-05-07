import 'dart:convert';

/// Tipo de ejercicio dentro de una lección
enum ExerciseType {
  multipleChoice,   // Selección múltiple (Q→E, E→Q)
  audioSelect,      // Escucha y selecciona
  imageSelect,      // Imagen → Quechua
  fillBlank,        // Escribe la palabra
  scramble,         // Ordena las letras
  translate,        // Traduce la oración completa
  matchPairs,       // Une pares (memoria)
  suffixBuilder,    // Construye la palabra con sufijos
  trueOrFalse,      // ¿Correcto o incorrecto?
}

class ExerciseModel {
  final int? id;
  final int lessonId;
  final ExerciseType exerciseType;

  // Contenido del ejercicio
  final String question;          // Texto de la pregunta
  final String correctAnswer;     // Respuesta correcta
  final List<String> options;     // Opciones (para selección múltiple)
  final String? hint;             // Pista (opcional)
  final String? audioUrl;         // Audio de la pregunta (para audioSelect)
  final String? imageUrl;         // Imagen (para imageSelect)

  // Referencia al item que originó este ejercicio
  final int? itemId;

  final int orderIndex;
  final int xpReward;             // XP por responder correctamente

  ExerciseModel({
    this.id,
    required this.lessonId,
    required this.exerciseType,
    required this.question,
    required this.correctAnswer,
    this.options = const [],
    this.hint,
    this.audioUrl,
    this.imageUrl,
    this.itemId,
    this.orderIndex = 0,
    this.xpReward = 5,
  });

  factory ExerciseModel.fromMap(Map<String, dynamic> map) {
    List<String> parsedOptions = [];
    if (map['options_json'] != null) {
      try {
        parsedOptions = List<String>.from(json.decode(map['options_json'] as String));
      } catch (_) {
        parsedOptions = [];
      }
    }

    return ExerciseModel(
      id: map['id'] as int?,
      lessonId: map['lesson_id'] as int,
      exerciseType: ExerciseType.values.firstWhere(
            (e) => e.name == (map['exercise_type'] as String),
        orElse: () => ExerciseType.multipleChoice,
      ),
      question: map['question'] as String,
      correctAnswer: map['correct_answer'] as String,
      options: parsedOptions,
      hint: map['hint'] as String?,
      audioUrl: map['audio_url'] as String?,
      imageUrl: map['image_url'] as String?,
      itemId: map['item_id'] as int?,
      orderIndex: map['order_index'] as int? ?? 0,
      xpReward: map['xp_reward'] as int? ?? 5,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'lesson_id': lessonId,
      'exercise_type': exerciseType.name,
      'question': question,
      'correct_answer': correctAnswer,
      'options_json': json.encode(options),
      'hint': hint,
      'audio_url': audioUrl,
      'image_url': imageUrl,
      'item_id': itemId,
      'order_index': orderIndex,
      'xp_reward': xpReward,
    };
  }

  bool get isAudioExercise => exerciseType == ExerciseType.audioSelect;
  bool get isImageExercise => exerciseType == ExerciseType.imageSelect;
  bool get isWritingExercise =>
      exerciseType == ExerciseType.fillBlank ||
          exerciseType == ExerciseType.scramble ||
          exerciseType == ExerciseType.translate;

  @override
  String toString() => 'ExerciseModel{id: $id, type: ${exerciseType.name}, question: $question}';
}