import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import 'media_cache.dart';

/// Audio de un ítem, compartido por la lección, la evaluación y la RA.
///
/// Junta en un solo lugar lo que antes estaba copiado en cada pantalla:
/// obtener el archivo (del caché o de internet), reproducir, detener y avisar
/// cuando no se puede. Mientras el audio carga, los toques extra se ignoran,
/// así tocar muchas veces seguidas no lanza varias descargas.
class ItemAudio extends ChangeNotifier {
  ItemAudio() {
    _stateSubscription = _player.onPlayerStateChanged.listen(
          (state) => _setPlaying(state == PlayerState.playing),
      onError: (Object _) {}, // audioplayers ya registra sus errores
    );
  }

  final AudioPlayer _player = AudioPlayer();
  late final StreamSubscription<PlayerState> _stateSubscription;
  bool _loading = false;
  bool _playing = false;
  bool _disposed = false;

  /// Cambia con cada reproducción y con cada stop: una carga que termina
  /// tarde (por ejemplo, después de cambiar de página) ya no suena.
  int _request = 0;

  bool get isLoading => _loading;
  bool get isPlaying => _playing;

  /// Reproduce [url], o lo detiene si ya está sonando.
  ///
  /// Devuelve false si no se pudo reproducir: sin internet y sin copia
  /// guardada en el celular. La pantalla decide si avisa con
  /// [showUnavailable].
  Future<bool> toggle(String url) async {
    if (_loading) return true;
    if (_playing) {
      await stop();
      return true;
    }
    final request = ++_request;
    _setLoading(true);
    try {
      final path = await MediaCache.localPath(url)
          .timeout(const Duration(seconds: 10));
      if (request != _request) return true; // se canceló mientras cargaba
      await _player.play(DeviceFileSource(path));
      if (request != _request) await _player.stop(); // se canceló al arrancar
      return true;
    } catch (_) {
      return request != _request; // si se canceló, no hace falta avisar
    } finally {
      if (request == _request) _setLoading(false);
    }
  }

  /// Detiene el audio y cancela una carga en curso (al cambiar de página,
  /// responder o abrir la RA).
  Future<void> stop() async {
    _request++;
    _setLoading(false);
    if (_playing) await _player.stop();
  }

  static bool _warningVisible = false;

  /// Aviso de que el audio no se pudo reproducir. Mientras se ve, los toques
  /// siguientes no agregan otro: antes cada toque dejaba un aviso en cola y
  /// seguían apareciendo uno tras otro, incluso en otras pantallas.
  static void showUnavailable(BuildContext context) {
    if (_warningVisible) return;
    _warningVisible = true;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(
      content: const Text(
          'Este audio necesita internet la primera vez. Conéctate y vuelve a intentarlo.'),
      backgroundColor: const Color(0xFF616161),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      duration: const Duration(seconds: 3),
    ))
        .closed
        .whenComplete(() => _warningVisible = false);
  }

  void _setLoading(bool value) {
    if (_disposed || _loading == value) return;
    _loading = value;
    notifyListeners();
  }

  void _setPlaying(bool value) {
    if (_disposed || _playing == value) return;
    _playing = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _request++;
    _stateSubscription.cancel();
    _player.dispose();
    super.dispose();
  }
}
