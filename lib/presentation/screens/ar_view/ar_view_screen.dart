import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';

// ─────────────────────────────────────────────────────────────────
// ArViewScreen v33 — model_viewer_plus (Scene Viewer / Filament)
//
// Flujo de la pantalla:
//   1. Se carga el modelo 3D en visor inline (ModelViewer)
//   2. El usuario ve el objeto girar con colores y texturas reales
//   3. Botón de audio → pronunciación Quechua
//   4. Botón "Ver en Realidad Aumentada" → abre Google Scene Viewer
//      (ARCore nativo, Filament renderer, modelos GLB modernos ✅)
//
// Firma idéntica a versiones anteriores — sin cambios en
// lesson_detail_screen.dart.
// ─────────────────────────────────────────────────────────────────

class ArViewScreen extends StatefulWidget {
  final String itemContentQuechua;
  final String itemContentSpanish;
  final String phonetic;
  final String model3dPath;   // URL GLB en Firebase Storage
  final Color moduleColor;
  final String? audioPath;
  final int? itemId;

  const ArViewScreen({
    super.key,
    required this.itemContentQuechua,
    required this.itemContentSpanish,
    required this.phonetic,
    required this.model3dPath,
    required this.moduleColor,
    this.audioPath,
    this.itemId,
  });

  @override
  State<ArViewScreen> createState() => _ArViewScreenState();
}

class _ArViewScreenState extends State<ArViewScreen> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlayingAudio = false;
  bool _modelLoaded = false;

  @override
  void initState() {
    super.initState();
    _audioPlayer.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _isPlayingAudio = s == PlayerState.playing);
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlayingAudio = false);
    });
    _checkFirstTimeTutorial();

    // Audio automático al abrir
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) _playAudio();
    });

    // Quitar overlay de carga después de 4 segundos
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _modelLoaded = true);
    });
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────
  // AUDIO
  // ─────────────────────────────────────────────────────────────
  Future<void> _playAudio() async {
    final url = widget.audioPath;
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

  // ─────────────────────────────────────────────────────────────
  // TUTORIAL (primera vez)
  // ─────────────────────────────────────────────────────────────
  Future<void> _checkFirstTimeTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool('ar_viewer_tutorial_seen') ?? false;
    if (!seen && mounted) {
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) _showTutorial();
      });
    }
  }

  void _showTutorial() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
            24, 12, 24, 24 + MediaQuery.of(ctx).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: 64, height: 64,
              decoration: BoxDecoration(
                color: widget.moduleColor.withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.view_in_ar,
                  color: widget.moduleColor, size: 34),
            ),
            const SizedBox(height: 14),
            Text('Visor 3D y Realidad Aumentada',
                style: AppTextStyles.h3.copyWith(
                    color: isDark ? Colors.white : AppColors.textPrimary),
                textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text('Explora el modelo y colócalo en tu entorno real',
                style: AppTextStyles.bodySmall.copyWith(
                    color: isDark
                        ? Colors.white54
                        : AppColors.textSecondary),
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            _tutorialStep('1', Icons.touch_app_rounded,
                'Rota el modelo con el dedo',
                'Arrastra para ver el objeto desde todos los ángulos', isDark),
            _tutorialStep('2', Icons.volume_up_rounded,
                'Escucha la pronunciación',
                'Toca el botón de audio para oír la palabra en Quechua', isDark),
            _tutorialStep('3', Icons.view_in_ar,
                'Toca "Ver en Realidad Aumentada"',
                'Se abre la cámara — apunta al suelo y coloca el objeto en tu cuarto', isDark),
            _tutorialStep('4', Icons.pinch_rounded,
                'En AR: pellizca para cambiar el tamaño',
                'El objeto queda anclado en el suelo real mientras te mueves', isDark),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('ar_viewer_tutorial_seen', true);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.moduleColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('¡Entendido!',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tutorialStep(
      String step, IconData icon, String title, String desc, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 34, height: 34,
          decoration: BoxDecoration(
            color: widget.moduleColor.withOpacity(0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text(step,
                style: TextStyle(
                    color: widget.moduleColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 14)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.white
                            : AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(desc,
                    style: AppTextStyles.bodySmall.copyWith(
                        color: isDark
                            ? Colors.white54
                            : AppColors.textSecondary,
                        fontSize: 11,
                        height: 1.4)),
              ]),
        ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: widget.moduleColor,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.itemContentQuechua} — 3D / RA',
                style: AppTextStyles.h3.copyWith(color: Colors.white),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                widget.itemContentSpanish,
                style: AppTextStyles.bodySmall
                    .copyWith(color: Colors.white.withOpacity(0.85)),
              ),
            ]),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline),
            onPressed: _showTutorial,
            tooltip: 'Cómo usar',
          ),
        ],
      ),
      body: Column(
        children: [
          // ── Tarjeta de palabra ───────────────────────────────
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            padding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: widget.moduleColor.withOpacity(0.3), width: 1.5),
              boxShadow: [
                BoxShadow(
                    color: widget.moduleColor.withOpacity(0.08),
                    blurRadius: 12,
                    offset: const Offset(0, 4))
              ],
            ),
            child: Row(children: [
              // Texto
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.itemContentQuechua,
                        style: TextStyle(
                            color: widget.moduleColor,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.3),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.itemContentSpanish,
                        style: TextStyle(
                            color: isDark
                                ? Colors.white70
                                : AppColors.textSecondary,
                            fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.phonetic,
                        style: TextStyle(
                            color: widget.moduleColor.withOpacity(0.7),
                            fontSize: 12,
                            fontStyle: FontStyle.italic),
                      ),
                    ]),
              ),
              // Botón audio
              if (widget.audioPath != null &&
                  widget.audioPath!.isNotEmpty)
                GestureDetector(
                  onTap: _playAudio,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 52, height: 52,
                    decoration: BoxDecoration(
                      color: _isPlayingAudio
                          ? AppColors.error.withOpacity(0.9)
                          : widget.moduleColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                            color:
                            widget.moduleColor.withOpacity(0.4),
                            blurRadius: 10,
                            offset: const Offset(0, 3))
                      ],
                    ),
                    child: Icon(
                      _isPlayingAudio
                          ? Icons.stop_rounded
                          : Icons.volume_up_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),
            ]),
          ),

          // ── Visor 3D ─────────────────────────────────────────
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF1A1A1A)
                    : const Color(0xFFF0F0F0),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: widget.moduleColor.withOpacity(0.15),
                    width: 1),
              ),
              clipBehavior: Clip.hardEdge,
              child: Stack(children: [
                // ModelViewer — visor 3D + botón AR integrado
                ModelViewer(
                  src: widget.model3dPath,
                  alt: '${widget.itemContentQuechua} — ${widget.itemContentSpanish}',
                  // AR habilitado → model-viewer muestra botón AR
                  ar: true,
                  arModes: const ['scene-viewer', 'webxr'],
                  // Controles de cámara para rotar/zoom en 3D
                  cameraControls: true,
                  autoPlay: true,        // animaciones embebidas
                  autoRotate: true,      // gira solo para mostrar el objeto
                  autoRotateDelay: 2000,
                  shadowIntensity: 1,
                  shadowSoftness: 1,
                  // Fondo transparente → usa el color del contenedor
                  backgroundColor: Colors.transparent,
                ),

                // Indicador de carga (desaparece al cargar el modelo)
                if (!_modelLoaded)
                  Positioned.fill(
                    child: Container(
                      color: isDark
                          ? const Color(0xFF1A1A1A)
                          : const Color(0xFFF0F0F0),
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.view_in_ar,
                                size: 56,
                                color:
                                widget.moduleColor.withOpacity(0.4)),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: 160,
                              child: LinearProgressIndicator(
                                valueColor: AlwaysStoppedAnimation(
                                    widget.moduleColor),
                                backgroundColor:
                                widget.moduleColor.withOpacity(0.2),
                                minHeight: 4,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text('Cargando modelo 3D…',
                                style: AppTextStyles.bodySmall.copyWith(
                                    color: isDark
                                        ? Colors.white38
                                        : AppColors.textSecondary,
                                    fontSize: 11)),
                          ]),
                    ),
                  ),
              ]),
            ),
          ),

          // ── Panel inferior ────────────────────────────────────
          Container(
            margin: const EdgeInsets.all(16),
            child: Column(children: [
              // Instrucción para el botón AR del visor
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: widget.moduleColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: widget.moduleColor.withOpacity(0.25),
                      width: 1),
                ),
                child: Row(children: [
                  Icon(Icons.info_outline,
                      color: widget.moduleColor, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Arrastra para rotar el modelo. Toca el botón AR (⬡) del visor para colocarlo en tu entorno real.',
                      style: TextStyle(
                          color: isDark
                              ? Colors.white70
                              : AppColors.textSecondary,
                          fontSize: 12,
                          height: 1.4),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}