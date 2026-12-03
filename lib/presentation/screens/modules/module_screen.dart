import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/connection.dart';
import '../../../data/datasources/database_helper.dart';
import '../../../data/models/item_model.dart';
import '../../../data/models/lesson_model.dart';
import '../../../data/models/lesson_progress_model.dart';
import '../../../data/models/module_model.dart';
import '../../../data/models/question_model.dart';
import '../evaluation/evaluation_screen.dart';
import '../evaluation/memory_game_screen.dart';
import '../../widgets/app_network_image.dart';
import 'lesson_detail_screen.dart';

/// ModuleScreen v35 — lecciones del módulo con progreso por estrellas.
/// - La evaluación se habilita con EvaluationScreen.minItems (3) ítems:
///   M23 Imayna y M24 Vocales ahora tienen evaluación y 3ª estrella.
/// - Módulos de letras (M24 Vocales, M25 Abecedario): no se ofrece
///   "Quechua → Español", que sería trivial ("K" → "Letra K"); el modo
///   mixto ya pregunta las letras con imagen o con la palabra en español.
/// - "1 lección" en singular.
/// - Se quitó _bestEvalScore, que se consultaba pero no se mostraba.
/// - v36: la portada usa AppNetworkImage (caché en el celular + enfoque).
/// - v36: sin internet, "Audio → Español" e "Imagen → Quechua" se apagan y se
///   reactivan solas al reconectarse; "Mixto" avisa que usará solo las
///   imágenes y audios ya descargados.
class ModuleScreen extends StatefulWidget {
  final ModuleModel module;

  const ModuleScreen({super.key, required this.module});

  @override
  State<ModuleScreen> createState() => _ModuleScreenState();
}

class _ModuleScreenState extends State<ModuleScreen> {
  List<LessonModel> _lessons = [];
  List<ItemModel> _allItems = [];
  Map<int, LessonProgressModel?> _lessonProgress = {};
  bool _isLoading = true;

  Color get _moduleColor => AppColors.getModuleColor(widget.module.id ?? 1);

  double get _moduleCompletion {
    if (_lessons.isEmpty) return 0.0;
    final completed = _lessonProgress.values
        .where((p) => p?.isCompleted == true)
        .length;
    return completed / _lessons.length;
  }

  bool get _isModuleCompleted => _moduleCompletion >= 1.0;
  bool get _hasAudio => _allItems.any((i) => i.hasAudio);
  bool get _hasImages => _allItems.any((i) => i.hasImage);

  static const String _needsInternet =
      'Necesita internet. Se activará al reconectarte.';

  // v35: mismo mínimo que EvaluationScreen (3 ítems)
  bool get _canEvaluate => _allItems.length >= EvaluationScreen.minItems;

  // v35: módulos de letras (todos sus ítems son 'rule': M24 y M25)
  bool get _isLetterModule =>
      _allItems.isNotEmpty &&
          _allItems.every((i) => i.itemType == ItemType.rule);

  bool get _hasFillInBlankItems => _allItems.any((i) {
    final w = i.contentQuechua;
    if (w.length < 3 || w.length > 12) return false;
    if (w.contains(' ') || w.contains('-') || w.contains('_')) return false;
    if (!RegExp(r'^[a-zA-ZáéíóúñÑ]+$').hasMatch(w)) return false;
    return w.toLowerCase().contains(RegExp(r'[aeiouáéíóú]'));
  });

  bool get _hasScrambleItems => _allItems.any((i) {
    final w = i.contentQuechua;
    if (w.length < 3 || w.length > 8) return false;
    if (w.contains(' ') || w.contains('-') || w.contains('_')) return false;
    return RegExp(r'^[a-zA-ZáéíóúñÑ]+$').hasMatch(w);
  });

  bool get _hasMemoryItems {
    final usable = _allItems.where((i) => i.itemType != ItemType.rule).toList();
    return usable.where((i) =>
    i.contentQuechua.length <= 14 && i.contentSpanish.length <= 16
    ).length >= 4;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = DatabaseHelper.instance;
    final lessons = await db.getLessonsByModule(widget.module.id!);
    final items = await db.getItemsByModule(widget.module.id!);

    final progressMap = <int, LessonProgressModel?>{};
    for (final l in lessons) {
      progressMap[l.id!] = await db.getLessonProgress(1, l.id!);
    }

    if (mounted) {
      setState(() {
        _lessons = lessons;
        _allItems = items;
        _lessonProgress = progressMap;
        _isLoading = false;
      });
    }
  }

  Future<void> _refresh() async {
    final db = DatabaseHelper.instance;
    final progressMap = <int, LessonProgressModel?>{};
    for (final l in _lessons) {
      progressMap[l.id!] = await db.getLessonProgress(1, l.id!);
    }
    if (mounted) {
      setState(() => _lessonProgress = progressMap);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: _moduleColor,
        foregroundColor: AppColors.textLight,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.module.name,
                style: AppTextStyles.h3.copyWith(color: AppColors.textLight)),
            Text(widget.module.nameQuechua,
                style: AppTextStyles.bodySmall
                    .copyWith(color: AppColors.textLight.withOpacity(0.9))),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _lessons.isEmpty
          ? _buildEmptyState(isDark)
          : Column(
        children: [
          _buildHeader(isDark),
          if (_isModuleCompleted) _buildCompletedBanner(isDark),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              itemCount: _lessons.length,
              itemBuilder: (ctx, i) =>
                  _buildLessonCard(_lessons[i], i, isDark),
            ),
          ),
        ],
      ),
      // v35: solo mostrar botón si el módulo puede evaluarse (≥3 items)
      floatingActionButton:
      _isLoading || !_canEvaluate ? null : _buildEvalButton(context),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  // ─── HEADER CON PROGRESO ───
  Widget _buildHeader(bool isDark) {
    final maxStars = _canEvaluate
        ? _lessons.length * 3
        : _lessons.length * 2;
    final rawStars = _lessonProgress.values
        .fold<int>(0, (sum, p) => sum + (p?.stars ?? 0));
    final totalStars = min(rawStars, maxStars);
    final completed = _lessonProgress.values
        .where((p) => p?.isCompleted == true)
        .length;
    final hasPortada = widget.module.imagePath.isNotEmpty;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _moduleColor,
        boxShadow: [
          BoxShadow(
              color: _moduleColor.withOpacity(0.3),
              blurRadius: 8,
              offset: const Offset(0, 2)),
        ],
      ),
      child: Stack(
        children: [

          // ── Portada de fondo con tinte del módulo ──────────────
          if (hasPortada)
            Positioned.fill(
              child: AppNetworkImage(
                url: widget.module.imagePath,
                // El módulo tiñe la imagen con su color (70% opaco)
                color: _moduleColor.withOpacity(0.70),
                colorBlendMode: BlendMode.srcATop,
              ),
            ),

          // ── Contenido del header ────────────────────────────────
          Padding(
            padding: const EdgeInsets.all(20),
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          AppColors.getModuleIcon(widget.module.icon),
                          color: AppColors.textLight,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _lessons.length == 1
                                  ? '1 lección'
                                  : '${_lessons.length} lecciones',
                              style: AppTextStyles.h3
                                  .copyWith(color: AppColors.textLight),
                            ),
                            Text(
                              completed > 0
                                  ? '$completed/${_lessons.length} completadas'
                                  : 'Toca una lección para comenzar',
                              style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textLight.withOpacity(0.9)),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        children: [
                          const Text('⭐', style: TextStyle(fontSize: 22)),
                          Text(
                            '$totalStars/$maxStars',
                            style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textLight,
                                fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _moduleCompletion,
                      backgroundColor: Colors.white.withOpacity(0.25),
                      valueColor:
                      const AlwaysStoppedAnimation<Color>(Colors.white),
                      minHeight: 8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${(_moduleCompletion * 100).toInt()}% del módulo completado',
                    style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textLight.withOpacity(0.85)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _buildCompletedBanner(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.success.withOpacity(0.15)
            : AppColors.success.withOpacity(0.1),
        border: Border(
            bottom:
            BorderSide(color: AppColors.success.withOpacity(0.3), width: 1)),
      ),
      child: Row(
        children: [
          const Text('🏆', style: TextStyle(fontSize: 22)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '¡Módulo completado! Puedes seguir practicando para mejorar tus estrellas.',
              style: AppTextStyles.bodySmall.copyWith(
                // v31 dark mode fix: texto legible en modo oscuro
                  color: isDark ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  // ─── TARJETA DE LECCIÓN ───
  Widget _buildLessonCard(LessonModel lesson, int index, bool isDark) {
    final progress = _lessonProgress[lesson.id];
    final stars = progress?.stars ?? 0;
    final isCompleted = progress?.isCompleted ?? false;
    final attempts = progress?.attempts ?? 0;

    final isUnlocked = index == 0 ||
        (_lessonProgress[_lessons[index - 1].id]?.isCompleted ?? false);

    // v31: estrellas máximas por lección según si hay evaluación
    final maxStarsPerLesson = _canEvaluate ? 3 : 2;
    final displayStars = min(stars, maxStarsPerLesson);

    return GestureDetector(
      onTap: isUnlocked
          ? () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => LessonDetailScreen(
              lesson: lesson,
              module: widget.module,
            ),
          ),
        );
        _refresh();
      }
          : () => _showLockedSnackBar(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isUnlocked
              ? (isDark ? const Color(0xFF2A2A2A) : Colors.white)
              : (isDark
              ? Colors.white.withOpacity(0.06)  // v31: ligero más visible
              : Colors.grey.shade100),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isCompleted
                ? AppColors.success.withOpacity(0.5)
                : (isUnlocked
                ? _moduleColor.withOpacity(0.2)
                : (isDark
                ? Colors.white.withOpacity(0.1)  // v31: borde visible dark
                : Colors.grey.withOpacity(0.2))),
            width: isCompleted ? 2 : 1,
          ),
          boxShadow: isUnlocked
              ? [
            BoxShadow(
                color: _moduleColor.withOpacity(0.08),
                blurRadius: 6,
                offset: const Offset(0, 2))
          ]
              : null,
        ),
        child: Row(
          children: [
            // Ícono de estado
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: isCompleted
                    ? AppColors.success.withOpacity(0.15)
                    : (isUnlocked
                    ? _moduleColor.withOpacity(0.1)
                    : (isDark
                    ? Colors.white.withOpacity(0.08) // v31: visible en dark
                    : Colors.grey.withOpacity(0.1))),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: isUnlocked
                    ? (isCompleted
                    ? const Icon(Icons.check_circle,
                    color: AppColors.success, size: 26)
                    : Text('${index + 1}',
                    style: AppTextStyles.h3
                        .copyWith(color: _moduleColor)))
                    : Icon(Icons.lock_outline,
                    // v31: candado visible en dark mode
                    color: isDark
                        ? Colors.white38
                        : Colors.grey.shade400,
                    size: 22),
              ),
            ),
            const SizedBox(width: 14),

            // Título + tipo + estrellas
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lesson.title,
                    style: AppTextStyles.bodyLarge.copyWith(
                      fontWeight: FontWeight.w600,
                      // v31 dark mode fix: texto principal siempre legible
                      color: isUnlocked
                          ? (isDark ? Colors.white : AppColors.textPrimary)
                          : (isDark ? Colors.white38 : Colors.grey.shade500),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    lesson.titleQuechua,
                    style: AppTextStyles.bodySmall.copyWith(
                        color: isUnlocked
                            ? _moduleColor
                            : (isDark
                            ? Colors.white24  // v31: visible en dark
                            : Colors.grey.shade400),
                        fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: isUnlocked
                              ? _moduleColor.withOpacity(0.1)
                              : (isDark
                              ? Colors.white.withOpacity(0.06)
                              : Colors.grey.withOpacity(0.1)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _lessonTypeLabel(lesson.lessonType),
                          style: AppTextStyles.bodySmall.copyWith(
                              color: isUnlocked
                                  ? _moduleColor
                                  : (isDark ? Colors.white30 : Colors.grey),
                              fontSize: 10,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // v31: estrellas capeadas al máximo correcto
                      Text(_starsDisplay(displayStars, maxPerLesson: maxStarsPerLesson),
                          style: const TextStyle(fontSize: 14)),
                      if (attempts > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '$attempts ${attempts == 1 ? 'intento' : 'intentos'}',
                          style: AppTextStyles.bodySmall.copyWith(
                            // v31: texto secundario legible en dark
                              color: isDark
                                  ? Colors.white54
                                  : AppColors.textSecondary,
                              fontSize: 10),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

            // XP reward
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '+${lesson.xpReward} XP',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: isCompleted
                        ? AppColors.success
                        : (isDark
                        ? Colors.white54  // v31: visible en dark
                        : AppColors.textSecondary),
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 4),
                Icon(
                  isUnlocked
                      ? Icons.arrow_forward_ios
                      : Icons.lock_outline,
                  size: 14,
                  // v31: iconos visibles en dark mode
                  color: isDark ? Colors.white38 : AppColors.textSecondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─── BOTÓN EVALUACIÓN ───
  Widget _buildEvalButton(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      width: double.infinity,
      height: 64,
      decoration: BoxDecoration(
        gradient:
        LinearGradient(colors: [_moduleColor, _moduleColor.withOpacity(0.8)]),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: _moduleColor.withOpacity(0.4),
              blurRadius: 12,
              offset: const Offset(0, 4))
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _showEvalDialog(context),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.quiz, color: AppColors.textLight, size: 28),
                const SizedBox(width: 16),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('¿Listo para practicar?',
                        style: AppTextStyles.bodyLarge.copyWith(
                            color: AppColors.textLight,
                            fontWeight: FontWeight.w600)),
                    Text('Evaluaciones y juegos',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textLight.withOpacity(0.9))),
                  ],
                ),
                const Spacer(),
                const Icon(Icons.arrow_forward,
                    color: AppColors.textLight, size: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showEvalDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Connection.refresh(); // el menú se actualiza solo con el resultado
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        // v36: sin internet, las opciones con audio o imágenes se apagan y se
        // reactivan solas al reconectarse (Connection.online).
        return ValueListenableBuilder<bool>(
          valueListenable: Connection.online,
          builder: (_, online, __) => SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  24, 20, 24, MediaQuery.of(ctx).padding.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(
                          color: isDark ? Colors.white24 : Colors.grey[300],
                          borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(children: [
                    Icon(Icons.quiz, size: 18, color: _moduleColor),
                    const SizedBox(width: 8),
                    Text('Evaluaciones',
                        style: AppTextStyles.h3.copyWith(
                          // v31: título legible en dark
                            color: isDark ? Colors.white : null)),
                  ]),
                  const SizedBox(height: 4),
                  Text('Elige cómo quieres practicar',
                      style: AppTextStyles.bodySmall.copyWith(
                        // v31: subtítulo legible en dark
                          color: isDark ? Colors.white60 : AppColors.textSecondary)),
                  const SizedBox(height: 16),
                  _evalOption(ctx, Icons.shuffle, 'Mixto',
                      online || !(_hasAudio || _hasImages)
                          ? 'Combina todos los tipos de pregunta'
                          : 'Sin internet: solo imágenes y audios ya descargados',
                      isDark, null),
                  // v35: en módulos de letras este modo sería trivial
                  if (!_isLetterModule) ...[
                    const SizedBox(height: 10),
                    _evalOption(ctx, Icons.translate, 'Quechua → Español',
                        'Lee en quechua, elige el significado', isDark,
                        QuestionType.quechuaToSpanish),
                  ],
                  const SizedBox(height: 10),
                  _evalOption(ctx, Icons.swap_horiz, 'Español → Quechua',
                      'Lee en español, elige la palabra quechua', isDark,
                      QuestionType.spanishToQuechua),
                  if (_hasAudio) ...[
                    const SizedBox(height: 10),
                    _evalOption(ctx, Icons.volume_up_rounded, 'Audio → Español',
                        online
                            ? 'Escucha la pronunciación, elige el significado'
                            : _needsInternet,
                        isDark, QuestionType.audioToSpanish,
                        enabled: online),
                  ],
                  if (_hasImages) ...[
                    const SizedBox(height: 10),
                    _evalOption(ctx, Icons.image, 'Imagen → Quechua',
                        online
                            ? 'Mira la imagen, elige la palabra en quechua'
                            : _needsInternet,
                        isDark, QuestionType.imageToQuechua,
                        enabled: online),
                  ],
                  if (_hasFillInBlankItems) ...[
                    const SizedBox(height: 10),
                    _evalOption(ctx, Icons.keyboard, 'Escribir Palabra',
                        'Escribe la palabra quechua con tu teclado', isDark,
                        QuestionType.fillInBlank),
                  ],
                  if (_hasScrambleItems) ...[
                    const SizedBox(height: 10),
                    _evalOption(ctx, Icons.sort_by_alpha, 'Ordenar Letras',
                        'Ordena las letras desordenadas', isDark,
                        QuestionType.scramble),
                  ],
                  if (_hasMemoryItems) ...[
                    const SizedBox(height: 20),
                    Divider(color: isDark ? Colors.white12 : Colors.grey[300]),
                    const SizedBox(height: 16),
                    Row(children: [
                      Icon(Icons.videogame_asset, size: 18, color: _moduleColor),
                      const SizedBox(width: 8),
                      Text('Juegos',
                          style: AppTextStyles.h3.copyWith(
                              color: isDark ? Colors.white : null)),
                    ]),
                    const SizedBox(height: 16),
                    _evalOption(ctx, Icons.grid_view_rounded, 'Juego de Memoria',
                        'Encuentra los pares Quechua ↔ Español', isDark, null,
                        isGame: true),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openEval(BuildContext ctx, QuestionType? type, {required bool isGame}) {
    Navigator.pop(ctx);
    final Widget screen = isGame
        ? MemoryGameScreen(module: widget.module)
        : EvaluationScreen(module: widget.module, filterType: type);
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen))
        .then((_) => _refresh());
  }

  /// Opción del menú de evaluaciones. Con [enabled] en false se ve atenuada,
  /// no responde al toque y muestra el ícono de sin internet.
  Widget _evalOption(BuildContext ctx, IconData icon, String label,
      String subtitle, bool isDark, QuestionType? type,
      {bool isGame = false, bool enabled = true}) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        onTap: enabled ? () => _openEval(ctx, type, isGame: isGame) : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.06)   // v31: fondo legible dark
                : _moduleColor.withOpacity(0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: isDark
                    ? Colors.white.withOpacity(0.12) // v31: borde visible dark
                    : _moduleColor.withOpacity(0.2)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: _moduleColor.withOpacity(isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: _moduleColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: AppTextStyles.bodyLarge.copyWith(
                            fontWeight: FontWeight.w600,
                            // v31: etiqueta siempre visible
                            color: isDark ? Colors.white : AppColors.textPrimary)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: AppTextStyles.bodySmall.copyWith(
                          // v31: subtítulo legible en dark
                            color: isDark ? Colors.white54 : AppColors.textSecondary)),
                  ],
                ),
              ),
              Icon(enabled ? Icons.arrow_forward_ios : Icons.wifi_off_rounded,
                  size: 16,
                  color: isDark ? Colors.white38 : AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline,
              size: 64,
              color: isDark ? Colors.white38 : AppColors.textSecondary),
          const SizedBox(height: 16),
          Text('No hay lecciones disponibles',
              style: AppTextStyles.h3
                  .copyWith(color: isDark ? Colors.white : null)),
          const SizedBox(height: 8),
          Text('Este módulo está vacío',
              style: AppTextStyles.bodyMedium.copyWith(
                  color: isDark ? Colors.white54 : AppColors.textSecondary)),
        ],
      ),
    );
  }

  void _showLockedSnackBar() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Completa la lección anterior para desbloquear esta'),
        backgroundColor: const Color(0xFF616161),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _lessonTypeLabel(String type) {
    switch (type) {
      case 'grammar':      return 'Gramática';
      case 'numbers':      return 'Números';
      case 'conversation': return 'Conversación';
      case 'suffix':       return 'Sufijos';
      default:             return 'Vocabulario';
    }
  }

  // v31: acepta maxPerLesson para mostrar el número correcto de estrellas vacías
  String _starsDisplay(int stars, {int maxPerLesson = 3}) {
    final filled = stars.clamp(0, maxPerLesson);
    return '⭐' * filled + '☆' * (maxPerLesson - filled);
  }
}
