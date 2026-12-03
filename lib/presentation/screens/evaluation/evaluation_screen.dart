import 'package:flutter/material.dart';
import 'dart:math';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/connection.dart';
import '../../../core/utils/item_audio.dart';
import '../../../core/utils/media_cache.dart';
import '../../../data/datasources/database_helper.dart';
import '../../../data/models/item_model.dart';
import '../../../data/models/module_model.dart';
import '../../../data/models/question_model.dart';
import '../../../data/models/evaluation_model.dart';
import 'results_screen.dart';
import '../../widgets/app_network_image.dart';

/// EvaluationScreen v35:
/// - Módulos con 3 ítems (M23 Imayna, M24 Vocales): antes la evaluación se
///   cerraba con error ("necesita al menos 4 items"). Ahora se evalúan sus
///   3 ítems y, para mantener 4 opciones por pregunta, los distractores se
///   completan con ítems de otros módulos del mismo bloque (M22 para M23,
///   M25 para M24). Las preguntas son siempre sobre ítems del propio módulo.
///   Se descartan los ítems del bloque que también serían respuesta
///   correcta (misma letra o mismo significado, p. ej. Imayna? "¿Cómo?"
///   frente a Imaynata? "¿Cómo? (modo)").
/// - EvaluationScreen.minItems (3) es el mínimo compartido con ModuleScreen
///   y LessonDetailScreen.
/// - v36: imagen de 220 de alto (antes 180) con AppNetworkImage (caché +
///   enfoque); el audio usa ItemAudio (un toque a la vez mientras carga y un
///   solo aviso si no hay internet).
/// - v36: sin internet usa solo las imágenes y audios ya descargados; las
///   demás preguntas pasan a texto (Connection + MediaCache.isSaved).
/// - Opciones sin textos repetidos.
/// - Ítems tipo 'rule' (letras de M24/M25): ya no se usa Quechua→Español
///   (ni en modo mixto ni en el respaldo sin conexión), que era trivial (la
///   respuesta "Letra H" contiene la misma letra que se pregunta). Se usa
///   Imagen→Quechua o Español→Quechua.
/// - Letras en Español→Quechua: antes se mostraba la pronunciación ("U",
///   "k — como C en casa") y el ejemplo en quechua, que revelaban la letra.
///   Ahora se muestra solo la palabra de ejemplo en español ("Montaña") y se
///   pregunta con qué letra empieza en quechua (Urqu → U).
///
/// v27:
/// - Distractores inteligentes: sufijos vs sufijos, verbos vs verbos
/// - Conecta evaluación con estrellas (≥70% → 3ra estrella en lecciones)
/// - Badge de dificultad con "Modo:" para no confundir con nivel del módulo
class EvaluationScreen extends StatefulWidget {
  final ModuleModel module;
  final QuestionType? filterType;

  /// v35: mínimo de ítems propios para evaluar un módulo (M23 y M24 tienen 3).
  /// ModuleScreen y LessonDetailScreen usan este mismo valor para decidir si
  /// el módulo tiene evaluación (y por tanto 3ª estrella).
  static const int minItems = 3;

  const EvaluationScreen({
    super.key,
    required this.module,
    this.filterType,
  });

  @override
  State<EvaluationScreen> createState() => _EvaluationScreenState();
}

class _EvaluationScreenState extends State<EvaluationScreen> {
  List<QuestionModel> _questions = [];
  int _currentQuestionIndex = 0;
  bool _isLoading = true;

  final ItemAudio _audio = ItemAudio();

  String _difficulty = 'Qallariq';
  int _optionsCount = 4;
  int _timerSeconds = 0;
  Timer? _questionTimer;
  int _remainingSeconds = 0;

  final TextEditingController _fillController = TextEditingController();
  final FocusNode _fillFocusNode = FocusNode();

  Color get _moduleColor => AppColors.getModuleColor(widget.module.id ?? 1);
  bool get _canGoBack => _timerSeconds <= 0;

  // ================================================================
  // HELPERS
  // ================================================================
  String _buildConsonantHint(String word) {
    final buffer = StringBuffer();
    final lower = word.toLowerCase();
    for (var i = 0; i < word.length; i++) {
      buffer.write('aeiouáéíóú'.contains(lower[i]) ? '_' : word[i]);
    }
    return buffer.toString();
  }

  // v35: las letras (ítems 'rule') tienen palabras de ejemplo
  // (Urqu — Montaña); se usan para preguntar por la letra inicial.
  bool _hasRuleExample(ItemModel item) =>
      item.exampleSpanish != null && item.exampleSpanish!.trim().isNotEmpty;

  bool _isSuitableForFillInBlank(String word) {
    if (word.length < 3 || word.length > 12) return false;
    if (word.contains(' ') || word.contains('-') || word.contains('_')) return false;
    if (!RegExp(r'^[a-zA-ZáéíóúñÑ]+$').hasMatch(word)) return false;
    return word.toLowerCase().contains(RegExp(r'[aeiouáéíóú]'));
  }

  bool _isSuitableForScramble(String word) {
    if (word.length < 3 || word.length > 8) return false;
    if (word.contains(' ') || word.contains('-') || word.contains('_')) return false;
    return RegExp(r'^[a-zA-ZáéíóúñÑ]+$').hasMatch(word);
  }

  List<String> _scrambleChars(String word) {
    final random = Random();
    final chars = word.toLowerCase().split('');
    if (chars.length <= 1) return chars;
    chars.shuffle(random);
    int safety = 0;
    while (chars.join() == word.toLowerCase() && safety < 10) {
      chars.shuffle(random);
      safety++;
    }
    return chars;
  }

  bool _shouldUseTimer(QuestionType type) {
    return type != QuestionType.fillInBlank && type != QuestionType.scramble;
  }

  String _filterLabel() {
    switch (widget.filterType) {
      case QuestionType.quechuaToSpanish: return 'Q → E';
      case QuestionType.spanishToQuechua: return 'E → Q';
      case QuestionType.audioToSpanish:   return 'Audio';
      case QuestionType.imageToQuechua:   return 'Imagen';
      case QuestionType.fillInBlank:      return 'Escribir';
      case QuestionType.scramble:         return 'Ordenar';
      default:                            return 'Mixto';
    }
  }

  // FIX: "Modo:" prefix evita confusión con el nivel del módulo
  String get _difficultyLabel {
    switch (_difficulty) {
      case 'Yachaq':    return 'Modo: Intermedio';
      case "Hamawt'a": return 'Modo: Difícil';
      default:          return 'Modo: Fácil';
    }
  }

  IconData get _difficultyIcon {
    switch (_difficulty) {
      case 'Yachaq':    return Icons.trending_up;
      case "Hamawt'a": return Icons.whatshot;
      default:          return Icons.school;
    }
  }

  Color get _difficultyColor {
    switch (_difficulty) {
      case 'Yachaq':    return AppColors.warning;
      case "Hamawt'a": return AppColors.error;
      default:          return AppColors.success;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadDifficultyAndGenerate();
    _audio.addListener(_onAudioChanged);
  }

  void _onAudioChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _audio.dispose();
    _questionTimer?.cancel();
    _fillController.dispose();
    _fillFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadDifficultyAndGenerate() async {
    final prefs = await SharedPreferences.getInstance();
    final level = prefs.getString('user_level') ?? 'Qallariq';
    setState(() {
      _difficulty = level;
      switch (level) {
        case 'Yachaq':    _optionsCount = 4; _timerSeconds = 15; break;
        case "Hamawt'a": _optionsCount = 5; _timerSeconds = 10; break;
        default:          _optionsCount = 4; _timerSeconds = 0;  break;
      }
    });
    await _generateQuestions();
  }

  void _startTimerIfApplicable() {
    _questionTimer?.cancel();
    if (_timerSeconds <= 0) return;
    final type = _questions[_currentQuestionIndex].type;
    if (!_shouldUseTimer(type)) {
      setState(() => _remainingSeconds = 0);
      return;
    }
    setState(() => _remainingSeconds = _timerSeconds);
    _questionTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() => _remainingSeconds--);
      if (_remainingSeconds <= 0) {
        t.cancel();
        if (!_questions[_currentQuestionIndex].isAnswered) {
          _questions[_currentQuestionIndex].selectedAnswer = '__timeout__';
        }
        if (_currentQuestionIndex < _questions.length - 1) {
          setState(() => _currentQuestionIndex++);
          _startTimerIfApplicable();
        } else {
          _finishEvaluation();
        }
      }
    });
  }

  Future<void> _playAudio(String? url) async {
    if (url == null || url.isEmpty) return;
    final played = await _audio.toggle(url);
    if (!mounted) return;
    if (!played) ItemAudio.showUnavailable(context);
  }

  /// URLs de imágenes y audios de [items] que ya están guardados en el
  /// celular, para armar la evaluación sin internet.
  Future<Set<String>> _savedMedia(List<ItemModel> items) async {
    final urls = <String>{
      for (final i in items) ...[
        if (i.hasImage) i.imagePath!,
        if (i.hasAudio) i.audioPath!,
      ],
    };
    final saved = <String>{};
    for (final url in urls) {
      if (await MediaCache.isSaved(url)) saved.add(url);
    }
    return saved;
  }

  // ================================================================
  // v35: ítems de los otros módulos del mismo bloque (solo se usan como
  // distractores en módulos con menos de 4 ítems).
  // ================================================================
  Future<List<ItemModel>> _getSameBlockItems(int moduleId) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.rawQuery('''
      SELECT i.* FROM items i
      INNER JOIN lessons l ON i.lesson_id = l.id
      INNER JOIN modules m ON l.module_id = m.id
      WHERE m.block = (SELECT block FROM modules WHERE id = ?)
        AND m.id != ?
    ''', [moduleId, moduleId]);
    return rows.map((r) => ItemModel.fromMap(r)).toList();
  }

  // v35: significado sin aclaraciones entre paréntesis
  // ("¿Cómo? (modo)" → "¿cómo?").
  String _baseMeaning(String text) =>
      text.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim().toLowerCase();

  // v35: un ítem del bloque solo sirve como distractor si no podría ser
  // otra respuesta correcta: ni la misma palabra/letra ni el mismo
  // significado. Ej.: para Imaynata? "¿Cómo? (modo)" se descarta
  // Imayna? "¿Cómo?" (M22), que también sería válida.
  bool _isSafeBlockDistractor(ItemModel candidate, ItemModel correct) =>
      candidate.contentQuechua.trim().toLowerCase() !=
          correct.contentQuechua.trim().toLowerCase() &&
          _baseMeaning(candidate.contentSpanish) !=
              _baseMeaning(correct.contentSpanish);

  // ================================================================
  // DISTRACTORES INTELIGENTES — v27
  // Para sufijos/conjugaciones: usar otros sufijos/conjugaciones como opciones
  // Para palabras/frases: usar otras palabras/frases
  // Esto evita que el usuario descarte fácilmente opciones de "categoría diferente"
  // ================================================================
  List<ItemModel> _getSmartDistractors(
      ItemModel correct, List<ItemModel> allItems, int count) {
    final random = Random();
    final otherItems = allItems.where((i) => i.id != correct.id).toList();

    // Para sufijos y conjugaciones: preferir ítems de la misma categoría gramatical
    if (correct.itemType == ItemType.suffix ||
        correct.itemType == ItemType.conjugation) {
      final sameType = otherItems
          .where((i) =>
      i.itemType == ItemType.suffix ||
          i.itemType == ItemType.conjugation)
          .toList()
        ..shuffle(random);

      if (sameType.length >= count) {
        return sameType.take(count).toList();
      }
      // Completar con ítems de otros tipos si no hay suficientes del mismo
      final remaining = otherItems
          .where((i) => !sameType.contains(i))
          .toList()
        ..shuffle(random);
      return [...sameType, ...remaining].take(count).toList();
    }

    // Para números: preferir otros números
    if (correct.itemType == ItemType.number) {
      final sameType = otherItems
          .where((i) => i.itemType == ItemType.number)
          .toList()
        ..shuffle(random);

      if (sameType.length >= count) {
        return sameType.take(count).toList();
      }
      final remaining = otherItems
          .where((i) => !sameType.contains(i))
          .toList()
        ..shuffle(random);
      return [...sameType, ...remaining].take(count).toList();
    }

    // Default: distractores aleatorios
    return (otherItems..shuffle(random)).take(count).toList();
  }

  // ================================================================
  // GENERACIÓN DE PREGUNTAS
  // ================================================================
  Future<void> _generateQuestions() async {
    try {
      final items = await DatabaseHelper.instance.getItemsByModule(widget.module.id!);

      // Si el módulo tiene ítems de tipo 'rule' como vocabulario principal
      // (Abecedario, Vocales), incluirlos todos
      var usableItems = items.where((i) => i.itemType != ItemType.rule).toList();
      if (usableItems.length < 4) usableItems = items.toList();
      if (usableItems.length < EvaluationScreen.minItems) {
        _showError('El módulo necesita al menos ${EvaluationScreen.minItems} items para evaluación');
        return;
      }

      // v35: con menos de 4 ítems propios, los distractores se completan con
      // ítems del mismo bloque para mantener 4 opciones por pregunta.
      final blockPool = usableItems.length < 4
          ? await _getSameBlockItems(widget.module.id!)
          : <ItemModel>[];

      final random = Random();
      final hasFillCandidates     = usableItems.any((i) => _isSuitableForFillInBlank(i.contentQuechua));
      final hasScrambleCandidates = usableItems.any((i) => _isSuitableForScramble(i.contentQuechua));

      // v36: sin internet solo sirven las imágenes y audios que ya están
      // guardados en el celular; las demás preguntas pasan a texto.
      final isOnline = await Connection.refresh();
      final saved = isOnline ? const <String>{} : await _savedMedia(usableItems);
      bool imageOk(ItemModel i) =>
          i.hasImage && (isOnline || saved.contains(i.imagePath));
      bool audioOk(ItemModel i) =>
          i.hasAudio && (isOnline || saved.contains(i.audioPath));

      final effectiveHasAudio  = usableItems.any(audioOk);
      final effectiveHasImages = usableItems.any(imageOk);

      List<QuestionType> availableTypes;

      if (widget.filterType != null) {
        final mediaMissing =
            (widget.filterType == QuestionType.audioToSpanish && !effectiveHasAudio) ||
                (widget.filterType == QuestionType.imageToQuechua && !effectiveHasImages);
        if (!isOnline && mediaMissing) {
          _showInfo('Sin conexión. Se usarán preguntas de texto.');
          availableTypes = [QuestionType.quechuaToSpanish, QuestionType.spanishToQuechua];
        } else if (widget.filterType == QuestionType.fillInBlank && !hasFillCandidates) {
          _showError('Este módulo no tiene items aptos para "Escribir"');
          return;
        } else if (widget.filterType == QuestionType.scramble && !hasScrambleCandidates) {
          _showError('Este módulo no tiene items aptos para "Ordenar"');
          return;
        } else {
          availableTypes = [widget.filterType!];
        }
      } else {
        final someMediaMissing = usableItems.any(
                (i) => (i.hasImage && !imageOk(i)) || (i.hasAudio && !audioOk(i)));
        if (!isOnline && someMediaMissing) {
          _showInfo('Sin internet: se usarán solo las imágenes y audios ya descargados.');
        }
        switch (_difficulty) {
          case "Hamawt'a":
            availableTypes = [
              QuestionType.spanishToQuechua, QuestionType.quechuaToSpanish,
              if (effectiveHasAudio)   QuestionType.audioToSpanish,
              if (effectiveHasImages)  QuestionType.imageToQuechua,
              if (hasFillCandidates)   QuestionType.fillInBlank,
              if (hasFillCandidates)   QuestionType.fillInBlank,
              if (hasScrambleCandidates) QuestionType.scramble,
              if (hasScrambleCandidates) QuestionType.scramble,
            ];
            break;
          case 'Yachaq':
            availableTypes = [
              QuestionType.quechuaToSpanish, QuestionType.spanishToQuechua,
              if (effectiveHasAudio)    QuestionType.audioToSpanish,
              if (effectiveHasImages)   QuestionType.imageToQuechua,
              if (hasFillCandidates)    QuestionType.fillInBlank,
              if (hasScrambleCandidates) QuestionType.scramble,
            ];
            break;
          default:
            availableTypes = [
              QuestionType.quechuaToSpanish, QuestionType.quechuaToSpanish,
              QuestionType.spanishToQuechua,
              if (effectiveHasAudio)   QuestionType.audioToSpanish,
              if (effectiveHasImages)  QuestionType.imageToQuechua,
            ];
        }
      }

      if (availableTypes.isEmpty) availableTypes = [QuestionType.quechuaToSpanish];

      List<ItemModel> candidateItems;
      if (widget.filterType == QuestionType.fillInBlank) {
        candidateItems = usableItems.where((i) => _isSuitableForFillInBlank(i.contentQuechua)).toList();
      } else if (widget.filterType == QuestionType.scramble) {
        candidateItems = usableItems.where((i) => _isSuitableForScramble(i.contentQuechua)).toList();
      } else {
        candidateItems = List.from(usableItems);
      }

      if (candidateItems.length < 4) candidateItems = List.from(usableItems);

      candidateItems.shuffle(random);
      final questionCount = min(5, candidateItems.length);
      final selected = candidateItems.take(questionCount).toList();

      final questions = <QuestionModel>[];

      for (final correct in selected) {
        var type = availableTypes[random.nextInt(availableTypes.length)];

        if (type == QuestionType.imageToQuechua && !imageOk(correct)) {
          type = QuestionType.spanishToQuechua;
        }
        if (type == QuestionType.audioToSpanish && !audioOk(correct)) {
          type = QuestionType.quechuaToSpanish;
        }
        if (type == QuestionType.fillInBlank && !_isSuitableForFillInBlank(correct.contentQuechua)) {
          type = QuestionType.spanishToQuechua;
        }
        if (type == QuestionType.scramble && !_isSuitableForScramble(correct.contentQuechua)) {
          type = QuestionType.spanishToQuechua;
        }

        // v35: letras (ítems 'rule') — se evita Quechua→Español, porque la
        // opción correcta ("Letra H") repite la letra preguntada. Va después
        // de los reemplazos de arriba para cubrir también el modo sin
        // conexión (Imagen/Audio → texto). Solo se respeta si el usuario
        // eligió ese modo a propósito (ModuleScreen ya no lo ofrece en
        // módulos de letras).
        if (type == QuestionType.quechuaToSpanish &&
            correct.itemType == ItemType.rule &&
            widget.filterType != QuestionType.quechuaToSpanish) {
          type = imageOk(correct)
              ? QuestionType.imageToQuechua
              : QuestionType.spanishToQuechua;
        }

        List<String> options;
        if (type == QuestionType.fillInBlank) {
          options = [];
        } else if (type == QuestionType.scramble) {
          options = _scrambleChars(correct.contentQuechua);
        } else {
          // FIX v27: distractores inteligentes según tipo de ítem.
          // v35: primero los del propio módulo y después los del bloque
          // (solo si el módulo tiene menos de 4 ítems), sin textos repetidos
          // y sin ítems del bloque que también serían respuesta correcta.
          final useQuechua = type == QuestionType.spanishToQuechua ||
              type == QuestionType.imageToQuechua;
          String textOf(ItemModel i) =>
              useQuechua ? i.contentQuechua : i.contentSpanish;

          final safeBlockPool = blockPool
              .where((i) => _isSafeBlockDistractor(i, correct))
              .toList()
            ..shuffle(random);
          final ranked = [
            ..._getSmartDistractors(correct, usableItems, usableItems.length),
            ...safeBlockPool,
          ];
          final correctText = textOf(correct);
          final seen = <String>{correctText.toLowerCase()};
          final distractorTexts = <String>[];
          for (final item in ranked) {
            if (distractorTexts.length >= _optionsCount - 1) break;
            final text = textOf(item);
            if (seen.add(text.toLowerCase())) distractorTexts.add(text);
          }
          options = [correctText, ...distractorTexts]..shuffle(random);
        }

        questions.add(QuestionModel(
          correctWord: correct,
          options: options,
          type: type,
        ));
      }

      setState(() {
        _questions = questions;
        _isLoading = false;
      });

      _syncFillController();
      if (_timerSeconds > 0) _startTimerIfApplicable();

    } catch (e) {
      print('Error generating questions: $e');
      _showError('Error al cargar las preguntas');
    }
  }

  void _syncFillController() {
    if (_questions.isEmpty) return;
    final q = _questions[_currentQuestionIndex];
    if (q.type == QuestionType.fillInBlank) {
      _fillController.text = q.selectedAnswer ?? '';
    }
  }

  void _selectAnswer(String answer) {
    _audio.stop();
    setState(() => _questions[_currentQuestionIndex].selectedAnswer = answer);
  }

  void _appendLetter(String letter) {
    final q = _questions[_currentQuestionIndex];
    final current = q.selectedAnswer ?? '';
    if (current.length >= q.correctAnswer.length) return;
    setState(() => q.selectedAnswer = current + letter.toLowerCase());
  }

  void _removeLastLetter() {
    final q = _questions[_currentQuestionIndex];
    final current = q.selectedAnswer ?? '';
    if (current.isEmpty) return;
    setState(() => q.selectedAnswer = current.substring(0, current.length - 1));
  }

  void _nextQuestion() {
    _audio.stop();
    _fillFocusNode.unfocus();
    if (_currentQuestionIndex < _questions.length - 1) {
      setState(() => _currentQuestionIndex++);
      _syncFillController();
      if (_timerSeconds > 0) _startTimerIfApplicable();
    } else {
      _finishEvaluation();
    }
  }

  void _previousQuestion() {
    if (!_canGoBack) return;
    _audio.stop();
    _fillFocusNode.unfocus();
    if (_currentQuestionIndex > 0) {
      setState(() => _currentQuestionIndex--);
      _syncFillController();
    }
  }

  // ================================================================
  // FINALIZAR EVALUACIÓN — v27: conecta con estrellas
  // ================================================================
  Future<void> _finishEvaluation() async {
    _audio.stop();
    _fillFocusNode.unfocus();
    _questionTimer?.cancel();

    final correct = _questions.where((q) => q.isCorrect).length;
    final total   = _questions.length;
    final pct     = (correct / total) * 100;

    final evaluation = EvaluationModel(
      moduleId: widget.module.id!,
      userId: 1,
      correctAnswers: correct,
      totalQuestions: total,
      percentage: pct,
      completedAt: DateTime.now().toIso8601String(),
    );

    await DatabaseHelper.instance.insertEvaluation(evaluation);

    // FIX v27: Si aprueba con ≥70%, dar 3ra estrella a todas las
    // lecciones completadas de este módulo.
    // La 1ra y 2da estrella se obtienen al ver la lección.
    // La 3ra estrella se gana pasando la evaluación del módulo.
    if (pct >= 70) {
      try {
        final lessons = await DatabaseHelper.instance.getLessonsByModule(widget.module.id!);
        final db = await DatabaseHelper.instance.database;
        for (final lesson in lessons) {
          await db.rawUpdate('''
            UPDATE lesson_progress SET stars = 3
            WHERE user_id = 1 AND lesson_id = ? AND is_completed = 1 AND stars < 3
          ''', [lesson.id]);
        }
      } catch (e) {
        print('Error updating stars: $e');
      }
    }

    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ResultsScreen(
            evaluation: evaluation,
            module: widget.module,
            questions: _questions,
            filterType: widget.filterType,
          ),
        ),
      );
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: AppColors.error));
    Navigator.pop(context);
  }

  void _showInfo(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: const Color(0xFF616161),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      duration: const Duration(seconds: 3),
    ));
  }

  // ================================================================
  // BUILD
  // ================================================================
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_isLoading) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_questions.isEmpty) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: const Center(child: Text('No hay preguntas disponibles')),
      );
    }

    final q = _questions[_currentQuestionIndex];
    final progress = (_currentQuestionIndex + 1) / _questions.length;
    final showTimer = _timerSeconds > 0 && _shouldUseTimer(q.type);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: _moduleColor,
        foregroundColor: AppColors.textLight,
        title: Text(
          widget.filterType != null
              ? '${widget.module.name}: ${_filterLabel()}'
              : 'Evaluación: ${widget.module.name}',
          style: AppTextStyles.h3.copyWith(color: AppColors.textLight),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            _buildProgressBar(progress),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildDifficultyBadge(showTimer),
                    const SizedBox(height: 12),
                    _buildQuestionDots(),
                    const SizedBox(height: 24),
                    _buildQuestionCard(q, isDark),
                    const SizedBox(height: 24),
                    _buildAnswerUI(q, isDark),
                    const SizedBox(height: 32),
                    _buildNavButtons(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressBar(double progress) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      color: _moduleColor,
      child: Column(children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Pregunta ${_currentQuestionIndex + 1} de ${_questions.length}',
                style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textLight)),
            Text('${(progress * 100).toInt()}%',
                style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textLight, fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            backgroundColor: Colors.white.withOpacity(0.3),
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            minHeight: 8,
          ),
        ),
      ]),
    );
  }

  Widget _buildDifficultyBadge(bool showTimer) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: _difficultyColor.withOpacity(0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _difficultyColor.withOpacity(0.3)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_difficultyIcon, size: 14, color: _difficultyColor),
            const SizedBox(width: 4),
            Text(_difficultyLabel,  // FIX: ahora dice "Modo: Fácil/Intermedio/Difícil"
                style: AppTextStyles.bodySmall.copyWith(
                    color: _difficultyColor, fontWeight: FontWeight.w600, fontSize: 11)),
          ]),
        ),
        if (showTimer && _remainingSeconds > 0) ...[
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: _remainingSeconds <= 5
                  ? AppColors.error.withOpacity(0.15)
                  : AppColors.info.withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: _remainingSeconds <= 5
                      ? AppColors.error.withOpacity(0.4)
                      : AppColors.info.withOpacity(0.3)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.timer, size: 14,
                  color: _remainingSeconds <= 5 ? AppColors.error : AppColors.info),
              const SizedBox(width: 4),
              Text('${_remainingSeconds}s',
                  style: AppTextStyles.bodySmall.copyWith(
                      color: _remainingSeconds <= 5 ? AppColors.error : AppColors.info,
                      fontWeight: FontWeight.bold, fontSize: 12)),
            ]),
          ),
        ],
      ],
    );
  }

  Widget _buildQuestionDots() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_questions.length, (i) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: 12, height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _questions[i].isAnswered
                ? AppColors.success
                : i == _currentQuestionIndex
                ? _moduleColor
                : AppColors.textSecondary.withOpacity(0.3),
          ),
        );
      }),
    );
  }

  Widget _buildQuestionCard(QuestionModel question, bool isDark) {
    return Card(
      elevation: 4,
      color: isDark ? Theme.of(context).cardColor : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [
              _moduleColor.withOpacity(isDark ? 0.2 : 0.1),
              _moduleColor.withOpacity(isDark ? 0.1 : 0.05),
            ],
          ),
        ),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
                color: _moduleColor.withOpacity(0.15),
                borderRadius: BorderRadius.circular(20)),
            child: Text(_typeChip(question.type),
                style: AppTextStyles.bodySmall.copyWith(
                    color: _moduleColor, fontWeight: FontWeight.w600, fontSize: 11)),
          ),
          const SizedBox(height: 16),
          Text(_buildQuestionLabel(question),
              style: AppTextStyles.bodyLarge.copyWith(
                  color: isDark ? Colors.white60 : AppColors.textSecondary),
              textAlign: TextAlign.center),
          const SizedBox(height: 16),
          _buildPrompt(question, isDark),
        ]),
      ),
    );
  }
  String _buildQuestionLabel(QuestionModel q) {
    final item = q.correctWord;
    switch (q.type) {
      case QuestionType.spanishToQuechua:
      case QuestionType.fillInBlank:
        switch (item.itemType) {
          case ItemType.suffix:
            return '¿Cuál es la terminación verbal para "${item.contentSpanish}"?';
          case ItemType.conjugation:
            return '¿Cómo se conjuga "${item.contentSpanish}"?';
          case ItemType.number:
            return '¿Cómo se dice ${item.contentSpanish} en quechua?';
          case ItemType.rule:
          // v35: letra inicial de la palabra de ejemplo en quechua
            if (_hasRuleExample(item)) {
              return item.exampleSpanish!.contains('·')
                  ? '¿Con qué letra empiezan estas palabras en quechua?'
                  : '¿Con qué letra empieza esta palabra en quechua?';
            }
            return '¿A qué letra corresponde esta pronunciación?';
          default:
            return '¿Cómo se dice "${item.contentSpanish}" en quechua?';
        }
      case QuestionType.quechuaToSpanish:
        switch (item.itemType) {
          case ItemType.suffix:
            return '¿Qué persona verbal indica la terminación "${item.contentQuechua}"?';
          case ItemType.number:
            return '¿Qué número es "${item.contentQuechua}" en español?';
          case ItemType.rule:
            return '¿Cómo se pronuncia la letra "${item.contentQuechua}"?';
          default:
            return '¿Qué significa "${item.contentQuechua}"?';
        }
      case QuestionType.audioToSpanish:
        return '¿Qué palabra estás escuchando?';
      case QuestionType.imageToQuechua:
        if (item.itemType == ItemType.rule) {
          return '¿Con qué letra empieza esta palabra en quechua?';
        }
        return '¿Cómo se llama esto en quechua?';
      case QuestionType.scramble:
        return '¿Cómo se escribe en quechua?';
    }
  }

  Widget _buildPrompt(QuestionModel question, bool isDark) {
    final item = question.correctWord;

    if (question.type == QuestionType.imageToQuechua) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 220, width: double.infinity,
          child: AppNetworkImage(
            url: item.imagePath ?? '',
            placeholder: Center(
                child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation(_moduleColor))),
            errorWidget: Center(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.image_not_supported,
                    size: 40, color: _moduleColor.withOpacity(0.3)),
                const SizedBox(height: 8),
                Text('Imagen no disponible',
                    style: AppTextStyles.bodySmall.copyWith(
                        color: isDark ? Colors.white38 : AppColors.textSecondary)),
              ]),
            ),
          ),
        ),
      );
    }

    if (question.type == QuestionType.audioToSpanish) {
      final playing = _audio.isPlaying;
      final loading = _audio.isLoading;
      return Column(children: [
        GestureDetector(
          onTap: () => _playAudio(item.audioPath),
          child: Container(
            width: 100, height: 100,
            decoration: BoxDecoration(
              color: playing ? _moduleColor : _moduleColor.withOpacity(0.15),
              shape: BoxShape.circle,
              boxShadow: playing
                  ? [BoxShadow(color: _moduleColor.withOpacity(0.4), blurRadius: 20, spreadRadius: 2)]
                  : null,
            ),
            child: loading
                ? Padding(
              padding: const EdgeInsets.all(30),
              child: CircularProgressIndicator(
                  strokeWidth: 3,
                  valueColor: AlwaysStoppedAnimation(_moduleColor)),
            )
                : Icon(
              playing ? Icons.stop_rounded : Icons.volume_up_rounded,
              color: playing ? Colors.white : _moduleColor, size: 48,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(loading ? 'Cargando...' : playing ? 'Reproduciendo...' : 'Toca para escuchar',
            style: AppTextStyles.bodySmall.copyWith(
                color: isDark ? Colors.white38 : AppColors.textSecondary)),
      ]);
    }

    if (question.type == QuestionType.fillInBlank ||
        question.type == QuestionType.scramble) {
      return Column(children: [
        Text(item.contentSpanish,
            style: AppTextStyles.h1.copyWith(color: _moduleColor, fontSize: 32),
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text('en Quechua',
            style: AppTextStyles.bodySmall.copyWith(
                color: isDark ? Colors.white54 : AppColors.textSecondary,
                fontStyle: FontStyle.italic)),
        if (item.hasExample) ...[
          const SizedBox(height: 8),
          Text(item.exampleSpanish ?? '',
              style: AppTextStyles.bodySmall.copyWith(
                  color: isDark ? Colors.white38 : AppColors.textSecondary,
                  fontStyle: FontStyle.italic)),
        ],
      ]);
    }

    if (question.type == QuestionType.spanishToQuechua) {
      // v35: letras — solo la palabra de ejemplo en español ("Montaña").
      // La pronunciación y el ejemplo en quechua revelaban la respuesta.
      if (item.itemType == ItemType.rule && _hasRuleExample(item)) {
        return Column(children: [
          Text(item.exampleSpanish!,
              style: AppTextStyles.h1.copyWith(color: _moduleColor, fontSize: 28),
              textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text('en español',
              style: AppTextStyles.bodySmall.copyWith(
                  color: isDark ? Colors.white54 : AppColors.textSecondary,
                  fontStyle: FontStyle.italic)),
        ]);
      }
      // Letras sin ejemplo: mostrar fonética en lugar de "Letra X"
      if (item.itemType == ItemType.rule && item.phonetic.isNotEmpty) {
        return Column(
          children: [
            Text(
              item.phonetic,
              style: AppTextStyles.bodyLarge.copyWith(
                color: _moduleColor,
                fontSize: 18,
                fontStyle: FontStyle.italic,
              ),
              textAlign: TextAlign.center,
            ),
            if (item.hasExample) ...[
              const SizedBox(height: 8),
              Text(
                'Ej: ${item.exampleQuechua} — ${item.exampleSpanish}',
                style: AppTextStyles.bodySmall.copyWith(
                  color: isDark ? Colors.white54 : AppColors.textSecondary,
                  fontStyle: FontStyle.italic,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        );
      }
      // Resto normal (palabras, frases, etc.)
      return Text(item.contentSpanish,
          style: AppTextStyles.h1.copyWith(color: _moduleColor, fontSize: 32),
          textAlign: TextAlign.center);
    }

    // Default: quechuaToSpanish
    return Column(children: [
      Text(item.contentQuechua,
          style: AppTextStyles.h1.copyWith(color: _moduleColor),
          textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(item.phonetic,
          style: AppTextStyles.bodyMedium.copyWith(
              color: isDark ? Colors.white54 : AppColors.textSecondary,
              fontStyle: FontStyle.italic),
          textAlign: TextAlign.center),
      if (item.hasExample) ...[
        const SizedBox(height: 4),
        Text('Ej: ${item.exampleQuechua}',
            style: AppTextStyles.bodySmall.copyWith(
                color: _moduleColor.withOpacity(0.7),
                fontStyle: FontStyle.italic)),
      ],
    ]);
  }

  String _typeChip(QuestionType type) {
    switch (type) {
      case QuestionType.quechuaToSpanish: return 'Quechua → Español';
      case QuestionType.spanishToQuechua: return 'Español → Quechua';
      case QuestionType.audioToSpanish:   return '🔊 Audio → Español';
      case QuestionType.imageToQuechua:   return '🖼️ Imagen → Quechua';
      case QuestionType.fillInBlank:      return '✏️ Escribir palabra';
      case QuestionType.scramble:         return '🔀 Ordenar letras';
    }
  }

  Widget _buildAnswerUI(QuestionModel q, bool isDark) {
    switch (q.type) {
      case QuestionType.fillInBlank: return _buildFillUI(q, isDark);
      case QuestionType.scramble:    return _buildScrambleUI(q, isDark);
      default:                       return _buildOptionsGrid(q, isDark);
    }
  }

  Widget _buildOptionsGrid(QuestionModel q, bool isDark) {
    return Column(
      children: q.options.map((opt) {
        final selected = q.selectedAnswer == opt;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            onTap: () => _selectAnswer(opt),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: selected
                    ? _moduleColor.withOpacity(isDark ? 0.2 : 0.1)
                    : (isDark ? Theme.of(context).cardColor : AppColors.surface),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: selected ? _moduleColor : Colors.transparent, width: 2),
              ),
              child: Row(children: [
                Container(
                  width: 24, height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: selected ? _moduleColor : AppColors.textSecondary, width: 2),
                    color: selected ? _moduleColor : Colors.transparent,
                  ),
                  child: selected
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : null,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(opt,
                      style: AppTextStyles.bodyLarge.copyWith(
                        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                        color: selected
                            ? _moduleColor
                            : (isDark ? Colors.white : AppColors.textPrimary),
                      )),
                ),
              ]),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildFillUI(QuestionModel q, bool isDark) {
    final word = q.correctAnswer;
    final hint = _buildConsonantHint(word);
    final showConsonantHint = _difficulty == 'Qallariq';
    final showLetterCount   = _difficulty != "Hamawt'a";

    return Column(children: [
      if (showConsonantHint) ...[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            color: isDark ? Theme.of(context).cardColor : Colors.grey[100],
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(children: [
            Text('Pista:',
                style: AppTextStyles.bodySmall.copyWith(
                    color: isDark ? Colors.white38 : AppColors.textSecondary, fontSize: 11)),
            const SizedBox(height: 8),
            Text(hint,
                style: AppTextStyles.h1.copyWith(
                    color: isDark ? Colors.white70 : AppColors.textPrimary,
                    fontSize: 28, letterSpacing: 6),
                textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text('${word.length} letras',
                style: AppTextStyles.bodySmall.copyWith(
                    color: isDark ? Colors.white38 : AppColors.textSecondary, fontSize: 11)),
          ]),
        ),
      ] else if (showLetterCount) ...[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? Theme.of(context).cardColor : Colors.grey[100],
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text('La palabra tiene ${word.length} letras',
              style: AppTextStyles.bodyMedium.copyWith(
                  color: isDark ? Colors.white54 : AppColors.textSecondary),
              textAlign: TextAlign.center),
        ),
      ],
      const SizedBox(height: 24),
      TextField(
        controller: _fillController,
        focusNode: _fillFocusNode,
        textCapitalization: TextCapitalization.sentences,
        textAlign: TextAlign.center,
        style: AppTextStyles.h2.copyWith(
            color: isDark ? Colors.white : AppColors.textPrimary,
            fontSize: 24, letterSpacing: 2),
        decoration: InputDecoration(
          hintText: 'Escribe aquí...',
          hintStyle: AppTextStyles.bodyLarge.copyWith(
              color: isDark ? Colors.white24 : Colors.grey[400]),
          filled: true,
          fillColor: isDark ? Colors.white.withOpacity(0.05) : Colors.white,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: _moduleColor.withOpacity(0.3))),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: _moduleColor.withOpacity(0.3))),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: _moduleColor, width: 2)),
          contentPadding:
          const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          suffixIcon: _fillController.text.isNotEmpty
              ? IconButton(
              icon: Icon(Icons.clear, color: AppColors.textSecondary),
              onPressed: () {
                _fillController.clear();
                setState(
                        () => _questions[_currentQuestionIndex].selectedAnswer = '');
              })
              : null,
        ),
        onChanged: (v) {
          setState(() => _questions[_currentQuestionIndex].selectedAnswer = v);
        },
      ),
      const SizedBox(height: 12),
      Text('Tip: el Quechua Chanka solo tiene 3 vocales propias (a, i, u)',
          style: AppTextStyles.bodySmall.copyWith(
              color: isDark ? Colors.white38 : AppColors.textSecondary,
              fontSize: 11, fontStyle: FontStyle.italic),
          textAlign: TextAlign.center),
    ]);
  }

  Widget _buildScrambleUI(QuestionModel q, bool isDark) {
    final original = q.correctAnswer;
    final built = q.selectedAnswer ?? '';
    final usedIndices = <int>{};
    final chips = List<String>.from(q.options);

    for (var i = 0; i < built.length; i++) {
      for (var j = 0; j < chips.length; j++) {
        if (!usedIndices.contains(j) &&
            chips[j].toLowerCase() == built[i].toLowerCase()) {
          usedIndices.add(j);
          break;
        }
      }
    }

    return Column(children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        decoration: BoxDecoration(
          color: isDark ? Theme.of(context).cardColor : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _moduleColor.withOpacity(0.3), width: 2),
        ),
        child: Text(
          built.isEmpty
              ? '_' * original.length
              : built + ('_' * (original.length - built.length)),
          style: AppTextStyles.h1.copyWith(
              color: isDark ? Colors.white : AppColors.textPrimary,
              fontSize: 28, letterSpacing: 4),
          textAlign: TextAlign.center,
        ),
      ),
      const SizedBox(height: 8),
      Text('${built.length}/${original.length} letras',
          style: AppTextStyles.bodySmall.copyWith(
              color: isDark ? Colors.white54 : AppColors.textSecondary)),
      const SizedBox(height: 24),
      Wrap(
        spacing: 10, runSpacing: 10,
        alignment: WrapAlignment.center,
        children: List.generate(chips.length, (idx) {
          final letter = chips[idx];
          final isUsed = usedIndices.contains(idx);
          return InkWell(
            onTap: isUsed ? null : () => _appendLetter(letter),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 50, height: 50,
              decoration: BoxDecoration(
                color: isUsed
                    ? Colors.grey.withOpacity(0.1)
                    : _moduleColor.withOpacity(0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isUsed
                        ? Colors.grey.withOpacity(0.3)
                        : _moduleColor,
                    width: 2),
              ),
              child: Center(
                child: Text(letter.toUpperCase(),
                    style: AppTextStyles.h3.copyWith(
                      color: isUsed ? Colors.grey : _moduleColor,
                      fontWeight: FontWeight.bold,
                      decoration: isUsed ? TextDecoration.lineThrough : null,
                    )),
              ),
            ),
          );
        }),
      ),
      const SizedBox(height: 16),
      TextButton.icon(
        onPressed: built.isNotEmpty ? _removeLastLetter : null,
        icon: const Icon(Icons.backspace_outlined, size: 18),
        label: const Text('Borrar última'),
        style: TextButton.styleFrom(
            foregroundColor: built.isNotEmpty ? AppColors.error : Colors.grey),
      ),
    ]);
  }

  Widget _buildNavButtons() {
    final isLast = _currentQuestionIndex == _questions.length - 1;
    final isFirst = _currentQuestionIndex == 0;
    final canProceed = _questions[_currentQuestionIndex].isAnswered;
    final currentType = _questions[_currentQuestionIndex].type;
    final hasTimer = _timerSeconds > 0 && _shouldUseTimer(currentType);

    return Column(children: [
      if (!canProceed)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.textSecondary.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            hasTimer
                ? 'Completa la respuesta antes de que se agote el tiempo'
                : 'Completa la respuesta para continuar',
            style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ),
      if (canProceed)
        Row(children: [
          if (!isFirst && _canGoBack)
            Expanded(
              child: SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  onPressed: _previousQuestion,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Anterior'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _moduleColor,
                    side: BorderSide(color: _moduleColor),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ),
          if (!isFirst && _canGoBack) const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 56,
              child: ElevatedButton.icon(
                onPressed: isLast ? _finishEvaluation : _nextQuestion,
                icon: Icon(isLast ? Icons.check : Icons.arrow_forward),
                label: Text(isLast ? 'Finalizar' : 'Siguiente',
                    style: AppTextStyles.button),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _moduleColor,
                  foregroundColor: AppColors.textLight,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ),
        ]),
    ]);
  }
}
