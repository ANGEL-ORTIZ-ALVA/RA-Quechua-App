import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/streak_helper.dart';
import '../../../data/datasources/database_helper.dart';
import '../../../data/models/module_model.dart';
import '../modules/module_screen.dart';
import '../profile/profile_screen.dart';
import '../stats/stats_screen.dart';

// ─── NIVELES PEDAGÓGICOS (v26) ───────────────────────────────────
// Qallariq  (Básico)     : M24 Vocales, M25 Abecedario, M1-M2,
//                          M4-M6, M11, M20
// Yachaq    (Intermedio) : M3, M7-M10, M12-M13, M17-M19,
//                          M21-M22, M26
// Hamawt'a  (Avanzado)   : M14-M16, M23
// Desbloqueo progresivo  : Intermedio requiere ≥70% Básico
//                          Avanzado  requiere ≥70% Intermedio
// ─────────────────────────────────────────────────────────────────

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  String _userName = '';
  int _selectedAvatar = 0;
  int _streakDays = 0;
  bool _isBirthday = false;
  int _totalXP = 0;

  static const List<String> kAvatarEmojis = [
    '🦙', '🏔️', '🌞', '🦅', '🌽', '🎵',
    '🌈', '🪶', '🏺', '⭐', '🔥', '🌺',
  ];

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    final prefs = await SharedPreferences.getInstance();
    final streakInfo = await StreakHelper.getStreakInfo();
    setState(() {
      _userName = prefs.getString('user_name') ?? 'Estudiante';
      _selectedAvatar = prefs.getInt('user_avatar') ?? 0;
      _streakDays = streakInfo['streak'] as int;
      _totalXP = prefs.getInt('total_xp') ?? 0;
    });
    _checkBirthday(prefs);
  }

  void _checkBirthday(SharedPreferences prefs) {
    final birthday = prefs.getString('user_birthday') ?? '';
    if (birthday.isEmpty) return;
    final now = DateTime.now();
    final parts = birthday.split('-');
    if (parts.length == 3) {
      final month = int.tryParse(parts[1]) ?? 0;
      final day = int.tryParse(parts[2]) ?? 0;
      if (month == now.month && day == now.day) {
        setState(() => _isBirthday = true);
      }
    }
  }

  String get _quechuaGreeting {
    final h = DateTime.now().hour;
    if (h >= 5 && h < 12) return 'Allin punchaw';
    if (h >= 12 && h < 19) return 'Allin suka';
    return 'Allin tuta';
  }

  String get _spanishGreeting {
    final h = DateTime.now().hour;
    if (h >= 5 && h < 12) return 'Buenos días';
    if (h >= 12 && h < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _HomeTab(
            userName: _userName,
            avatarEmoji: kAvatarEmojis[
            _selectedAvatar.clamp(0, kAvatarEmojis.length - 1)],
            streakDays: _streakDays,
            isBirthday: _isBirthday,
            totalXP: _totalXP,
            quechuaGreeting: _quechuaGreeting,
            spanishGreeting: _spanishGreeting,
          ),
          const StatsScreen(),
          ProfileScreen(onBirthdayChanged: _loadUserData),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) {
          setState(() => _selectedIndex = i);
          if (i == 0) _loadUserData();
        },
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Inicio'),
          NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart),
              label: 'Estadísticas'),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Perfil'),
        ],
      ),
    );
  }
}

// ================================================================
// TAB PRINCIPAL — Tres niveles: Básico · Intermedio · Avanzado
// ================================================================
class _HomeTab extends StatefulWidget {
  final String userName;
  final String avatarEmoji;
  final int streakDays;
  final bool isBirthday;
  final int totalXP;
  final String quechuaGreeting;
  final String spanishGreeting;

  const _HomeTab({
    required this.userName,
    required this.avatarEmoji,
    required this.streakDays,
    required this.isBirthday,
    required this.totalXP,
    required this.quechuaGreeting,
    required this.spanishGreeting,
  });

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  List<ModuleModel> _modules = [];
  bool _isLoading = true;
  Map<int, double> _moduleProgress = {};
  int _localXP = 0;

  // Porcentaje de completado por nivel (0-100)
  double _basicoCompletion = 0;
  double _intermedioCompletion = 0;

  // Desbloqueo: 70% del nivel anterior
  bool get _isIntermedioUnlocked => _basicoCompletion >= 70;
  bool get _isAvanzadoUnlocked => _intermedioCompletion >= 70;

  static const _levelConfig = [
    {
      'key': 'basico',
      'label': 'Básico',
      'quechua': 'Qallariq',
      'subtitle': 'El que comienza',
      'emoji': '🌱',
      'color': AppColors.levelBasico,
      'lockedMsg': '',
    },
    {
      'key': 'intermedio',
      'label': 'Intermedio',
      'quechua': 'Yachaq',
      'subtitle': 'El que aprende',
      'emoji': '📚',
      'color': AppColors.levelIntermedio,
      'lockedMsg': 'Completa el 70% del nivel Básico para desbloquear',
    },
    {
      'key': 'avanzado',
      'label': 'Avanzado',
      'quechua': "Hamawt'a",
      'subtitle': 'El sabio',
      'emoji': '🏆',
      'color': AppColors.levelAvanzado,
      'lockedMsg': 'Completa el 70% del nivel Intermedio para desbloquear',
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadModules();
  }

  Future<void> _loadModules() async {
    final modules = await DatabaseHelper.instance.getAllModules();
    final progressMap = <int, double>{};
    for (final m in modules) {
      progressMap[m.id!] = await DatabaseHelper.instance
          .getModuleCompletionPercentage(1, m.id!);
    }

    // Calcular completado por nivel
    double calcLevelCompletion(String level) {
      final lvMods = modules.where((m) => m.level == level).toList();
      if (lvMods.isEmpty) return 0;
      final total = lvMods.fold<double>(
          0, (s, m) => s + (progressMap[m.id] ?? 0));
      return total / lvMods.length;
    }

    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _modules = modules;
        _moduleProgress = progressMap;
        _localXP = prefs.getInt('total_xp') ?? 0;
        _basicoCompletion = calcLevelCompletion('basico');
        _intermedioCompletion = calcLevelCompletion('intermedio');
        _isLoading = false;
      });
    }
  }

  Map<String, List<ModuleModel>> get _modulesByLevel {
    final map = <String, List<ModuleModel>>{};
    for (final m in _modules) {
      map.putIfAbsent(m.level, () => []).add(m);
    }
    // Sort each level by order_index
    for (final key in map.keys) {
      map[key]!.sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    }
    return map;
  }

  // ─── UTILIDAD: color del módulo legible en dark mode ───────────
  // Aclara el color del módulo si su luminancia es muy baja, evitando
  // que los subtítulos Quechua sean ilegibles sobre fondos oscuros.
  Color _readableModuleColor(Color mc, bool isDark) {
    if (!isDark) return mc;
    final hsl = HSLColor.fromColor(mc);
    // Garantiza luminancia mínima de 0.60 en dark mode
    if (hsl.lightness < 0.60) {
      return hsl.withLightness(0.72).toColor();
    }
    return mc;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RefreshIndicator(
      onRefresh: _loadModules,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildHeader(isDark)),
          if (widget.isBirthday)
            SliverToBoxAdapter(child: _buildBirthdayBanner()),
          if (_isLoading)
            const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()))
          else
            ..._buildLevelSections(isDark),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  // ─── HEADER ───
  Widget _buildHeader(bool isDark) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 56, 20, 24),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.primaryDark],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.quechuaGreeting,
                        style: AppTextStyles.h3
                            .copyWith(color: AppColors.textLight, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(widget.spanishGreeting,
                        style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textLight.withOpacity(0.75))),
                    const SizedBox(height: 12),
                    Text(widget.userName,
                        style: AppTextStyles.h2.copyWith(
                            color: AppColors.textLight, fontSize: 26),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: Colors.white.withOpacity(0.4), width: 2),
                ),
                child: Center(
                    child: Text(widget.avatarEmoji,
                        style: const TextStyle(fontSize: 32))),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(children: [
            _chip(Icons.local_fire_department,
                '${widget.streakDays} días', AppColors.secondary),
            const SizedBox(width: 10),
            _chip(Icons.bolt, '$_localXP XP', Colors.white),
          ]),
          const SizedBox(height: 16),
          // Mini barra de progreso general
          _buildOverallProgress(isDark),
        ],
      ),
    );
  }

  Widget _buildOverallProgress(bool isDark) {
    final totalModules = _modules.length;
    final completedModules =
        _moduleProgress.values.where((p) => p >= 100).length;
    final overallPct =
    totalModules > 0 ? completedModules / totalModules : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Text('Progreso general',
              style: AppTextStyles.bodySmall
                  .copyWith(color: Colors.white.withOpacity(0.85))),
          const Spacer(),
          Text('$completedModules/$totalModules módulos',
              style: AppTextStyles.bodySmall
                  .copyWith(color: Colors.white.withOpacity(0.85))),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: overallPct,
            backgroundColor: Colors.white.withOpacity(0.2),
            valueColor:
            const AlwaysStoppedAnimation<Color>(Colors.white),
            minHeight: 7,
          ),
        ),
      ],
    );
  }

  Widget _chip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 15),
          const SizedBox(width: 4),
          Text(label,
              style: AppTextStyles.bodySmall.copyWith(
                  color: Colors.white, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildBirthdayBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [AppColors.secondary, AppColors.secondaryDark]),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        const Text('🎂', style: TextStyle(fontSize: 30)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('¡Kushiymi kachkani!',
                  style: AppTextStyles.h3
                      .copyWith(color: Colors.white, fontSize: 15)),
              Text('¡Feliz cumpleaños, ${widget.userName}!',
                  style: AppTextStyles.bodySmall
                      .copyWith(color: Colors.white.withOpacity(0.9))),
            ],
          ),
        ),
      ]),
    );
  }

  // ─── SECCIONES POR NIVEL ───
  List<Widget> _buildLevelSections(bool isDark) {
    final byLevel = _modulesByLevel;
    return _levelConfig.map((cfg) {
      final key = cfg['key'] as String;
      final modules = byLevel[key] ?? [];
      final isUnlocked = _isLevelUnlocked(key);
      final levelPct = _levelCompletionFor(key);
      return SliverToBoxAdapter(
        child: _buildLevelSection(cfg, modules, isUnlocked, levelPct, isDark),
      );
    }).toList();
  }

  bool _isLevelUnlocked(String level) {
    if (level == 'basico') return true;
    if (level == 'intermedio') return _isIntermedioUnlocked;
    if (level == 'avanzado') return _isAvanzadoUnlocked;
    return false;
  }

  double _levelCompletionFor(String level) {
    if (level == 'basico') return _basicoCompletion;
    if (level == 'intermedio') return _intermedioCompletion;
    if (level == 'avanzado') {
      final mods = _modules.where((m) => m.level == 'avanzado').toList();
      if (mods.isEmpty) return 0;
      return mods.fold<double>(0, (s, m) => s + (_moduleProgress[m.id] ?? 0)) /
          mods.length;
    }
    return 0;
  }

  Widget _buildLevelSection(
      Map<String, Object> cfg,
      List<ModuleModel> modules,
      bool isUnlocked,
      double levelPct,
      bool isDark,
      ) {
    final color = cfg['color'] as Color;
    final label = cfg['label'] as String;
    final quechua = cfg['quechua'] as String;
    final subtitle = cfg['subtitle'] as String;
    final emoji = cfg['emoji'] as String;
    final lockedMsg = cfg['lockedMsg'] as String;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─ Cabecera del nivel ─
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isUnlocked
                  ? color.withOpacity(isDark ? 0.2 : 0.08)
                  : (isDark
                  ? Colors.white.withOpacity(0.04)
                  : Colors.grey.shade100),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isUnlocked
                    ? color.withOpacity(0.35)
                    : Colors.grey.withOpacity(0.2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text(emoji, style: const TextStyle(fontSize: 26)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Text(label,
                              style: AppTextStyles.h3.copyWith(
                                  fontSize: 17,
                                  color: isUnlocked
                                      ? (isDark ? Colors.white : color)
                                      : Colors.grey)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: isUnlocked
                                  ? color.withOpacity(isDark ? 0.25 : 0.12)
                                  : Colors.grey.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(quechua,
                                style: AppTextStyles.bodySmall.copyWith(
                                    color: isUnlocked ? color : Colors.grey,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11)),
                          ),
                        ]),
                        Text(subtitle,
                            style: AppTextStyles.bodySmall.copyWith(
                                color: isUnlocked
                                    ? (isDark ? Colors.white54 : AppColors.textSecondary)
                                    : Colors.grey.shade400)),
                      ],
                    ),
                  ),
                  if (!isUnlocked)
                    Icon(Icons.lock_outline,
                        color: Colors.grey.shade400, size: 22)
                  else
                    Text('${levelPct.toInt()}%',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: color, fontWeight: FontWeight.bold)),
                ]),
                if (isUnlocked && modules.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: levelPct / 100,
                      backgroundColor: color.withOpacity(isDark ? 0.15 : 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                      minHeight: 5,
                    ),
                  ),
                ],
                if (!isUnlocked && lockedMsg.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    Icon(Icons.info_outline,
                        size: 14, color: Colors.grey.shade400),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(lockedMsg,
                          style: AppTextStyles.bodySmall.copyWith(
                              color: Colors.grey.shade400, fontSize: 11)),
                    ),
                  ]),
                ],
              ],
            ),
          ),

          const SizedBox(height: 10),

          // ─ Módulos del nivel ─
          if (isUnlocked)
            ...modules.map((m) => _buildModuleCard(m, isDark))
          else
          // Mostrar módulos bloqueados (grayed out)
            ...modules.map((m) => _buildLockedModuleCard(m, isDark)),
        ],
      ),
    );
  }

  // ─── TARJETA DE MÓDULO (desbloqueado) ───
  Widget _buildModuleCard(ModuleModel module, bool isDark) {
    final pct = _moduleProgress[module.id] ?? 0.0;
    final started = pct > 0;
    final completed = pct >= 100;
    final mc = AppColors.getModuleColor(module.id ?? 1);
    final mcReadable = _readableModuleColor(mc, isDark);
    final hasPortada = module.imagePath.isNotEmpty;

    return GestureDetector(
      onTap: () async {
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => ModuleScreen(module: module)));
        _loadModules();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2A2A2A) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: completed
                ? AppColors.success.withOpacity(0.5)
                : mc.withOpacity(isDark ? 0.2 : 0.15),
            width: completed ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
                color: mc.withOpacity(0.07),
                blurRadius: 6,
                offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // ── Portada banner (solo si tiene imagen) ──────────────
            if (hasPortada)
              ClipRRect(
                borderRadius:
                const BorderRadius.vertical(top: Radius.circular(13)),
                child: SizedBox(
                  width: double.infinity,
                  height: 90,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        module.imagePath,
                        fit: BoxFit.cover,
                        alignment: Alignment.center,
                        errorBuilder: (_, __, ___) => Container(
                          color: mc.withOpacity(0.2),
                          child: Icon(
                              AppColors.getModuleIcon(module.icon),
                              color: mcReadable,
                              size: 32),
                        ),
                      ),
                      // Degradado inferior para legibilidad
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.52),
                            ],
                          ),
                        ),
                      ),
                      // Badge nivel (esquina inferior izquierda)
                      Positioned(
                        bottom: 8,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: mc.withOpacity(0.88),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            module.levelQuechua,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      // Badge completado (esquina superior derecha)
                      if (completed)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                                color: AppColors.success,
                                shape: BoxShape.circle),
                            child: const Icon(Icons.check,
                                color: Colors.white, size: 13),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

            // ── Fila icon + nombre + progreso ──────────────────────
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Container(
                  width: hasPortada ? 40 : 46,
                  height: hasPortada ? 40 : 46,
                  decoration: BoxDecoration(
                    color: isDark
                        ? mcReadable.withOpacity(0.18)
                        : mc.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    AppColors.getModuleIcon(module.icon),
                    color: mcReadable,
                    size: hasPortada ? 20 : 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(
                            module.name,
                            style: AppTextStyles.bodyLarge.copyWith(
                                fontWeight: FontWeight.w600,
                                color: isDark ? Colors.white : null),
                          ),
                        ),
                        // Completado solo se muestra aquí si no hay portada
                        // (con portada lo muestra el badge en la imagen)
                        if (completed && !hasPortada)
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                                color: AppColors.success,
                                shape: BoxShape.circle),
                            child: const Icon(Icons.check,
                                color: Colors.white, size: 11),
                          ),
                      ]),
                      const SizedBox(height: 2),
                      Text(
                        module.nameQuechua,
                        style: AppTextStyles.bodySmall.copyWith(
                            color: mcReadable,
                            fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 7),
                      Row(children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: pct / 100,
                              backgroundColor:
                              mc.withOpacity(isDark ? 0.15 : 0.1),
                              valueColor:
                              AlwaysStoppedAnimation<Color>(mcReadable),
                              minHeight: 5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          started ? '${pct.toInt()}%' : 'Nuevo',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: started
                                  ? mcReadable
                                  : (isDark
                                  ? Colors.white38
                                  : AppColors.textSecondary),
                              fontWeight: FontWeight.w600,
                              fontSize: 11),
                        ),
                      ]),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.arrow_forward_ios,
                  size: 13,
                  color: isDark ? Colors.white38 : AppColors.textSecondary,
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
  // ─── TARJETA DE MÓDULO BLOQUEADO ───
  Widget _buildLockedModuleCard(ModuleModel module, bool isDark) {
    // FIX dark mode: colores más claros para contraste en fondo oscuro
    final lockedTextColor = isDark ? Colors.grey.shade300 : Colors.grey.shade500;
    final lockedIconColor = isDark ? Colors.grey.shade300 : Colors.grey.shade400;
    final lockedBgColor   = isDark ? Colors.white.withOpacity(0.06) : Colors.grey.shade100;
    final lockedIconBg    = isDark ? Colors.white.withOpacity(0.08) : Colors.grey.withOpacity(0.1);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: lockedBgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: Colors.grey.withOpacity(isDark ? 0.25 : 0.2), width: 1),
      ),
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: lockedIconBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.lock_outline,
              color: lockedIconColor, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(module.name,
                  style: AppTextStyles.bodyLarge.copyWith(
                      fontWeight: FontWeight.w600,
                      color: lockedTextColor)),
              const SizedBox(height: 2),
              Text(module.nameQuechua,
                  style: AppTextStyles.bodySmall.copyWith(
                      color: lockedTextColor.withOpacity(0.75),
                      fontWeight: FontWeight.w500)),
            ],
          ),
        ),
        Icon(Icons.lock_outline,
            size: 14, color: lockedIconColor),
      ]),
    );
  }
}