import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Caché en el celular para las imágenes y los audios de Firebase.
///
/// El caché por defecto guarda como máximo 200 archivos: con 197 imágenes y
/// 241 audios borraría unos para guardar otros y volvería a descargarlos.
/// Este guarda hasta 1000 archivos y quita los que no se usan en 180 días:
/// cada imagen o audio se descarga cuando se abre por primera vez.
class MediaCache {
  MediaCache._();

  static final CacheManager instance = CacheManager(
    Config(
      'yachayMedia',
      stalePeriod: const Duration(days: 180),
      maxNrOfCacheObjects: 1000,
    ),
  );

  /// Ruta local del archivo de [url] (se usa para los audios).
  ///
  /// Si ya está guardado, la devuelve al instante aunque haya pasado su fecha
  /// de validez, para que suene sin internet, y lo actualiza en segundo plano.
  /// Si no está guardado, lo descarga. (getSingleFile, en cambio, vuelve a
  /// descargar un archivo vencido y sin conexión falla.)
  static Future<String> localPath(String url) async {
    final response =
    await instance.getFileStream(url).firstWhere((r) => r is FileInfo);
    return (response as FileInfo).file.path;
  }

  /// true si el archivo de [url] ya está guardado en el celular (sirve sin
  /// internet), aunque haya pasado su fecha de validez.
  static Future<bool> isSaved(String url) async =>
      await instance.getFileFromCache(url) != null;
}
