import 'package:flutter/material.dart';

class AppColors {
  static const Color primary = Color(0xFFD32F2F);
  static const Color primaryDark = Color(0xFF9A0007);
  static const Color primaryLight = Color(0xFFFF6659);
  static const Color secondary = Color(0xFFFFA726);
  static const Color secondaryDark = Color(0xFFC77800);
  static const Color secondaryLight = Color(0xFFFFD95B);
  static const Color accent = Color(0xFF00897B);
  static const Color background = Color(0xFFF5F5F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceDark = Color(0xFF424242);
  static const Color textPrimary = Color(0xFF212121);
  static const Color textSecondary = Color(0xFF757575);
  static const Color textLight = Color(0xFFFFFFFF);
  static const Color success = Color(0xFF4CAF50);
  static const Color warning = Color(0xFFFFC107);
  static const Color error = Color(0xFFF44336);
  static const Color info = Color(0xFF2196F3);
  static const Color progressBackground = Color(0xFFE0E0E0);
  static const Color progressFill = Color(0xFF4CAF50);

  // ─── COLORES POR NIVEL ───
  static const Color levelBasico = Color(0xFF2E7D32);      // Verde — Qallariq
  static const Color levelIntermedio = Color(0xFF1565C0);  // Azul — Yachaq
  static const Color levelAvanzado = Color(0xFF4527A0);    // Morado — Hamawt'a

  // ─── COLORES POR MÓDULO — v26 (26 módulos) ───
  // Introducción (M24-M25): módulos nuevos de vocales y abecedario
  // Básico  (M1, M2, M4, M5, M6, M11, M20, M24, M25)
  // Intermedio (M3, M7-M10, M12, M13, M17-M19, M21, M22, M26)
  // Avanzado (M14-M16, M23)
  static const List<Color> moduleColors = [
    Color(0xFF1976D2), // 1  Pronombres           — Básico
    Color(0xFF388E3C), // 2  Verbos               — Básico
    Color(0xFF0288D1), // 3  Presente continuo    — Intermedio
    Color(0xFFAD1457), // 4  Colores              — Básico
    Color(0xFFC62828), // 5  Animales y Naturaleza — Básico
    Color(0xFF00838F), // 6  Cultura andina        — Básico
    Color(0xFF558B2F), // 7  Adjetivos            — Intermedio
    Color(0xFF6A1B9A), // 8  Posesión             — Intermedio
    Color(0xFF00695C), // 9  Ubicación            — Intermedio
    Color(0xFF546E7A), // 10 Formación de palabras — Intermedio
    Color(0xFF1565C0), // 11 Números básicos       — Básico
    Color(0xFF283593), // 12 Números avanzados     — Intermedio
    Color(0xFF2E7D32), // 13 Espacio y posición    — Intermedio
    Color(0xFF004D40), // 14 Preguntas de lugar    — Avanzado
    Color(0xFF4E342E), // 15 Tiempo pasado         — Avanzado
    Color(0xFFE65100), // 16 Tiempo futuro         — Avanzado
    Color(0xFF37474F), // 17 Días y semanas        — Intermedio
    Color(0xFF455A64), // 18 Meses y tiempo        — Intermedio
    Color(0xFFE91E63), // 19 Estados de ánimo      — Intermedio
    Color(0xFF7B1FA2), // 20 Saludos y conversación — Básico
    Color(0xFFBF360C), // 21 Interjecciones        — Intermedio
    Color(0xFF4527A0), // 22 Preguntas básicas     — Intermedio
    Color(0xFF880E4F), // 23 Imayna               — Avanzado
    Color(0xFF00ACC1), // 24 Vocales              — Básico (NUEVO)
    Color(0xFF00796B), // 25 Abecedario           — Básico (NUEVO)
    Color(0xFF5D4037), // 26 Palabras prestadas   — Intermedio (NUEVO)
  ];

  static Color getModuleColor(int moduleId) {
    if (moduleId >= 1 && moduleId <= moduleColors.length) {
      return moduleColors[moduleId - 1];
    }
    return primary;
  }

  static IconData getModuleIcon(String iconName) {
    switch (iconName) {
      case 'person':              return Icons.person;
      case 'directions_run':      return Icons.directions_run;
      case 'play_circle':         return Icons.play_circle_outline;
      case 'palette':             return Icons.palette;
      case 'pets':                return Icons.pets;
      case 'family_restroom':     return Icons.family_restroom;
      case 'tune':                return Icons.tune;
      case 'key':                 return Icons.key;
      case 'location_on':         return Icons.location_on;
      case 'rule':                return Icons.rule;
      case 'pin':                 return Icons.tag;
      case 'calculate':           return Icons.calculate;
      case 'place':               return Icons.place;
      case 'help_outline':        return Icons.help_outline;
      case 'history':             return Icons.history;
      case 'upcoming':            return Icons.update;
      case 'calendar_today':      return Icons.calendar_today;
      case 'date_range':          return Icons.date_range;
      case 'sentiment_satisfied': return Icons.sentiment_satisfied;
      case 'waving_hand':         return Icons.waving_hand;
      case 'record_voice_over':   return Icons.record_voice_over;
      case 'quiz':                return Icons.quiz;
      case 'help':                return Icons.help;
      case 'abc':                 return Icons.abc;
      case 'translate':           return Icons.translate;
      case 'sort_by_alpha': return Icons.sort_by_alpha;
    // Legacy
      case 'park':                return Icons.park;
      case 'category':            return Icons.category;
      case 'chat_bubble':         return Icons.chat_bubble_outline;
      case 'menu_book':           return Icons.menu_book;
      default:                    return Icons.book;
    }
  }
}