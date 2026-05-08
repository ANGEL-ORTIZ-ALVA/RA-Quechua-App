import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:ar_flutter_plugin_flutterflow/ar_flutter_plugin.dart';
import 'package:ar_flutter_plugin_flutterflow/datatypes/config_planedetection.dart';
import 'package:ar_flutter_plugin_flutterflow/datatypes/hittest_result_types.dart';
import 'package:ar_flutter_plugin_flutterflow/datatypes/node_types.dart';
import 'package:ar_flutter_plugin_flutterflow/managers/ar_anchor_manager.dart';
import 'package:ar_flutter_plugin_flutterflow/managers/ar_location_manager.dart';
import 'package:ar_flutter_plugin_flutterflow/managers/ar_object_manager.dart';
import 'package:ar_flutter_plugin_flutterflow/managers/ar_session_manager.dart';
import 'package:ar_flutter_plugin_flutterflow/models/ar_anchor.dart';
import 'package:ar_flutter_plugin_flutterflow/models/ar_hittest_result.dart';
import 'package:ar_flutter_plugin_flutterflow/models/ar_node.dart';
import 'package:vector_math/vector_math_64.dart' as vector;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';

// ─────────────────────────────────────────────────────────────────
// ArViewScreen v31 — ARCore nativo vía ar_flutter_plugin_flutterflow
//
// Cambios v31:
//   - handleTaps: true (fix tap no registrado)
//   - onPlaneOrPointTap dual: detecta plano + coloca modelo
//   - SnackBars de diagnóstico en _onPlaneTapped
//   - Debug de archivo GLB antes de colocar nodo
//   - _resetPlacement corregido (usa _arSessionManager)
// ─────────────────────────────────────────────────────────────────

enum _ArStatus {
  downloadingModel,
  initializingAr,
  detectingPlanes,
  planeFound,
  placing,
  modelPlaced,
  error,
}

class ArViewScreen extends StatefulWidget {
  final String itemContentQuechua;
  final String itemContentSpanish;
  final String phonetic;
  final String model3dPath;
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

class _ArViewScreenState extends State<ArViewScreen>
    with TickerProviderStateMixin {
  ARSessionManager? _arSessionManager;
  ARObjectManager? _arObjectManager;
  ARAnchorManager? _arAnchorManager;

  _ArStatus _status = _ArStatus.downloadingModel;
  String? _localModelFileName;
  String? _errorMessage;
  Timer? _planeDetectionTimer;

  ARNode? _currentNode;
  ARPlaneAnchor? _currentAnchor;

  double _scaleFactor = 1.0;
  static const double _minScale = 0.1;
  static const double _maxScale = 5.0;

  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlayingAudio = false;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _audioPlayer.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _isPlayingAudio = s == PlayerState.playing);
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlayingAudio = false);
    });

    _downloadModel();
    _checkFirstTimeTutorial();
  }

  @override
  void dispose() {
    _planeDetectionTimer?.cancel();
    _pulseController.dispose();
    _arSessionManager?.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────
  // DESCARGA DEL MODELO
  // ─────────────────────────────────────────────────────────────
  Future<void> _downloadModel() async {
    if (widget.model3dPath.isEmpty) {
      setState(() {
        _status = _ArStatus.error;
        _errorMessage = 'No hay modelo 3D disponible para este ítem.';
      });
      return;
    }

    setState(() {
      _status = _ArStatus.downloadingModel;
      _errorMessage = null;
    });

    try {
      final cachedFile = await DefaultCacheManager()
          .getSingleFile(widget.model3dPath)
          .timeout(const Duration(seconds: 45));

      final docsDir = await getApplicationDocumentsDirectory();
      final safeId = (widget.itemId?.toString() ??
          widget.itemContentQuechua.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_'))
          .toLowerCase();
      final fileName = 'yachay_model_$safeId.glb';
      final destFile = File('${docsDir.path}/$fileName');

      // Siempre reemplaza para asegurar que el archivo sea válido
      await cachedFile.copy(destFile.path);

      if (mounted) {
        setState(() {
          _localModelFileName = fileName;
          _status = _ArStatus.initializingAr;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = _ArStatus.error;
          _errorMessage =
          'No se pudo descargar el modelo 3D.\nVerifica tu conexión e inténtalo de nuevo.';
        });
      }
    }
  }

  // ─────────────────────────────────────────────────────────────
  // INICIALIZACIÓN DE ARCORE
  // ─────────────────────────────────────────────────────────────
  void _onARViewCreated(
      ARSessionManager arSessionManager,
      ARObjectManager arObjectManager,
      ARAnchorManager arAnchorManager,
      ARLocationManager arLocationManager,
      ) {
    _arSessionManager = arSessionManager;
    _arObjectManager = arObjectManager;
    _arAnchorManager = arAnchorManager;

    arSessionManager.onInitialize(
      showFeaturePoints: true,
      showPlanes: true,
      customPlaneTexturePath: null,
      showWorldOrigin: false,
      handleTaps: true, // CRÍTICO: false desactiva el callback de tap
    );
    arObjectManager.onInitialize();

    // Callback dual: detecta primer plano Y coloca modelo al tocar
    arSessionManager.onPlaneOrPointTap = _handleTap;
    arObjectManager.onNodeTap = _onNodeTapped;

    if (mounted) setState(() => _status = _ArStatus.detectingPlanes);

    // Timer de seguridad: muestra "listo" después de 8s
    _planeDetectionTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && _status == _ArStatus.detectingPlanes) {
        setState(() => _status = _ArStatus.planeFound);
      }
    });
  }

  // ─────────────────────────────────────────────────────────────
  // HANDLER UNIFICADO DE TAP
  // ─────────────────────────────────────────────────────────────
  void _handleTap(List<ARHitTestResult> hits) {
    // Actualizar estado si detectamos plano por primera vez
    final hasPlane = hits.any((h) => h.type == ARHitTestResultType.plane);
    if (hasPlane && _status == _ArStatus.detectingPlanes) {
      if (mounted) setState(() => _status = _ArStatus.planeFound);
    }
    _onPlaneTapped(hits);
  }

  // ─────────────────────────────────────────────────────────────
  // COLOCAR MODELO EN PLANO DETECTADO
  // ─────────────────────────────────────────────────────────────
  Future<void> _onPlaneTapped(List<ARHitTestResult> hits) async {
    if (_status == _ArStatus.placing || _status == _ArStatus.modelPlaced) return;

    // ── Diagnóstico de tap ────────────────────────────────────
    if (mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      if (hits.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sin superficie aún. Sigue moviendo el celular.'),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }
      final types = hits.map((h) => h.type.toString().split('.').last).join(', ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Superficie: $types'),
          duration: const Duration(seconds: 1),
        ),
      );
    }

    if (_localModelFileName == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Modelo aún descargando…'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    // ── Verificar que el archivo GLB existe y tiene tamaño válido ─
    final docsDir = await getApplicationDocumentsDirectory();
    final filePath = '${docsDir.path}/$_localModelFileName';
    final glbFile = File(filePath);
    final exists = await glbFile.exists();
    final sizeKb = exists ? (await glbFile.length()) ~/ 1024 : 0;

    if (!exists || sizeKb < 10) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'GLB no válido (existe=$exists, ${sizeKb}KB). Reintentando descarga…'),
            duration: const Duration(seconds: 3),
          ),
        );
        // Re-descargar y forzar reemplazo
        setState(() => _status = _ArStatus.downloadingModel);
        await _downloadModel();
      }
      return;
    }

    // ── Debug: mostrar tamaño del archivo ─────────────────────
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('GLB OK: ${sizeKb}KB — colocando modelo…'),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    setState(() => _status = _ArStatus.placing);
    await _removeCurrentModel();

    // Preferir hit de plano; si no, usar el primero disponible
    ARHitTestResult planeHit;
    try {
      planeHit = hits.firstWhere(
            (r) => r.type == ARHitTestResultType.plane,
      );
    } catch (_) {
      planeHit = hits.first;
    }

    // Crear ancla
    final anchor = ARPlaneAnchor(transformation: planeHit.worldTransform);
    final anchorAdded = await _arAnchorManager?.addAnchor(anchor);

    if (anchorAdded != true) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ancla falló. Toca sobre los puntos de la superficie.'),
            duration: Duration(seconds: 2),
          ),
        );
        setState(() => _status = _ArStatus.planeFound);
      }
      return;
    }
    _currentAnchor = anchor;

    // Crear nodo GLB
    final nodeName =
        'yachay_node_${widget.itemId ?? widget.itemContentQuechua}';
    final node = ARNode(
      name: nodeName,
      type: NodeType.webGLB,
      // GLB oficial de prueba de Google — compatible con Sceneform
      uri: 'https://github.com/KhronosGroup/glTF-Sample-Models/raw/master/2.0/Duck/glTF-Binary/Duck.glb',
      scale: vector.Vector3(0.3, 0.3, 0.3),
      rotation: vector.Vector4(0, 0, 0, 1),
      position: vector.Vector3(0, 0, 0),
    );

    final nodeAdded =
    await _arObjectManager?.addNode(node, planeAnchor: anchor);

    if (nodeAdded == true) {
      _currentNode = node;
      if (mounted) setState(() => _status = _ArStatus.modelPlaced);
      Future.delayed(
        const Duration(milliseconds: 600),
            () {
          if (mounted) _playAudio();
        },
      );
    } else {
      await _arAnchorManager?.removeAnchor(anchor);
      _currentAnchor = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Nodo falló al renderizar. GLB: $_localModelFileName (${sizeKb}KB)'),
            duration: const Duration(seconds: 4),
          ),
        );
        setState(() => _status = _ArStatus.planeFound);
      }
    }
  }

  // ─────────────────────────────────────────────────────────────
  // TAP EN NODO → AUDIO
  // ─────────────────────────────────────────────────────────────
  void _onNodeTapped(List<String> nodeNames) {
    final expectedName =
        'yachay_node_${widget.itemId ?? widget.itemContentQuechua}';
    if (nodeNames.contains(expectedName)) {
      _playAudio();
    }
  }

  // ─────────────────────────────────────────────────────────────
  // QUITAR MODELO Y ANCLA
  // ─────────────────────────────────────────────────────────────
  Future<void> _removeCurrentModel() async {
    if (_currentNode != null) {
      await _arObjectManager?.removeNode(_currentNode!);
      _currentNode = null;
    }
    if (_currentAnchor != null) {
      await _arAnchorManager?.removeAnchor(_currentAnchor!);
      _currentAnchor = null;
    }
  }

  // ─────────────────────────────────────────────────────────────
  // REINICIAR PLACEMENT
  // ─────────────────────────────────────────────────────────────
  Future<void> _resetPlacement() async {
    await _removeCurrentModel();
    if (mounted) setState(() => _status = _ArStatus.detectingPlanes);

    _planeDetectionTimer?.cancel();
    _arSessionManager?.onPlaneOrPointTap = _handleTap;

    _planeDetectionTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _status == _ArStatus.detectingPlanes) {
        setState(() => _status = _ArStatus.planeFound);
      }
    });
  }

  // ─────────────────────────────────────────────────────────────
  // ACTUALIZAR ESCALA
  // ─────────────────────────────────────────────────────────────
  Future<void> _updateScale(double newScale) async {
    if (_currentNode == null || _currentAnchor == null) return;

    await _arObjectManager?.removeNode(_currentNode!);

    final nodeName =
        'yachay_node_${widget.itemId ?? widget.itemContentQuechua}';
    final updatedNode = ARNode(
      name: nodeName,
      type: NodeType.fileSystemAppFolderGLB,
      uri: _localModelFileName!,
      scale: vector.Vector3(newScale, newScale, newScale),
      rotation: vector.Vector4(0, 0, 0, 1),
      position: vector.Vector3(0, 0, 0),
    );

    final added = await _arObjectManager?.addNode(
      updatedNode,
      planeAnchor: _currentAnchor!,
    );
    if (added == true) _currentNode = updatedNode;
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
  // TUTORIAL
  // ─────────────────────────────────────────────────────────────
  Future<void> _checkFirstTimeTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool('ar_native_tutorial_seen') ?? false;
    if (!seen && mounted) {
      Future.delayed(
        const Duration(milliseconds: 900),
            () {
          if (mounted) _showTutorial();
        },
      );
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
          24,
          12,
          24,
          24 + MediaQuery.of(ctx).padding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: widget.moduleColor.withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.view_in_ar, color: widget.moduleColor, size: 34),
            ),
            const SizedBox(height: 14),
            Text(
              'Realidad Aumentada',
              style: AppTextStyles.h3.copyWith(
                  color: isDark ? Colors.white : AppColors.textPrimary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              'ARCore detecta superficies reales en tiempo real',
              style: AppTextStyles.bodySmall.copyWith(
                  color: isDark ? Colors.white54 : AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            _tutorialStep(
              '1',
              Icons.phone_android_rounded,
              'Mueve lentamente el celular',
              'Apunta a una mesa o el suelo — verás puntos al detectar la superficie',
              isDark,
            ),
            _tutorialStep(
              '2',
              Icons.ads_click_rounded,
              'Toca sobre los puntos',
              'El modelo aparece exactamente donde tocas',
              isDark,
            ),
            _tutorialStep(
              '3',
              Icons.touch_app_rounded,
              'Toca el modelo para escuchar',
              'Se reproduce la pronunciación en Quechua al tocar el objeto',
              isDark,
            ),
            _tutorialStep(
              '4',
              Icons.straighten_rounded,
              'Ajusta el tamaño con el slider',
              'Desde muy pequeño hasta escala casi real del objeto',
              isDark,
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('ar_native_tutorial_seen', true);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.moduleColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('¡Entendido, comenzar!',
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
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: widget.moduleColor.withOpacity(0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text(
              step,
              style: TextStyle(
                  color: widget.moduleColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 14),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child:
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              title,
              style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : AppColors.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(
              desc,
              style: AppTextStyles.bodySmall.copyWith(
                  color:
                  isDark ? Colors.white54 : AppColors.textSecondary,
                  fontSize: 11,
                  height: 1.4),
            ),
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
    final hasModel = _status != _ArStatus.downloadingModel &&
        _status != _ArStatus.error;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: widget.moduleColor,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.itemContentQuechua} — RA',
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
            tooltip: 'Cómo usar AR',
          ),
        ],
      ),
      body: Stack(children: [
        // Capa base
        if (!hasModel)
          _buildPreArScreen(isDark)
        else
          ARView(
            onARViewCreated: _onARViewCreated,
            planeDetectionConfig:
            PlaneDetectionConfig.horizontalAndVertical,
          ),

        // Overlay escaneo
        if (_status == _ArStatus.detectingPlanes ||
            _status == _ArStatus.planeFound)
          _buildScanOverlay(),

        // Overlay colocando
        if (_status == _ArStatus.placing) _buildPlacingOverlay(),

        // Overlay modelo colocado
        if (_status == _ArStatus.modelPlaced) ...[
          _buildWordLabel(),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: _buildScalePanel(),
          ),
        ],
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // PANTALLA PRE-AR
  // ─────────────────────────────────────────────────────────────
  Widget _buildPreArScreen(bool isDark) {
    if (_status == _ArStatus.error) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline,
                  size: 72, color: AppColors.error.withOpacity(0.7)),
              const SizedBox(height: 20),
              Text(
                _errorMessage ?? 'Error desconocido',
                style: AppTextStyles.bodyMedium.copyWith(
                    color:
                    isDark ? Colors.white70 : AppColors.textPrimary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              ElevatedButton.icon(
                onPressed: _downloadModel,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.moduleColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.view_in_ar,
                size: 80, color: widget.moduleColor.withOpacity(0.5)),
            const SizedBox(height: 28),
            Text(
              'Preparando modelo 3D',
              style: AppTextStyles.h3.copyWith(
                  color: isDark ? Colors.white : AppColors.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              widget.itemContentQuechua,
              style: TextStyle(
                  color: widget.moduleColor,
                  fontSize: 20,
                  fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              widget.itemContentSpanish,
              style: AppTextStyles.bodySmall.copyWith(
                  color:
                  isDark ? Colors.white54 : AppColors.textSecondary),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: 220,
              child: LinearProgressIndicator(
                valueColor: AlwaysStoppedAnimation(widget.moduleColor),
                backgroundColor: widget.moduleColor.withOpacity(0.2),
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Descargando desde Firebase Storage…',
              style: AppTextStyles.bodySmall.copyWith(
                  color: isDark
                      ? Colors.white38
                      : AppColors.textSecondary,
                  fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // OVERLAY ESCANEO
  // ─────────────────────────────────────────────────────────────
  Widget _buildScanOverlay() {
    final isReady = _status == _ArStatus.planeFound;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 80,
      child: Center(
        child: AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (_, __) => AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: isReady
                  ? widget.moduleColor
                  .withOpacity(0.88 * _pulseAnimation.value)
                  : Colors.black.withOpacity(0.72),
              borderRadius: BorderRadius.circular(28),
              border: isReady
                  ? Border.all(
                  color: Colors.white.withOpacity(0.3), width: 1)
                  : null,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (!isReady)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    valueColor:
                    AlwaysStoppedAnimation(widget.moduleColor),
                    strokeWidth: 2,
                  ),
                )
              else
                const Icon(Icons.touch_app_rounded,
                    color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  isReady
                      ? '¡Toca la superficie para colocar!'
                      : 'Moviendo el celular para detectar superficies…',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // OVERLAY COLOCANDO
  // ─────────────────────────────────────────────────────────────
  Widget _buildPlacingOverlay() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 80,
      child: Center(
        child: Container(
          padding:
          const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.72),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation(widget.moduleColor),
                strokeWidth: 2,
              ),
            ),
            const SizedBox(width: 10),
            const Text('Colocando modelo…',
                style: TextStyle(color: Colors.white, fontSize: 13)),
          ]),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // ETIQUETA DE PALABRA
  // ─────────────────────────────────────────────────────────────
  Widget _buildWordLabel() {
    return Positioned(
      top: 16,
      left: 16,
      right: 16,
      child: Row(children: [
        Expanded(
          child: Container(
            padding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.70),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: widget.moduleColor.withOpacity(0.7), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.itemContentQuechua,
                  style: TextStyle(
                      color: widget.moduleColor,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.3),
                ),
                const SizedBox(height: 2),
                Text(
                  '${widget.itemContentSpanish}  ·  ${widget.phonetic}',
                  style: const TextStyle(
                      color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (widget.audioPath != null && widget.audioPath!.isNotEmpty)
          GestureDetector(
            onTap: _playAudio,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: _isPlayingAudio
                    ? AppColors.error.withOpacity(0.9)
                    : widget.moduleColor.withOpacity(0.92),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                      color: widget.moduleColor.withOpacity(0.45),
                      blurRadius: 10,
                      offset: const Offset(0, 3))
                ],
              ),
              child: Icon(
                _isPlayingAudio
                    ? Icons.stop_rounded
                    : Icons.volume_up_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: _resetPlacement,
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.65),
              shape: BoxShape.circle,
              border: Border.all(
                  color: Colors.white.withOpacity(0.3), width: 1),
            ),
            child: const Icon(Icons.refresh_rounded,
                color: Colors.white70, size: 24),
          ),
        ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // PANEL DE ESCALA
  // ─────────────────────────────────────────────────────────────
  String get _scaleLabel {
    if (_scaleFactor <= 0.07) return 'Mini';
    if (_scaleFactor >= 0.50) return 'Real';
    return '${(_scaleFactor * 100).toInt()}%';
  }

  Widget _buildScalePanel() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.78),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: widget.moduleColor.withOpacity(0.35), width: 1),
      ),
      child: Row(children: [
        Icon(Icons.straighten_rounded,
            color: widget.moduleColor, size: 18),
        const SizedBox(width: 8),
        const Text('Tamaño',
            style: TextStyle(color: Colors.white70, fontSize: 12)),
        Expanded(
          child: Slider(
            value: _scaleFactor,
            min: _minScale,
            max: _maxScale,
            divisions: 22,
            activeColor: widget.moduleColor,
            inactiveColor: widget.moduleColor.withOpacity(0.2),
            onChanged: (v) => setState(() => _scaleFactor = v),
            onChangeEnd: _updateScale,
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(
            _scaleLabel,
            style: TextStyle(
                color: widget.moduleColor,
                fontSize: 11,
                fontWeight: FontWeight.w700),
            textAlign: TextAlign.right,
          ),
        ),
      ]),
    );
  }
}