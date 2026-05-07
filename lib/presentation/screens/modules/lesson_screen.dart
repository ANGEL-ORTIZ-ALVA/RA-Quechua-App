import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../data/models/item_model.dart';
import '../ar_view/ar_view_screen.dart';

/// Pantalla de detalle de un ítem individual.
/// Se usa cuando el usuario toca un ítem desde ModuleScreen o LessonDetailScreen
/// para ver imagen, pronunciación, audio y modelo 3D completos.
class LessonScreen extends StatefulWidget {
  final ItemModel item;
  final Color moduleColor;

  const LessonScreen({
    super.key,
    required this.item,
    required this.moduleColor,
  });

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlayingAudio = false;

  bool get _hasModel3D =>
      widget.item.model3dPath != null && widget.item.model3dPath!.isNotEmpty;

  bool get _hasAudio =>
      widget.item.audioPath != null && widget.item.audioPath!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _setupAudioListeners();
  }

  void _setupAudioListeners() {
    _audioPlayer.onPlayerStateChanged.listen((PlayerState state) {
      if (mounted) {
        setState(() => _isPlayingAudio = state == PlayerState.playing);
      }
    });

    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlayingAudio = false);
    });
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _playAudio() async {
    final audioUrl = widget.item.audioPath;
    if (audioUrl == null || audioUrl.isEmpty) {
      _showSnackBar('Audio no disponible para este ítem', AppColors.warning);
      return;
    }

    try {
      if (_isPlayingAudio) {
        await _audioPlayer.stop();
        return;
      }
      setState(() => _isPlayingAudio = true);

      final file = await DefaultCacheManager()
          .getSingleFile(audioUrl)
          .timeout(const Duration(seconds: 10));
      await _audioPlayer.play(DeviceFileSource(file.path));
    } catch (e) {
      if (mounted) {
        setState(() => _isPlayingAudio = false);
        _showSnackBar(
          'Sin conexión. Conéctate a internet para escuchar el audio.',
          const Color(0xFF616161),
        );
      }
    }
  }

  void _openArView() {
    if (_isPlayingAudio) _audioPlayer.stop();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ArViewScreen(
          modelUrl: widget.item.model3dPath ?? '',
          wordQuechua: widget.item.contentQuechua,
          wordSpanish: widget.item.contentSpanish,
          phonetic: widget.item.phonetic,
          audioPath: widget.item.audioPath ?? '',
          itemId: widget.item.id ?? 0,
          moduleColor: widget.moduleColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: widget.moduleColor,
        foregroundColor: AppColors.textLight,
        elevation: 0,
        title: Text(
          'Detalle',
          style: AppTextStyles.h3.copyWith(color: AppColors.textLight),
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            const SizedBox(height: 24),
            _buildMainCard(isDark),
            const SizedBox(height: 16),
            _buildPhoneticCard(isDark),
            const SizedBox(height: 16),
            _buildActionButtons(),
            const SizedBox(height: 24),
            _buildInfoSection(isDark),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      decoration: BoxDecoration(
        color: widget.moduleColor,
        boxShadow: [
          BoxShadow(
            color: widget.moduleColor.withOpacity(0.3),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Text(
              widget.item.contentQuechua,
              style: AppTextStyles.h1.copyWith(
                color: AppColors.textLight,
                fontSize: 36,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              widget.item.contentSpanish,
              style: AppTextStyles.h2.copyWith(
                color: AppColors.textLight.withOpacity(0.9),
              ),
              textAlign: TextAlign.center,
            ),
            // Tipo de ítem (sufijo, frase, número, etc.)
            if (widget.item.itemType != 'word') ...[
              const SizedBox(height: 8),
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  widget.item.itemType.toUpperCase(),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMainCard(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Card(
        elevation: 4,
        color: isDark ? Theme.of(context).cardColor : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        child: Container(
          height: 260,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                widget.moduleColor.withOpacity(isDark ? 0.2 : 0.1),
                widget.moduleColor.withOpacity(isDark ? 0.1 : 0.05),
              ],
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: widget.item.imagePath != null &&
                widget.item.imagePath!.isNotEmpty
                ? CachedNetworkImage(
              imageUrl: widget.item.imagePath!,
              fit: BoxFit.cover,
              placeholder: (context, url) => Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(
                      widget.moduleColor),
                ),
              ),
              errorWidget: (context, url, error) => _buildNoImage(isDark),
            )
                : _buildNoImage(isDark),
          ),
        ),
      ),
    );
  }

  Widget _buildNoImage(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_outlined,
              size: 80, color: widget.moduleColor.withOpacity(0.4)),
          const SizedBox(height: 12),
          Text(
            'Imagen no disponible',
            style: AppTextStyles.bodyMedium.copyWith(
              color: isDark ? Colors.white38 : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneticCard(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Card(
        elevation: 2,
        color: isDark ? Theme.of(context).cardColor : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.record_voice_over,
                  color: widget.moduleColor, size: 28),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pronunciación',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: isDark
                            ? Colors.white54
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.item.phonetic,
                      style: AppTextStyles.h3.copyWith(
                        color: widget.moduleColor,
                      ),
                    ),
                  ],
                ),
              ),
              // Mini botón de audio
              GestureDetector(
                onTap: _hasAudio ? _playAudio : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _isPlayingAudio
                        ? widget.moduleColor
                        : widget.moduleColor.withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isPlayingAudio
                        ? Icons.stop_rounded
                        : Icons.volume_up_rounded,
                    color: _isPlayingAudio
                        ? AppColors.textLight
                        : widget.moduleColor,
                    size: 24,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              onPressed: _hasAudio ? _playAudio : null,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  _isPlayingAudio ? Icons.stop_rounded : Icons.volume_up,
                  key: ValueKey<bool>(_isPlayingAudio),
                ),
              ),
              label: Text(_isPlayingAudio ? 'Detener' : 'Escuchar'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _isPlayingAudio
                    ? AppColors.error.withOpacity(0.9)
                    : widget.moduleColor,
                foregroundColor: AppColors.textLight,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          if (_hasModel3D) ...[
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _openArView,
                icon: const Icon(Icons.view_in_ar),
                label: const Text('Ver en RA'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.textLight,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoSection(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sobre este ítem',
            style: AppTextStyles.h3.copyWith(
              color: isDark ? Colors.white : null,
            ),
          ),
          const SizedBox(height: 12),
          _buildInfoItem(
            icon: Icons.translate,
            title: 'Quechua Chanka',
            content: widget.item.contentQuechua,
            isDark: isDark,
          ),
          const SizedBox(height: 8),
          _buildInfoItem(
            icon: Icons.language,
            title: 'Español',
            content: widget.item.contentSpanish,
            isDark: isDark,
          ),
          const SizedBox(height: 8),
          _buildInfoItem(
            icon: Icons.text_fields,
            title: 'Pronunciación fonética',
            content: widget.item.phonetic,
            isDark: isDark,
          ),
          // Ejemplo si existe
          if (widget.item.exampleQuechua != null &&
              widget.item.exampleQuechua!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildInfoItem(
              icon: Icons.format_quote,
              title: 'Ejemplo',
              content:
              '${widget.item.exampleQuechua}\n${widget.item.exampleSpanish ?? ''}',
              isDark: isDark,
            ),
          ],
          // Nota si existe
          if (widget.item.note != null && widget.item.note!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildInfoItem(
              icon: Icons.lightbulb_outline,
              title: 'Nota',
              content: widget.item.note!,
              isDark: isDark,
            ),
          ],
          const SizedBox(height: 16),
          // Info box
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: widget.moduleColor.withOpacity(isDark ? 0.15 : 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: widget.moduleColor.withOpacity(0.3),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline,
                    color: widget.moduleColor, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _hasModel3D
                        ? 'Presiona "Escuchar" para oír la pronunciación en quechua. '
                        'Presiona "Ver en RA" para explorar el modelo 3D con realidad aumentada.'
                        : 'Presiona "Escuchar" para oír la pronunciación en quechua.',
                    style: AppTextStyles.bodySmall.copyWith(
                      color:
                      isDark ? Colors.white70 : AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem({
    required IconData icon,
    required String title,
    required String content,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Theme.of(context).cardColor : AppColors.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: widget.moduleColor, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.bodySmall.copyWith(
                    color:
                    isDark ? Colors.white54 : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  content,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showSnackBar(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}