import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/constants/image_focus.dart';
import '../../core/utils/media_cache.dart';

/// Imagen de Firebase para toda la app: se guarda en el celular la primera
/// vez (MediaCache), se recorta con el enfoque elegido en el revisor de
/// encuadre (ImageFocus) y se decodifica al tamaño en que se muestra, no a
/// 1024 px, para gastar menos memoria.
class AppNetworkImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final Color? color;
  final BlendMode? colorBlendMode;
  final Widget? placeholder;
  final Widget? errorWidget;

  const AppNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.color,
    this.colorBlendMode,
    this.placeholder,
    this.errorWidget,
  });

  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth ? constraints.maxWidth : null;
        final height = constraints.hasBoundedHeight ? constraints.maxHeight : null;
        final side = math.max(width ?? 0.0, height ?? 0.0);
        return CachedNetworkImage(
          imageUrl: url,
          cacheManager: MediaCache.instance,
          width: width,
          height: height,
          fit: fit,
          alignment: ImageFocus.alignmentFor(url),
          color: color,
          colorBlendMode: colorBlendMode,
          memCacheWidth: side > 0 ? (side * pixelRatio).round() : null,
          placeholder: (_, __) => placeholder ?? const SizedBox.shrink(),
          errorWidget: (_, __, ___) => errorWidget ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
