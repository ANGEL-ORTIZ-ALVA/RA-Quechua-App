import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/connection.dart';
import '../../../core/utils/item_audio.dart';

// ─────────────────────────────────────────────────────────────────
// ArViewScreen v35 — visor 3D inline + RA web (WebXR en Chrome)
//
// Flujo de la pantalla:
//   1. Se carga el modelo 3D en visor inline (ModelViewer, sin botón AR)
//   2. El usuario ve el objeto girar con colores y texturas reales
//   3. Botón de audio → pronunciación Quechua
//   4. Botón "Ver en Realidad Aumentada" → abre en el navegador (Chrome)
//      la página de RA publicada en GitHub Pages, que usa model-viewer
//      con WebXR (ARCore) y Scene Viewer como respaldo.
//
// Cambio v35: desde oct-nov 2026 Google Scene Viewer se cierra apenas se
// abre (falla de la app de Google). El botón AR integrado del visor
// dependía de Scene Viewer, así que se reemplazó por la RA web con WebXR.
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
  final ItemAudio _audio = ItemAudio();
  bool _modelLoaded = false;

  @override
  void initState() {
    super.initState();
    _audio.addListener(_onAudioChanged);
    Connection.refresh();
    _checkFirstTimeTutorial();

    // Audio automático al abrir
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) _playAudio(quiet: true);
    });

    // Quitar overlay de carga después de 4 segundos
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _modelLoaded = true);
    });
  }

  @override
  void dispose() {
    _audio.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────
  // AUDIO
  // ─────────────────────────────────────────────────────────────
  void _onAudioChanged() {
    if (mounted) setState(() {});
  }

  /// Reproduce o detiene el audio. Al abrir la pantalla suena solo (quiet):
  /// si en ese momento no se puede, no muestra aviso.
  Future<void> _playAudio({bool quiet = false}) async {
    final url = widget.audioPath;
    if (url == null || url.isEmpty) return;
    final played = await _audio.toggle(url);
    if (!mounted) return;
    if (!played && !quiet) ItemAudio.showUnavailable(context);
  }

  // ─────────────────────────────────────────────────────────────
  // REALIDAD AUMENTADA WEB (WebXR en Chrome)
  // Página publicada en GitHub Pages (repositorio yachay-ra).
  // ─────────────────────────────────────────────────────────────
  static const String _webArHost = 'angel-ortiz-alva.github.io';
  static const String _webArPath = '/yachay-ra/';

  Future<void> _openWebAr() async {
    await _audio.stop();

    // v36: sin internet, Chrome solo mostraría su página de error.
    if (!await Connection.refresh()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'La realidad aumentada necesita internet. Conéctate y vuelve a intentarlo.'),
      ));
      return;
    }

    // Uri.https codifica los parámetros (incluido el %2F de la URL de
    // Firebase), así la página recibe la URL del modelo intacta.
    final uri = Uri.https(_webArHost, _webArPath, {
      'src': widget.model3dPath,
      'q': widget.itemContentQuechua,
      'es': widget.itemContentSpanish,
    });

    bool opened = false;
    try {
      // externalApplication abre el navegador del teléfono (no una vista
      // interna de la app), que es donde WebXR puede usar la cámara y ARCore.
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }

    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'No se pudo abrir el navegador. Instala o actualiza Google Chrome.'),
        ),
      );
    }
  }

  // ─────────────────────────────────────────────────────────────
  // TUTORIAL (primera vez)
  // v35: clave nueva para que el tutorial actualizado se muestre una vez.
  // ─────────────────────────────────────────────────────────────
  Future<void> _checkFirstTimeTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool('ar_viewer_tutorial_v35_seen') ?? false;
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
                'Se abre en Chrome: toca "Ver en tu espacio", apunta al suelo y coloca el objeto', isDark),
            _tutorialStep('4', Icons.pinch_rounded,
                'En RA: mueve y ajusta el objeto',
                'Arrástralo con un dedo y pellizca para cambiar el tamaño. Usa Atrás para volver a la app', isDark),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('ar_viewer_tutorial_v35_seen', true);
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
                      color: _audio.isPlaying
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
                    child: _audio.isLoading
                        ? const Padding(
                      padding: EdgeInsets.all(15),
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white),
                    )
                        : Icon(
                      _audio.isPlaying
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
                // ModelViewer — visor 3D inline. La RA se abre con el botón
                // "Ver en Realidad Aumentada" del panel inferior.
                ModelViewer(
                  src: widget.model3dPath,
                  alt: '${widget.itemContentQuechua} — ${widget.itemContentSpanish}',
                  // v35: botón AR integrado desactivado (dependía de Scene
                  // Viewer, que hoy se cierra apenas se abre)
                  ar: false,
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
              // Botón de Realidad Aumentada (abre la RA web en Chrome)
              SizedBox(
                width: double.infinity,
                // v36: sin internet se apaga y vuelve solo al reconectarse.
                child: ValueListenableBuilder<bool>(
                  valueListenable: Connection.online,
                  builder: (_, online, __) => ElevatedButton.icon(
                    onPressed: online ? _openWebAr : null,
                    icon: Icon(
                        online ? Icons.view_in_ar : Icons.wifi_off_rounded),
                    label: Text(online
                        ? 'Ver en Realidad Aumentada'
                        : 'Sin internet para la RA'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: widget.moduleColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      textStyle: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Instrucción de uso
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
                      'Arrastra para rotar el modelo. Toca "Ver en Realidad Aumentada" para colocarlo en tu entorno real (se abre en Chrome).',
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
