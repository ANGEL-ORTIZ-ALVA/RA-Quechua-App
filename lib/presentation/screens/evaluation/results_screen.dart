import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/streak_helper.dart';
import '../../../core/utils/achievements_helper.dart';
import '../../../data/models/evaluation_model.dart';
import '../../../data/models/module_model.dart';
import '../../../data/models/item_model.dart';
import '../../../data/models/question_model.dart';
import 'evaluation_screen.dart';
import '../modules/module_screen.dart';
import 'package:cached_network_image/cached_network_image.dart';

/// ResultsScreen v24 — usa ItemModel en lugar de WordModel.
class ResultsScreen extends StatefulWidget {
  final EvaluationModel evaluation;
  final ModuleModel module;
  final List<QuestionModel> questions;
  final QuestionType? filterType;

  const ResultsScreen({
    super.key,
    required this.evaluation,
    required this.module,
    required this.questions,
    this.filterType,
  });

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  Color get _moduleColor => AppColors.getModuleColor(widget.module.id ?? 1);

  /// Items que el usuario respondió incorrectamente
  List<ItemModel> get _failedItems => widget.questions
      .where((q) => !q.isCorrect)
      .map((q) => q.correctWord) // correctWord es ItemModel en v24
      .toList();

  @override
  void initState() {
    super.initState();
    StreakHelper.recordActivity();
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) AchievementsHelper.checkAndNotify(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: _resultColor,
        foregroundColor: AppColors.textLight,
        title: Text('Resultados',
            style: AppTextStyles.h3.copyWith(color: AppColors.textLight)),
        automaticallyImplyLeading: false,
      ),
      body: SingleChildScrollView(
        child: Column(children: [
          _buildHeader(),
          const SizedBox(height: 24),
          _buildScoreCard(isDark),
          const SizedBox(height: 24),
          _buildDetailsCard(isDark),
          const SizedBox(height: 24),
          _buildQuestionsReview(isDark),
          const SizedBox(height: 24),
          _buildFeedback(isDark),
          const SizedBox(height: 32),
          _buildActions(),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }

  // ─── HEADER ───
  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      decoration: BoxDecoration(
        color: _resultColor,
        boxShadow: [BoxShadow(
            color: _resultColor.withOpacity(0.3), blurRadius: 12,
            offset: const Offset(0, 4))],
      ),
      child: Column(children: [
        Icon(_resultIcon, size: 80, color: AppColors.textLight),
        const SizedBox(height: 16),
        Text(widget.evaluation.grade,
            style: AppTextStyles.h1.copyWith(
                color: AppColors.textLight, fontSize: 32),
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(widget.module.name,
            style: AppTextStyles.h3.copyWith(
                color: AppColors.textLight.withOpacity(0.9)),
            textAlign: TextAlign.center),
      ]),
    );
  }

  Widget _buildScoreCard(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Card(
        elevation: 4,
        color: isDark ? Theme.of(context).cardColor : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Text('Tu Puntuación',
                style: AppTextStyles.h3.copyWith(color: isDark ? Colors.white : null)),
            const SizedBox(height: 24),
            Stack(alignment: Alignment.center, children: [
              SizedBox(
                width: 160, height: 160,
                child: CircularProgressIndicator(
                  value: widget.evaluation.percentage / 100,
                  strokeWidth: 12,
                  backgroundColor: isDark
                      ? Colors.white.withOpacity(0.1)
                      : AppColors.progressBackground,
                  valueColor: AlwaysStoppedAnimation<Color>(_resultColor),
                ),
              ),
              Column(children: [
                Text('${widget.evaluation.percentage.toInt()}%',
                    style: AppTextStyles.h1.copyWith(
                        fontSize: 48, color: _resultColor)),
                Text(
                    '${widget.evaluation.correctAnswers}/${widget.evaluation.totalQuestions}',
                    style: AppTextStyles.bodyLarge.copyWith(
                        color: isDark
                            ? Colors.white54
                            : AppColors.textSecondary)),
              ]),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _buildDetailsCard(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Card(
        elevation: 2,
        color: isDark ? Theme.of(context).cardColor : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            _detailRow(Icons.check_circle, 'Respuestas correctas',
                '${widget.evaluation.correctAnswers}', AppColors.success, isDark),
            Divider(height: 24, color: isDark ? Colors.white12 : null),
            _detailRow(Icons.cancel, 'Respuestas incorrectas',
                '${widget.evaluation.totalQuestions - widget.evaluation.correctAnswers}',
                AppColors.error, isDark),
            Divider(height: 24, color: isDark ? Colors.white12 : null),
            _detailRow(Icons.quiz, 'Total de preguntas',
                '${widget.evaluation.totalQuestions}', AppColors.info, isDark),
          ]),
        ),
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value, Color color,
      bool isDark) {
    return Row(children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
            color: color.withOpacity(isDark ? 0.2 : 0.1),
            borderRadius: BorderRadius.circular(8)),
        child: Icon(icon, color: color, size: 24),
      ),
      const SizedBox(width: 16),
      Expanded(
          child: Text(label,
              style: AppTextStyles.bodyLarge
                  .copyWith(color: isDark ? Colors.white : null))),
      Text(value, style: AppTextStyles.h3.copyWith(color: color)),
    ]);
  }

  // ─── REVISIÓN DE PREGUNTAS ───
  Widget _buildQuestionsReview(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Revisión de Respuestas',
              style: AppTextStyles.h3.copyWith(color: isDark ? Colors.white : null)),
          const SizedBox(height: 16),
          ...widget.questions.asMap().entries.map((entry) {
            final i = entry.key;
            final q = entry.value;
            final item = q.correctWord; // ItemModel
            final correct = q.isCorrect;

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                elevation: 2,
                color: isDark ? Theme.of(context).cardColor : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                      color: correct ? AppColors.success : AppColors.error,
                      width: 2),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                              color: correct ? AppColors.success : AppColors.error,
                              shape: BoxShape.circle),
                          child: Icon(correct ? Icons.check : Icons.close,
                              color: Colors.white, size: 16),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text('Pregunta ${i + 1}',
                              style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.white : null)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                              color: _moduleColor.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12)),
                          child: Text(_shortTypeLabel(q.type),
                              style: AppTextStyles.bodySmall.copyWith(
                                  color: _moduleColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600)),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      _buildReviewPrompt(q, item, isDark),
                      const SizedBox(height: 4),
                      Text(item.phonetic,
                          style: AppTextStyles.bodySmall.copyWith(
                              color: isDark ? Colors.white38 : AppColors.textSecondary,
                              fontStyle: FontStyle.italic),
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 12),
                      Divider(color: isDark ? Colors.white12 : null),
                      const SizedBox(height: 8),
                      if (q.selectedAnswer != null) ...[
                        Row(children: [
                          Icon(correct ? Icons.check_circle : Icons.cancel,
                              color: correct ? AppColors.success : AppColors.error,
                              size: 20),
                          const SizedBox(width: 8),
                          Text('Tu respuesta:',
                              style: AppTextStyles.bodySmall.copyWith(
                                  color: isDark ? Colors.white54 : AppColors.textSecondary)),
                        ]),
                        const SizedBox(height: 4),
                        Text(
                          _isTimeout(q) ? '⏱️ Sin responder' : q.selectedAnswer!,
                          style: AppTextStyles.bodyLarge.copyWith(
                            color: _isTimeout(q)
                                ? AppColors.warning
                                : (correct ? AppColors.success : AppColors.error),
                            fontWeight: FontWeight.w600,
                            fontStyle: _isTimeout(q)
                                ? FontStyle.italic
                                : FontStyle.normal,
                          ),
                          maxLines: 3, overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(children: [
                        Icon(Icons.lightbulb_outline,
                            color: AppColors.success, size: 20),
                        const SizedBox(width: 8),
                        Text('Respuesta correcta:',
                            style: AppTextStyles.bodySmall.copyWith(
                                color: isDark ? Colors.white54 : AppColors.textSecondary)),
                      ]),
                      const SizedBox(height: 4),
                      Text(q.correctAnswer,
                          style: AppTextStyles.bodyLarge.copyWith(
                              color: AppColors.success,
                              fontWeight: FontWeight.w600),
                          maxLines: 3, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildReviewPrompt(QuestionModel q, ItemModel item, bool isDark) {
    if (q.type == QuestionType.imageToQuechua) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 80, width: 80,
          child: CachedNetworkImage(
            imageUrl: item.imagePath ?? '', fit: BoxFit.cover,
            errorWidget: (_, __, ___) =>
                Icon(Icons.image, color: _moduleColor, size: 40),
          ),
        ),
      );
    }
    if (q.type == QuestionType.audioToSpanish) {
      return Row(children: [
        Icon(Icons.volume_up_rounded, color: _moduleColor, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(item.contentQuechua,
              style: AppTextStyles.h3.copyWith(color: _moduleColor),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ]);
    }
    if (q.type == QuestionType.fillInBlank) {
      return Row(children: [
        Icon(Icons.edit, color: _moduleColor, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text('${item.contentSpanish} → escribir',
              style: AppTextStyles.bodyLarge.copyWith(
                  color: _moduleColor, fontWeight: FontWeight.w600),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ]);
    }
    if (q.type == QuestionType.scramble) {
      return Row(children: [
        Icon(Icons.shuffle, color: _moduleColor, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text('${item.contentSpanish} → ordenar',
              style: AppTextStyles.bodyLarge.copyWith(
                  color: _moduleColor, fontWeight: FontWeight.w600),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ]);
    }
    if (q.type == QuestionType.spanishToQuechua) {
      return Text(item.contentSpanish,
          style: AppTextStyles.h3.copyWith(color: _moduleColor),
          maxLines: 2, overflow: TextOverflow.ellipsis);
    }
    // quechuaToSpanish
    return Text(item.contentQuechua,
        style: AppTextStyles.h3.copyWith(color: _moduleColor),
        maxLines: 2, overflow: TextOverflow.ellipsis);
  }

  Widget _buildFeedback(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: _resultColor.withOpacity(isDark ? 0.15 : 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _resultColor.withOpacity(0.3)),
        ),
        child: Row(children: [
          Icon(Icons.lightbulb_outline, color: _resultColor, size: 32),
          const SizedBox(width: 16),
          Expanded(
            child: Text(_feedbackMessage,
                style: AppTextStyles.bodyMedium.copyWith(
                    color: isDark ? Colors.white70 : AppColors.textPrimary)),
          ),
        ]),
      ),
    );
  }

  Widget _buildActions() {
    final passed = widget.evaluation.percentage >= 70;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(children: [
        // Botón principal
        SizedBox(
          width: double.infinity, height: 56,
          child: ElevatedButton.icon(
            onPressed: passed
                ? () => Navigator.popUntil(context, (r) => r.isFirst)
                : () => Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                    builder: (_) => ModuleScreen(module: widget.module))),
            icon: Icon(passed ? Icons.home : Icons.book),
            label: Text(passed ? 'Volver al Inicio' : 'Repasar Lecciones',
                style: AppTextStyles.button),
            style: ElevatedButton.styleFrom(
              backgroundColor: _moduleColor,
              foregroundColor: AppColors.textLight,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),

        // Repasar errores
        if (_failedItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity, height: 56,
            child: OutlinedButton.icon(
              onPressed: () => _showFailedItems(),
              icon: const Icon(Icons.replay),
              label: Text(
                  'Ver ${_failedItems.length} ${_failedItems.length == 1 ? 'error' : 'errores'}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.warning,
                side: const BorderSide(color: AppColors.warning),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],

        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity, height: 56,
          child: OutlinedButton.icon(
            onPressed: passed
                ? () => Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => EvaluationScreen(
                      module: widget.module,
                      filterType: widget.filterType),
                ))
                : () => Navigator.popUntil(context, (r) => r.isFirst),
            icon: Icon(passed ? Icons.refresh : Icons.home),
            label: Text(passed ? 'Intentar de nuevo' : 'Volver al Inicio'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _moduleColor,
              side: BorderSide(color: _moduleColor),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ]),
    );
  }

  void _showFailedItems() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5, minChildSize: 0.3, maxChildSize: 0.8,
          expand: false,
          builder: (_, sc) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                        width: 40, height: 4,
                        decoration: BoxDecoration(
                            color: isDark ? Colors.white24 : Colors.grey[300],
                            borderRadius: BorderRadius.circular(2))),
                  ),
                  const SizedBox(height: 20),
                  Text('Items a repasar',
                      style: AppTextStyles.h3
                          .copyWith(color: isDark ? Colors.white : null)),
                  const SizedBox(height: 4),
                  Text('Revisa estos items en sus lecciones',
                      style: AppTextStyles.bodySmall.copyWith(
                          color: isDark ? Colors.white54 : AppColors.textSecondary)),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView.builder(
                      controller: sc,
                      itemCount: _failedItems.length,
                      itemBuilder: (_, i) {
                        final item = _failedItems[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          color: isDark ? const Color(0xFF2A2A2A) : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                                color: AppColors.error.withOpacity(0.3)),
                          ),
                          child: ListTile(
                            leading: Container(
                              width: 40, height: 40,
                              decoration: BoxDecoration(
                                  color: AppColors.error.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(8)),
                              child: const Icon(Icons.close,
                                  color: AppColors.error, size: 20),
                            ),
                            title: Text(item.contentQuechua,
                                style: AppTextStyles.bodyLarge.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? Colors.white : null),
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                                '${item.contentSpanish} · ${item.phonetic}',
                                style: AppTextStyles.bodySmall.copyWith(
                                    color: isDark ? Colors.white54 : AppColors.textSecondary),
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  bool _isTimeout(QuestionModel q) =>
      q.selectedAnswer == '__timeout__' || q.selectedAnswer == '';

  String _shortTypeLabel(QuestionType type) {
    switch (type) {
      case QuestionType.quechuaToSpanish: return 'Q → E';
      case QuestionType.spanishToQuechua: return 'E → Q';
      case QuestionType.audioToSpanish:   return '🔊 → E';
      case QuestionType.imageToQuechua:   return '🖼️ → Q';
      case QuestionType.fillInBlank:      return '✏️ Escribir';
      case QuestionType.scramble:         return '🔀 Orden';
    }
  }

  Color get _resultColor {
    final p = widget.evaluation.percentage;
    if (p >= 90) return AppColors.success;
    if (p >= 70) return AppColors.info;
    if (p >= 50) return AppColors.warning;
    return AppColors.error;
  }

  IconData get _resultIcon {
    final p = widget.evaluation.percentage;
    if (p >= 90) return Icons.emoji_events;
    if (p >= 70) return Icons.thumb_up;
    if (p >= 50) return Icons.sentiment_neutral;
    return Icons.sentiment_dissatisfied;
  }

  String get _feedbackMessage {
    final p = widget.evaluation.percentage;
    if (p >= 90) return '¡Excelente! Dominas este módulo. Continúa con el siguiente.';
    if (p >= 70) return '¡Buen trabajo! Has aprobado. Repasa los items que fallaste.';
    if (p >= 50) return 'Regular. Repasa las lecciones antes de intentarlo de nuevo.';
    return 'Necesitas más práctica. Revisa todas las lecciones del módulo.';
  }
}