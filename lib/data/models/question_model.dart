import 'item_model.dart';

/// Tipos de pregunta en la evaluación
enum QuestionType {
  quechuaToSpanish, // Muestra palabra quechua → elige español
  spanishToQuechua, // Muestra palabra español → elige quechua
  audioToSpanish,   // Reproduce audio → elige español
  imageToQuechua,   // Muestra imagen → elige quechua
  fillInBlank,      // Escribe la palabra quechua
  scramble,         // Ordena las letras desordenadas
}

/// v24: QuestionModel usa ItemModel (reemplaza WordModel).
/// Los campos de acceso siguen siendo compatibles con la UI existente.
class QuestionModel {
  /// Item correcto — antes era WordModel, ahora es ItemModel.
  /// Alias: correctWord mantenido para compatibilidad con ResultsScreen.
  final ItemModel correctWord;

  final List<String> options;
  final QuestionType type;

  /// Respuesta seleccionada por el usuario.
  /// - multiple choice: una opción del listado
  /// - fillInBlank: texto escrito
  /// - scramble: letras construidas
  String? selectedAnswer;

  QuestionModel({
    required this.correctWord,
    required this.options,
    this.type = QuestionType.quechuaToSpanish,
  });

  bool get isAnswered {
    if (selectedAnswer == null || selectedAnswer!.isEmpty) return false;
    if (type == QuestionType.fillInBlank) {
      return selectedAnswer!.trim().length >= 2;
    }
    if (type == QuestionType.scramble) {
      return selectedAnswer!.length == correctWord.contentQuechua.length;
    }
    return true;
  }

  /// Respuesta canónica correcta para comparación y display.
  String get correctAnswer {
    switch (type) {
      case QuestionType.spanishToQuechua:
      case QuestionType.imageToQuechua:
      case QuestionType.fillInBlank:
      case QuestionType.scramble:
        return correctWord.contentQuechua;
      case QuestionType.quechuaToSpanish:
      case QuestionType.audioToSpanish:
        return correctWord.contentSpanish;
    }
  }

  bool get isCorrect {
    if (selectedAnswer == null || selectedAnswer!.isEmpty) return false;
    if (type == QuestionType.fillInBlank) {
      return selectedAnswer!.trim().toLowerCase() ==
          correctWord.contentQuechua.toLowerCase();
    }
    if (type == QuestionType.scramble) {
      return selectedAnswer!.toLowerCase() ==
          correctWord.contentQuechua.toLowerCase();
    }
    return selectedAnswer == correctAnswer;
  }

  String get typeLabel {
    switch (type) {
      case QuestionType.quechuaToSpanish:  return '¿Qué significa en español?';
      case QuestionType.spanishToQuechua:  return '¿Cómo se dice en quechua?';
      case QuestionType.audioToSpanish:    return 'Escucha y selecciona';
      case QuestionType.imageToQuechua:    return '¿Cómo se llama en quechua?';
      case QuestionType.fillInBlank:       return 'Escribe la palabra en quechua';
      case QuestionType.scramble:          return 'Ordena las letras correctamente';
    }
  }
}