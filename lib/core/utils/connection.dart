import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Si el celular tiene internet de verdad: que llegue a Firebase Storage, de
/// donde salen las imágenes, los audios y los modelos 3D.
///
/// [online] avisa a las pantallas que lo escuchan (con ValueListenableBuilder).
/// Mientras no hay internet y alguna pantalla escucha, se vuelve a comprobar
/// cada 5 segundos, así las opciones se reactivan solas al reconectarse.
class Connection {
  Connection._();

  static const String _host = 'firebasestorage.googleapis.com';

  static final ValueNotifier<bool> online = _OnlineNotifier();

  /// Comprueba la conexión ahora, actualiza [online] y devuelve el resultado.
  static Future<bool> refresh() async {
    final ok = await _reachable();
    online.value = ok;
    return ok;
  }

  static Future<bool> _reachable() async {
    try {
      final socket = await Socket.connect(_host, 443,
          timeout: const Duration(seconds: 3));
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// [ValueNotifier] que, mientras tiene pantallas escuchando y no hay
/// internet, vuelve a comprobar la conexión cada 5 segundos.
class _OnlineNotifier extends ValueNotifier<bool> {
  _OnlineNotifier() : super(true);

  Timer? _retry;
  int _listeners = 0;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_listeners++ == 0) {
      _retry = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!value) Connection.refresh();
      });
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (--_listeners == 0) {
      _retry?.cancel();
      _retry = null;
    }
  }
}
