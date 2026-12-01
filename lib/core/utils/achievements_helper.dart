import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/datasources/database_helper.dart';
import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';

class Achievement {
  final String id;
  final String emoji;
  final String title;
  final String description;
  final String category;
  final bool isUnlocked;

  const Achievement({
    required this.id,
    required this.emoji,
    required this.title,
    required this.description,
    required this.category,
    required this.isUnlocked,
  });
}

/// AchievementsHelper v35
/// 23 logros en 6 categorías: Lecciones (4), Estrellas (3), XP (3),
/// Evaluaciones (5), Módulos (4) y Constancia (4).
///
/// CAMBIOS v35:
///   - "Evaluador Experto", "Conquistador Total" y "A Mitad del Camino"
///     usaban 23 módulos (número anterior a M24–M26). Ahora usan el total
///     real de módulos en la BD (26 → mitad = 13).
///   - "Fundamentos Completados" se desbloqueaba con 3 módulos cualesquiera.
///     Ahora exige M1, M2 y M3 (Bloque A).
///   - Se eliminó masteredModules (se calculaba y no se usaba).
///
/// BUGS CORREGIDOS en v28 respecto a v24:
///
/// BUG 1 — totalEvals sobreescrito en cada iteración del loop de módulos:
///   ANTES: getAllEvaluations() + totalEvals = evals.length se ejecutaban
///          dentro del for(module), sobreescribiendo el valor en cada vuelta.
///   AHORA: getAllEvaluations() se llama UNA sola vez ANTES del loop.
///
/// BUG 2 — hasPerfectScore no detectaba 100% si el módulo no tenía evaluación previa:
///   AHORA: se computa correctamente iterando sobre los scores por módulo.
///
/// NOTA IMPORTANTE — checkAndNotify:
///   Este método solo debe llamarse desde evaluation_screen.dart (al guardar
///   una evaluación), NO desde lesson_detail_screen.dart ni results_screen.dart.
///   Si "Primera Evaluación" se disparaba al terminar una lección, el bug
///   estaba en el call-site: revisa que lesson completion NO llame a
///   AchievementsHelper.checkAndNotify(context).
class AchievementsHelper {
  static Future<List<Achievement>> getAchievements() async {
    final db = DatabaseHelper.instance;
    final prefs = await SharedPreferences.getInstance();

    // ── 1. Cargar módulos ──────────────────────────────────────────
    final modules = await db.getAllModules();

    // ── 2. Cargar evaluaciones UNA sola vez (fuera del loop) ───────
    // BUG CORREGIDO: antes esto estaba dentro del for(module) y
    // sobreescribía totalEvals con el mismo valor global 26 veces.
    final allEvals = await db.getAllEvaluations();
    final totalEvals = allEvals.length;

    // ── 3. Inicializar contadores ──────────────────────────────────
    final totalModules = modules.length;            // 26 en v35
    final halfModules = (totalModules / 2).ceil();  // 13
    // Bloque A: M1 Pronombres, M2 Verbos, M3 Presente continuo
    const bloqueAIds = {1, 2, 3};
    int completedLessons = 0;
    int completedModules = 0;
    int completedBloqueA = 0;
    int totalStars = 0;
    int totalLessonsInApp = 0;
    bool hasPerfectScore = false;
    int modulesWithPassingEval = 0;

    // ── 4. Iterar módulos ──────────────────────────────────────────
    for (final module in modules) {
      final lessons = await db.getLessonsByModule(module.id!);
      totalLessonsInApp += lessons.length;

      int moduleLessonsCompleted = 0;

      for (final lesson in lessons) {
        final progress = await db.getLessonProgress(1, lesson.id!);
        if (progress?.isCompleted == true) {
          completedLessons++;
          moduleLessonsCompleted++;
        }
        totalStars += progress?.stars ?? 0;
      }

      // Módulo completado: TODAS las lecciones completadas
      if (lessons.isNotEmpty && moduleLessonsCompleted >= lessons.length) {
        completedModules++;
        if (bloqueAIds.contains(module.id)) completedBloqueA++;
      }

      // Evaluación del módulo — score ya calculado en DB, no hace falta
      // llamar a getAllEvaluations() aquí dentro
      final bestScore = await db.getBestEvaluationScore(module.id!);
      if (bestScore >= 100.0) hasPerfectScore = true;
      if (bestScore >= 70.0) modulesWithPassingEval++;
    }

    // ── 5. Datos de SharedPreferences ─────────────────────────────
    final streakDays = prefs.getInt('streak_count') ?? 0;
    final totalXP    = prefs.getInt('total_xp')    ?? 0;

    // ── 6. Construir lista de logros ───────────────────────────────
    return [

      // ─── LECCIONES ─────────────────────────────────────────────
      Achievement(
        id: 'first_lesson',
        emoji: '🌱',
        title: 'Primera Lección',
        description: 'Completa tu primera lección',
        category: 'Lecciones',
        isUnlocked: completedLessons >= 1,
      ),
      Achievement(
        id: 'lessons_10',
        emoji: '📚',
        title: 'Estudiante Dedicado',
        description: 'Completa 10 lecciones',
        category: 'Lecciones',
        isUnlocked: completedLessons >= 10,
      ),
      Achievement(
        id: 'lessons_25',
        emoji: '📖',
        title: 'Aprendiz Constante',
        description: 'Completa 25 lecciones',
        category: 'Lecciones',
        isUnlocked: completedLessons >= 25,
      ),
      Achievement(
        id: 'lessons_all',
        emoji: '🏅',
        title: 'Maestro Quechua',
        description: 'Completa las $totalLessonsInApp lecciones',
        category: 'Lecciones',
        isUnlocked: totalLessonsInApp > 0 && completedLessons >= totalLessonsInApp,
      ),

      // ─── ESTRELLAS ─────────────────────────────────────────────
      Achievement(
        id: 'stars_10',
        emoji: '⭐',
        title: 'Coleccionista',
        description: 'Consigue 10 estrellas en lecciones',
        category: 'Estrellas',
        isUnlocked: totalStars >= 10,
      ),
      Achievement(
        id: 'stars_30',
        emoji: '🌟',
        title: 'Brillante',
        description: 'Consigue 30 estrellas',
        category: 'Estrellas',
        isUnlocked: totalStars >= 30,
      ),
      Achievement(
        id: 'stars_60',
        emoji: '💫',
        title: 'Resplandeciente',
        description: 'Consigue 60 estrellas',
        category: 'Estrellas',
        isUnlocked: totalStars >= 60,
      ),

      // ─── XP ────────────────────────────────────────────────────
      Achievement(
        id: 'xp_100',
        emoji: '⚡',
        title: 'Energizado',
        description: 'Acumula 100 XP',
        category: 'XP',
        isUnlocked: totalXP >= 100,
      ),
      Achievement(
        id: 'xp_500',
        emoji: '🔋',
        title: 'Cargado',
        description: 'Acumula 500 XP',
        category: 'XP',
        isUnlocked: totalXP >= 500,
      ),
      Achievement(
        id: 'xp_1000',
        emoji: '💎',
        title: 'Experto Quechua',
        description: 'Acumula 1000 XP',
        category: 'XP',
        isUnlocked: totalXP >= 1000,
      ),

      // ─── EVALUACIONES ──────────────────────────────────────────
      // BUG CORREGIDO: totalEvals ahora viene de la consulta única
      // hecha ANTES del loop — ya no se sobreescribe.
      Achievement(
        id: 'first_eval',
        emoji: '✏️',
        title: 'Primera Evaluación',
        description: 'Completa tu primera evaluación',
        category: 'Evaluaciones',
        isUnlocked: totalEvals >= 1,
      ),
      Achievement(
        id: 'perfect_score',
        emoji: '💯',
        title: 'Perfección',
        description: 'Obtén 100% en una evaluación',
        category: 'Evaluaciones',
        isUnlocked: hasPerfectScore,
      ),
      Achievement(
        id: 'eval_10',
        emoji: '🧪',
        title: 'Practicante',
        description: 'Completa 10 evaluaciones',
        category: 'Evaluaciones',
        isUnlocked: totalEvals >= 10,
      ),
      Achievement(
        id: 'eval_25',
        emoji: '🔬',
        title: 'Científico del Quechua',
        description: 'Completa 25 evaluaciones',
        category: 'Evaluaciones',
        isUnlocked: totalEvals >= 25,
      ),
      Achievement(
        id: 'all_modules_eval',
        emoji: '🏆',
        title: 'Evaluador Experto',
        description: 'Aprueba la evaluación de los $totalModules módulos',
        category: 'Evaluaciones',
        isUnlocked: totalModules > 0 && modulesWithPassingEval >= totalModules,
      ),

      // ─── MÓDULOS ───────────────────────────────────────────────
      Achievement(
        id: 'first_module',
        emoji: '🎯',
        title: 'Primer Módulo',
        description: 'Completa tu primer módulo',
        category: 'Módulos',
        isUnlocked: completedModules >= 1,
      ),
      Achievement(
        id: 'bloque_a',
        emoji: '🅰️',
        title: 'Fundamentos Completados',
        description: 'Completa Pronombres, Verbos y Presente continuo',
        category: 'Módulos',
        isUnlocked: completedBloqueA >= bloqueAIds.length,
      ),
      Achievement(
        id: 'half_modules',
        emoji: '🌟',
        title: 'A Mitad del Camino',
        description: 'Completa $halfModules módulos',
        category: 'Módulos',
        isUnlocked: completedModules >= halfModules,
      ),
      Achievement(
        id: 'all_modules',
        emoji: '👑',
        title: 'Conquistador Total',
        description: 'Completa los $totalModules módulos',
        category: 'Módulos',
        isUnlocked: totalModules > 0 && completedModules >= totalModules,
      ),

      // ─── CONSTANCIA ────────────────────────────────────────────
      Achievement(
        id: 'streak_3',
        emoji: '🔥',
        title: 'Inicio de Racha',
        description: '3 días consecutivos practicando',
        category: 'Constancia',
        isUnlocked: streakDays >= 3,
      ),
      Achievement(
        id: 'streak_7',
        emoji: '⚡',
        title: 'Racha Imparable',
        description: '7 días consecutivos practicando',
        category: 'Constancia',
        isUnlocked: streakDays >= 7,
      ),
      Achievement(
        id: 'streak_14',
        emoji: '🌋',
        title: 'Leyenda Constante',
        description: '14 días consecutivos practicando',
        category: 'Constancia',
        isUnlocked: streakDays >= 14,
      ),
      Achievement(
        id: 'streak_30',
        emoji: '🦙',
        title: 'Llama de Fuego',
        description: '30 días consecutivos practicando',
        category: 'Constancia',
        isUnlocked: streakDays >= 30,
      ),
    ];
  }

  // ================================================================
  // CONTEO RÁPIDO (para badge en perfil)
  // ================================================================
  static Future<Map<String, int>> getAchievementCount() async {
    final achievements = await getAchievements();
    return {
      'unlocked': achievements.where((a) => a.isUnlocked).length,
      'total': achievements.length,
    };
  }

  // ================================================================
  // NOTIFICACIÓN DE NUEVOS LOGROS
  //
  // ⚠️  IMPORTANTE — CALL-SITE:
  //   Llama a este método ÚNICAMENTE desde evaluation_screen.dart,
  //   justo después de insertEvaluation(). NO lo llames desde
  //   lesson completion / results_screen, porque eso dispara
  //   "Primera Evaluación" al terminar lecciones normales.
  //
  //   Uso correcto en evaluation_screen.dart:
  //
  //     await db.insertEvaluation(eval);
  //     if (context.mounted) {
  //       await AchievementsHelper.checkAndNotify(context);
  //     }
  // ================================================================
  static Future<void> checkAndNotify(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final previouslyUnlocked =
        prefs.getStringList('unlocked_achievements') ?? [];
    final achievements = await getAchievements();
    final currentlyUnlocked =
    achievements.where((a) => a.isUnlocked).map((a) => a.id).toList();
    final newlyUnlocked = currentlyUnlocked
        .where((id) => !previouslyUnlocked.contains(id))
        .toList();

    await prefs.setStringList('unlocked_achievements', currentlyUnlocked);

    if (newlyUnlocked.isNotEmpty && context.mounted) {
      final newOnes =
      achievements.where((a) => newlyUnlocked.contains(a.id)).toList();
      for (final a in newOnes) {
        if (!context.mounted) break;
        await _showNotification(context, a);
      }
    }
  }

  // ================================================================
  // INICIALIZAR / RESETEAR TRACKING
  // ================================================================
  static Future<void> initializeTracking() async {
    final prefs = await SharedPreferences.getInstance();
    prefs.getStringList('unlocked_achievements') ??
        await prefs.setStringList('unlocked_achievements', []);
  }

  static Future<void> resetTracking() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('unlocked_achievements', []);
  }

  // ================================================================
  // UI — BOTTOM SHEET DE NOTIFICACIÓN
  // ================================================================
  static Future<void> _showNotification(
      BuildContext context, Achievement a) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    HapticFeedback.mediumImpact();
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isDismissible: true,
      builder: (ctx) {
        Future.delayed(const Duration(seconds: 3), () {
          if (ctx.mounted && Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }
        });
        return Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF2A2A2A) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: AppColors.secondary.withOpacity(0.4), width: 2),
            boxShadow: [
              BoxShadow(
                  color: AppColors.secondary.withOpacity(0.2),
                  blurRadius: 20,
                  offset: const Offset(0, -4)),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                    color:
                    AppColors.secondary.withOpacity(isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(16)),
                child: Center(
                    child: Text(a.emoji,
                        style: const TextStyle(fontSize: 32))),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('🎉 ¡Logro desbloqueado!',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.secondary,
                            fontWeight: FontWeight.w600,
                            fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(a.title,
                        style: AppTextStyles.h3.copyWith(
                            color: isDark ? Colors.white : null)),
                    const SizedBox(height: 2),
                    Text(a.description,
                        style: AppTextStyles.bodySmall.copyWith(
                            color: isDark
                                ? Colors.white54
                                : AppColors.textSecondary,
                            fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
