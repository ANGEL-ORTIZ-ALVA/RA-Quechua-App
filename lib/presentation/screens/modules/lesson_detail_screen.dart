import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/streak_helper.dart';
import '../../../core/utils/achievements_helper.dart';
import '../../../data/datasources/database_helper.dart';
import '../../../data/models/item_model.dart';
import '../../../data/models/lesson_model.dart';
import '../../../data/models/lesson_progress_model.dart';
import '../../../data/models/module_model.dart';
import '../../../data/models/question_model.dart';
import '../ar_view/ar_view_screen.dart';

/// LessonDetailScreen — flujo de lección estilo Duolingo.
/// Estructura: Teoría → Item 1 → Item 2 → ... → Completado
class LessonDetailScreen extends StatefulWidget {
  final LessonModel lesson;
  final ModuleModel module;

  const LessonDetailScreen({
    super.key,
    required this.lesson,
    required this.module,
  });

  @override
  State<LessonDetailScreen> createState() => _LessonDetailScreenState();
}

class _LessonDetailScreenState extends State<LessonDetailScreen> {
  final PageController _pageController = PageController();
  final AudioPlayer _audioPlayer = AudioPlayer();

  List<ItemModel> _items = [];
  bool _isLoading = true;
  bool _isPlayingAudio = false;
  int _currentPage = 0;

  // v30: total de ítems del módulo para saber si hay evaluación disponible
  int _moduleItemCount = 0;
  bool get _canEvaluate => _moduleItemCount >= 4;

  // Total de páginas = 1 (teoría) + items + 1 (completado)
  int get _totalPages => _items.length + 2;
  bool get _isTheoryPage => _currentPage == 0;
  bool get _isCompletionPage => _currentPage == _totalPages - 1;
  bool get _isLastItemPage => _currentPage == _totalPages - 2;

  Color get _moduleColor => AppColors.getModuleColor(widget.module.id ?? 1);

  @override
  void initState() {
    super.initState();
    _loadItems();
    _setupAudio();
  }

  Future<void> _loadItems() async {
    final db = DatabaseHelper.instance;
    final items = await db.getItemsByLesson(widget.lesson.id!);
    final moduleItems = await db.getItemsByModule(widget.module.id!);

    if (mounted) {
      setState(() {
        _items = items;
        _moduleItemCount = moduleItems.length;
        _isLoading = false;
      });
    }
  }

  void _setupAudio() {
    _audioPlayer.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _isPlayingAudio = s == PlayerState.playing);
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlayingAudio = false);
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  void _nextPage() {
    if (_currentPage < _totalPages - 1) {
      _pageController.nextPage(
          duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  void _previousPage() {
    if (_currentPage > 0) {
      _pageController.previousPage(
          duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  Future<void> _completeLesson() async {
    final score = _canEvaluate ? 80.0 : 100.0;
    await DatabaseHelper.instance.updateLessonProgress(
      userId: 1,
      lessonId: widget.lesson.id!,
      score: score,
      xpEarned: widget.lesson.xpReward,
    );
    final prefs = await SharedPreferences.getInstance();
    final currentXP = prefs.getInt('total_xp') ?? 0;
    await prefs.setInt('total_xp', currentXP + widget.lesson.xpReward);
    await StreakHelper.recordActivity();
    if (mounted) await AchievementsHelper.checkAndNotify(context);
  }

  Future<void> _playAudio(String? url) async {
    if (url == null || url.isEmpty) return;
    try {
      if (_isPlayingAudio) {
        await _audioPlayer.stop();
        return;
      }
      setState(() => _isPlayingAudio = true);
      final file = await DefaultCacheManager()
          .getSingleFile(url)
          .timeout(const Duration(seconds: 10));
      await _audioPlayer.play(DeviceFileSource(file.path));
    } catch (_) {
      if (mounted) setState(() => _isPlayingAudio = false);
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
            Text(widget.lesson.title,
                style: AppTextStyles.h3.copyWith(color: AppColors.textLight)),
            Text(widget.lesson.titleQuechua,
                style: AppTextStyles.bodySmall
                    .copyWith(color: AppColors.textLight.withOpacity(0.85))),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: _buildProgressBar(),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: _buildPageDots(isDark),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              physics: const PageScrollPhysics(),
              onPageChanged: (i) {
                // Detener audio al cambiar de página
                if (_isPlayingAudio) _audioPlayer.stop();
                setState(() => _currentPage = i);
              },
              itemCount: _totalPages,
              itemBuilder: (_, i) {
                if (i == 0) return _buildTheoryPage(isDark);
                if (i == _totalPages - 1) return _buildCompletionPage(isDark);
                return _buildItemPage(_items[i - 1], isDark);
              },
            ),
          ),
          _buildNavButtons(isDark),
        ],
      ),
    );
  }

  // ─── BARRA DE PROGRESO ───
  PreferredSizeWidget _buildProgressBar() {
    return PreferredSize(
      preferredSize: const Size.fromHeight(6),
      child: LinearProgressIndicator(
        value: _totalPages > 1 ? _currentPage / (_totalPages - 1) : 0,
        backgroundColor: Colors.white.withOpacity(0.25),
        valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
        minHeight: 6,
      ),
    );
  }

  Widget _buildPageDots(bool isDark) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_totalPages, (i) {
        final isCurrent = i == _currentPage;
        final isPassed = i < _currentPage;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: isCurrent ? 20 : 8,
          height: 8,
          decoration: BoxDecoration(
            color: isPassed
                ? AppColors.success
                : isCurrent
                ? _moduleColor
                : _moduleColor.withOpacity(0.2),
            borderRadius: BorderRadius.circular(4),
          ),
        );
      }),
    );
  }

  // ─── PÁGINA 0: TEORÍA ───
  // FIX: overflow texto — Card con width: double.infinity + Text con softWrap
  Widget _buildTheoryPage(bool isDark) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        // FIX: padding inferior suficiente para no ocultar el último texto
        // debajo de los botones de navegación (~76dp) + safe area
        24 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: _moduleColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(_lessonTypeLabel(widget.lesson.lessonType),
                style: AppTextStyles.bodySmall.copyWith(
                    color: _moduleColor, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Icon(Icons.bolt, color: AppColors.secondary, size: 18),
            const SizedBox(width: 4),
            Text('+${widget.lesson.xpReward} XP al completar',
                style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.secondary, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 20),
          Card(
            elevation: 3,
            color: isDark ? Theme.of(context).cardColor : null,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            child: Container(
              // FIX: forzar ancho completo para que el texto tenga toda la
              // anchura disponible y no se corte horizontalmente
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    _moduleColor.withOpacity(isDark ? 0.15 : 0.07),
                    _moduleColor.withOpacity(isDark ? 0.07 : 0.03),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.lightbulb_outline, color: _moduleColor, size: 22),
                    const SizedBox(width: 8),
                    Text('Explicación',
                        style: AppTextStyles.h3.copyWith(
                            color: isDark ? Colors.white : null, fontSize: 16)),
                  ]),
                  const SizedBox(height: 14),
                  // FIX: cada línea de teoría con softWrap explícito
                  // y overflow visible para no cortar texto largo
                  ...widget.lesson.theory.split('\n').map((line) {
                    if (line.trim().isEmpty) return const SizedBox(height: 8);
                    if (line.trim().startsWith('•')) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('•',
                                style: AppTextStyles.bodyMedium.copyWith(
                                    color: _moduleColor,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                line.trim().substring(1).trim(),
                                style: AppTextStyles.bodyMedium.copyWith(
                                    color: isDark ? Colors.white70 : null),
                                softWrap: true,
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    // FIX: líneas normales envueltas en SizedBox con ancho
                    // máximo para forzar el wrap horizontal
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        line,
                        style: AppTextStyles.bodyMedium.copyWith(
                            color: isDark ? Colors.white70 : null),
                        softWrap: true,
                        // Sin maxLines → el texto ocupa todas las líneas
                        // necesarias sin truncarse
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            '👇 Desliza para ver los ${_items.length} items de esta lección',
            style: AppTextStyles.bodySmall.copyWith(
                color: isDark ? Colors.white38 : AppColors.textSecondary,
                fontStyle: FontStyle.italic),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // ─── PÁGINAS 1-N: ITEMS ───
  Widget _buildItemPage(ItemModel item, bool isDark) {
    if (item.itemType == ItemType.rule) {
      return _buildRulePage(item, isDark);
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          24, 8, 24, 24 + MediaQuery.of(context).padding.bottom),
      child: Column(
        children: [
          if (item.hasImage)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: 200,
                  width: double.infinity,
                  child: CachedNetworkImage(
                    imageUrl: item.imagePath!,
                    fit: BoxFit.cover,
                    placeholder: (_, __) => Container(
                      color: _moduleColor.withOpacity(0.1),
                      child: Center(
                          child: CircularProgressIndicator(
                              valueColor:
                              AlwaysStoppedAnimation(_moduleColor))),
                    ),
                    errorWidget: (_, __, ___) => Container(
                      height: 80,
                      color: _moduleColor.withOpacity(0.1),
                      child: Icon(Icons.image_outlined,
                          size: 40, color: _moduleColor.withOpacity(0.4)),
                    ),
                  ),
                ),
              ),
            ),

          Card(
            elevation: 4,
            color: isDark ? Theme.of(context).cardColor : null,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                        color: _moduleColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20)),
                    child: Text(_itemTypeLabel(item.itemType),
                        style: AppTextStyles.bodySmall.copyWith(
                            color: _moduleColor,
                            fontWeight: FontWeight.w600,
                            fontSize: 11)),
                  ),
                  const SizedBox(height: 20),
                  Text(item.contentQuechua,
                      style: AppTextStyles.h1
                          .copyWith(color: _moduleColor, fontSize: 34),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(item.phonetic,
                      style: AppTextStyles.bodyMedium.copyWith(
                          color: isDark
                              ? Colors.white54
                              : AppColors.textSecondary,
                          fontStyle: FontStyle.italic),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  Divider(color: isDark ? Colors.white12 : Colors.grey[200]),
                  const SizedBox(height: 16),
                  Text(item.contentSpanish,
                      style: AppTextStyles.h3.copyWith(
                          color: isDark ? Colors.white : null, fontSize: 18),
                      textAlign: TextAlign.center),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed:
                item.hasAudio ? () => _playAudio(item.audioPath) : null,
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                      _isPlayingAudio
                          ? Icons.stop_rounded
                          : Icons.volume_up_rounded,
                      key: ValueKey(_isPlayingAudio)),
                ),
                label: Text(_isPlayingAudio ? 'Detener' : 'Escuchar'),
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                  _isPlayingAudio ? AppColors.error : _moduleColor,
                  foregroundColor: AppColors.textLight,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            if (item.has3dModel) ...[
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    if (_isPlayingAudio) _audioPlayer.stop();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ArViewScreen(
                          itemContentQuechua: item.contentQuechua,
                          itemContentSpanish: item.contentSpanish,
                          phonetic: item.phonetic,
                          model3dPath: item.model3dPath!,
                          moduleColor: _moduleColor,
                          audioPath: item.audioPath,
                          itemId: item.id,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.view_in_ar),
                  label: const Text('Ver en RA'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.textLight,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ]),

          if (item.hasExample) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _moduleColor.withOpacity(isDark ? 0.12 : 0.07),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _moduleColor.withOpacity(0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.chat_bubble_outline,
                        size: 16, color: _moduleColor),
                    const SizedBox(width: 6),
                    Text('Ejemplo',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: _moduleColor, fontWeight: FontWeight.w600)),
                  ]),
                  const SizedBox(height: 8),
                  Text(item.exampleQuechua ?? '',
                      style: AppTextStyles.bodyMedium.copyWith(
                          color: isDark ? Colors.white : null,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(item.exampleSpanish ?? '',
                      style: AppTextStyles.bodySmall.copyWith(
                          color: isDark
                              ? Colors.white54
                              : AppColors.textSecondary,
                          fontStyle: FontStyle.italic)),
                ],
              ),
            ),
          ],

          if (item.note != null && item.note!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.info.withOpacity(isDark ? 0.12 : 0.07),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 16, color: AppColors.info),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(item.note!,
                        style: AppTextStyles.bodySmall.copyWith(
                            color: isDark
                                ? Colors.white60
                                : AppColors.textPrimary)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─── TARJETA PARA item_type = 'rule' ─────────────────────────────
  // FIX: ahora incluye botón de audio cuando item.hasAudio == true.
  // Vocales (A, I, U) y letras del Abecedario deben escucharse.
  Widget _buildRulePage(ItemModel item, bool isDark) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          24, 8, 24, 24 + MediaQuery.of(context).padding.bottom),
      child: Column(
        children: [
          // ── Card "Regla" ──────────────────────────────────────────
          Card(
            elevation: 4,
            color: isDark ? Theme.of(context).cardColor : null,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    _moduleColor.withOpacity(isDark ? 0.2 : 0.08),
                    _moduleColor.withOpacity(isDark ? 0.08 : 0.03),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                        color: _moduleColor.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(20)),
                    child: Text('Regla',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: _moduleColor,
                            fontWeight: FontWeight.w600,
                            fontSize: 11)),
                  ),
                  const SizedBox(height: 20),
                  Text(item.contentQuechua,
                      style: AppTextStyles.h1.copyWith(
                          color: _moduleColor, fontSize: 32),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  if (item.phonetic.isNotEmpty)
                    Text(item.phonetic,
                        style: AppTextStyles.bodyMedium.copyWith(
                            color: isDark
                                ? Colors.white54
                                : AppColors.textSecondary,
                            fontStyle: FontStyle.italic),
                        textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  Divider(color: isDark ? Colors.white12 : Colors.grey[200]),
                  const SizedBox(height: 16),
                  Text(item.contentSpanish,
                      style: AppTextStyles.h3.copyWith(
                          color: isDark ? Colors.white : null, fontSize: 18),
                      textAlign: TextAlign.center),
                ],
              ),
            ),
          ),

          // ── AUDIO — visible si el ítem tiene audioPath ────────────
          // Esto cubre Vocales (A, I, U), letras del Abecedario y
          // cualquier regla gramatical con pronunciación grabada.
          if (item.hasAudio) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _playAudio(item.audioPath),
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    _isPlayingAudio
                        ? Icons.stop_rounded
                        : Icons.volume_up_rounded,
                    key: ValueKey(_isPlayingAudio),
                  ),
                ),
                label: Text(_isPlayingAudio ? 'Detener' : 'Escuchar'),
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                  _isPlayingAudio ? AppColors.error : _moduleColor,
                  foregroundColor: AppColors.textLight,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],

          // ── Imagen representativa (si existe) ─────────────────────
          // Para vocales/abecedario: imagen del ejemplo concreto.
          // Ej. A → foto de "Allqu" (perro), CH → foto de "Chuklla" (choza)
          if (item.hasImage) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 200,
                width: double.infinity,
                child: CachedNetworkImage(
                  imageUrl: item.imagePath!,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => Container(
                    color: _moduleColor.withOpacity(0.1),
                    child: Center(
                        child: CircularProgressIndicator(
                            valueColor:
                            AlwaysStoppedAnimation(_moduleColor))),
                  ),
                  errorWidget: (_, __, ___) => Container(
                    height: 80,
                    color: _moduleColor.withOpacity(0.1),
                    child: Icon(Icons.image_outlined,
                        size: 40, color: _moduleColor.withOpacity(0.4)),
                  ),
                ),
              ),
            ),
          ],

          // ── Ejemplo ───────────────────────────────────────────────
          if (item.hasExample) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _moduleColor.withOpacity(isDark ? 0.12 : 0.07),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _moduleColor.withOpacity(0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.chat_bubble_outline,
                        size: 16, color: _moduleColor),
                    const SizedBox(width: 6),
                    Text('Ejemplo',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: _moduleColor, fontWeight: FontWeight.w600)),
                  ]),
                  const SizedBox(height: 8),
                  Text(item.exampleQuechua ?? '',
                      style: AppTextStyles.bodyMedium.copyWith(
                          color: isDark ? Colors.white : null,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(item.exampleSpanish ?? '',
                      style: AppTextStyles.bodySmall.copyWith(
                          color: isDark
                              ? Colors.white54
                              : AppColors.textSecondary,
                          fontStyle: FontStyle.italic)),
                ],
              ),
            ),
          ],

          // ── Nota informativa ──────────────────────────────────────
          if (item.note != null && item.note!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.info.withOpacity(isDark ? 0.15 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: AppColors.info.withOpacity(isDark ? 0.3 : 0.2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: AppColors.info),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.note!,
                      style: AppTextStyles.bodySmall.copyWith(
                          color: isDark
                              ? Colors.white70
                              : AppColors.textPrimary,
                          height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─── PÁGINA FINAL: COMPLETADO ───
  Widget _buildCompletionPage(bool isDark) {
    final starsText = _canEvaluate ? '⭐⭐☆' : '⭐⭐⭐';
    final starsMessage = _canEvaluate
        ? '2 estrellas · Haz la evaluación para ganar la 3ª'
        : '¡3 estrellas! Has completado este módulo introductorio.';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: AppColors.success.withOpacity(isDark ? 0.2 : 0.1),
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: Text('🎉', style: TextStyle(fontSize: 56)),
              ),
            ),
            const SizedBox(height: 24),
            Text('¡Lección completada!',
                style: AppTextStyles.h2.copyWith(
                    color: isDark ? Colors.white : null),
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(widget.lesson.title,
                style: AppTextStyles.h3.copyWith(
                    color: _moduleColor, fontSize: 18),
                textAlign: TextAlign.center),
            const SizedBox(height: 24),
            Container(
              padding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.secondary.withOpacity(isDark ? 0.2 : 0.1),
                borderRadius: BorderRadius.circular(20),
                border:
                Border.all(color: AppColors.secondary.withOpacity(0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.bolt, color: AppColors.secondary, size: 22),
                  const SizedBox(width: 6),
                  Text('+${widget.lesson.xpReward} XP ganados',
                      style: AppTextStyles.bodyLarge.copyWith(
                          color: AppColors.secondary,
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(starsText, style: const TextStyle(fontSize: 36)),
            const SizedBox(height: 8),
            Text(starsMessage,
                style: AppTextStyles.bodySmall.copyWith(
                    color:
                    isDark ? Colors.white54 : AppColors.textSecondary),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  // ─── BOTONES DE NAVEGACIÓN ───
  Widget _buildNavButtons(bool isDark) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          24, 12, 24, 12 + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.3 : 0.08),
              blurRadius: 8,
              offset: const Offset(0, -2))
        ],
      ),
      child: Row(children: [
        if (!_isTheoryPage) ...[
          SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              onPressed: _previousPage,
              icon: const Icon(Icons.arrow_back, size: 20),
              label: const Text('Atrás'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _moduleColor,
                side: BorderSide(color: _moduleColor),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _isCompletionPage
                  ? () async {
                await _completeLesson();
                if (mounted) Navigator.pop(context);
              }
                  : _nextPage,
              icon: Icon(
                  _isCompletionPage
                      ? Icons.check
                      : _isLastItemPage
                      ? Icons.done_all
                      : Icons.arrow_forward,
                  size: 20),
              label: Text(
                _isCompletionPage
                    ? 'Finalizar lección'
                    : _isLastItemPage
                    ? 'Ver resultado'
                    : _isTheoryPage
                    ? 'Comenzar'
                    : 'Siguiente',
                style: AppTextStyles.button,
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                _isCompletionPage ? AppColors.success : _moduleColor,
                foregroundColor: AppColors.textLight,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  String _lessonTypeLabel(String type) {
    switch (type) {
      case 'grammar':      return '📐 Gramática';
      case 'numbers':      return '🔢 Números';
      case 'conversation': return '💬 Conversación';
      case 'suffix':       return '🔤 Sufijos';
      default:             return '📖 Vocabulario';
    }
  }

  String _itemTypeLabel(ItemType type) {
    switch (type) {
      case ItemType.suffix:      return 'Sufijo';
      case ItemType.number:      return 'Número';
      case ItemType.phrase:      return 'Frase';
      case ItemType.sentence:    return 'Oración';
      case ItemType.rule:        return 'Regla';
      case ItemType.conjugation: return 'Conjugación';
      default:                   return 'Palabra';
    }
  }
}