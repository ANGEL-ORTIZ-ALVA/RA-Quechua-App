import 'package:flutter/widgets.dart';

/// Enfoque vertical de cada imagen de Firebase cuando se recorta para llenar
/// su caja (BoxFit.cover): -1 muestra la parte de arriba, 0 el centro y 1 la
/// parte de abajo. Valores elegidos con el revisor de encuadre (cajas
/// "altas"), por ruta de Storage. Las imágenes que no están aquí se centran.
class ImageFocus {
  ImageFocus._();

  static const Map<String, double> _byPath = {
    "images/Vocales/portada vocales.jpg": -0.05,
    "images/Pronombres/portada.jpg": 0.35,
    "images/verbos/portada.jpg": 0.5,
    "images/Colores/portada.jpg": 0.8,
    "images/animales/portada.jpg": 0.2,
    "images/Saludos y Cortesía/portada.jpg": -0.5,
    "images/presente continuo/portada.jpg": -0.5,
    "images/adjetivos/portada.jpg": -0.9,
    "images/posesion/portada.jpg": -0.35,
    "images/Formación de palabras/portada.jpg": 0.5,
    "images/Numeros/Basicos/del 20 al 90/portada-avanzado.jpg": 0.3,
    "images/Meses y tiempo/portada.jpg": -0.1,
    "images/Estados de animo/portada.jpg": -0.6,
    "images/Interjecciones/portada.jpg": -0.25,
    "images/Preguntas basicas/portada.jpg": -0.55,
    "images/Palabras prestadas/portada.jpg": 0.3,
    "images/Tiempo futuro/portada.jpg": 0.35,
    "images/Imayna-como/portada.jpg": -0.5,
    "images/Vocales/A.jpg": 0.55,
    "images/Vocales/I.jpg": -0.5,
    "images/Vocales/U.jpg": -0.5,
    "images/familia/Charango.jpg": -0.5,
    "images/Abecedario/M.jpg": 0.4,
    "images/Abecedario/Ñ.jpg": -0.85,
    "images/animales/Pajaro.jpg": 0.2,
    "images/naturaleza/Piedra.jpg": 0.6,
    "images/naturaleza/Árbol.jpg": -0.9,
    "images/Pronombres/tu.jpg": -0.5,
    "images/Pronombres/elElla.jpg": -0.5,
    "images/Pronombres/nosotros-Incluido.jpg": 0.5,
    "images/Pronombres/nosotros-excluido.jpg": 1,
    "images/verbos/hablar.jpg": -0.5,
    "images/verbos/beber.jpg": -0.5,
    "images/verbos/jugar.jpg": 1,
    "images/verbos/bailar.jpg": -0.5,
    "images/verbos/cocinar.jpg": -0.1,
    "images/animales/Perro.jpg": -1,
    "images/animales/Alpaca.jpg": -0.15,
    "images/animales/Cóndor.jpg": -0.4,
    "images/animales/Oveja.jpg": -0.2,
    "images/animales/Vaca.jpg": 1,
    "images/animales/Gallina.jpg": 0.75,
    "images/naturaleza/Sol.jpg": -0.15,
    "images/naturaleza/Viento.jpg": -1,
    "images/familia/Bolsa.jpg": -1,
    "images/familia/Corona andina.jpg": -0.25,
    "images/Numeros/Huk.jpg": -1,
    "images/Numeros/Iskay.jpg": -1,
    "images/Numeros/Kimsa.jpg": -1,
    "images/Numeros/Tawa.jpg": -1,
    "images/Numeros/Pichqa.jpg": -1,
    "images/Numeros/Suqta.jpg": -1,
    "images/Numeros/Qanchis.jpg": -1,
    "images/Numeros/Pusaq.jpg": -1,
    "images/Numeros/Isqun.jpg": -1,
    "images/Numeros/Basicos/del 11 al 19/13.jpg": -1,
    "images/Numeros/Basicos/del 11 al 19/17.jpg": -0.5,
    "images/Saludos y Cortesía/Allin tuta.jpg": -1,
    "images/Saludos y Cortesía/Imaynalla kachkanki.jpg": 0.5,
    "images/Saludos y Cortesía/Allillanmi.jpg": -1,
    "images/presente continuo/chkan.jpg": 0.5,
    "images/adjetivos/wira.jpg": 0.5,
    "images/adjetivos/Misk'i.jpg": 0.25,
    "images/adjetivos/Sasa.jpg": 0.5,
    "images/posesion/pa.jpg": 0.5,
    "images/Ubicación/manta.jpg": 0.5,
    "images/Ubicación/man.jpg": 0.5,
    "images/Ubicación/kama.jpg": 1,
    "images/Formación de palabras/kuna.jpg": 0.5,
    "images/Formación de palabras/cha.jpg": 0.75,
    "images/Numeros/Basicos/del 20 al 90/20.jpg": -0.75,
    "images/Numeros/Basicos/del 20 al 90/30.jpg": -0.25,
    "images/Numeros/Basicos/del 20 al 90/40.jpg": -0.5,
    "images/Numeros/Basicos/del 20 al 90/50.jpg": -0.5,
    "images/Numeros/Basicos/del 20 al 90/60.jpg": -0.5,
    "images/Numeros/Basicos/del 20 al 90/90.jpg": -0.75,
    "images/Numeros/Basicos/centenas y miles/10000.jpg": -1,
    "images/espacio y posición/Uku.jpg": -0.25,
    "images/espacio y posición/Qipa.jpg": 0.5,
    "images/espacio y posición/Qaylla.jpg": 0.5,
    "images/espacio y posición/Karu.jpg": 1,
    "images/espacio y posición/Ñawpallata riy.jpg": 1,
    "images/espacio y posición/Kutimuy.jpg": 1,
    "images/Meses y tiempo/Qayna p'unchaw.jpg": 1,
    "images/Estados de animo/Kusiy.jpg": -0.5,
    "images/Estados de animo/Llaki.jpg": 1,
    "images/Estados de animo/Phiña.jpg": -0.5,
    "images/Estados de animo/Sayaylla.jpg": 0.5,
    "images/Interjecciones/Achakaw.jpg": 0.45,
    "images/Interjecciones/Ananaw.jpg": -0.5,
    "images/Interjecciones/Atataw.jpg": 0.25,
    "images/Interjecciones/Arí.jpg": 0.75,
    "images/Interjecciones/Manan.jpg": -0.5,
    "images/Preguntas basicas/Maypi.jpg": -0.4,
    "images/Preguntas basicas/Imayna.jpg": -0.75,
    "images/Preguntas basicas/Imaq.jpg": -0.75,
    "images/Palabras prestadas/Puma.jpg": 0.5,
    "images/Palabras prestadas/Karpa.jpg": 1,
    "images/Palabras prestadas/Autoy.jpg": 1,
    "images/Palabras prestadas/Celularpi.jpg": 0.9,
    "images/Palabras prestadas/Televisiónpi.jpg": 1,
    "images/Palabras prestadas/Computadorawan.jpg": 1,
    "images/Preguntas de lugar/Maymantan.jpg": 1,
    "images/Preguntas de lugar/Mayk'aqmi.jpg": 0.75,
  };

  /// Ruta de Storage de una URL de descarga de Firebase:
  /// ".../o/images%2FVocales%2FA.jpg?alt=media&token=…" → "images/Vocales/A.jpg".
  static String? pathOf(String url) {
    final start = url.indexOf('/o/');
    if (start < 0) return null;
    final end = url.indexOf('?', start);
    final encoded = url.substring(start + 3, end < 0 ? url.length : end);
    try {
      return Uri.decodeComponent(encoded);
    } catch (_) {
      return null;
    }
  }

  static Alignment alignmentFor(String url) {
    final path = pathOf(url);
    final y = path == null ? null : _byPath[path];
    return y == null ? Alignment.center : Alignment(0, y);
  }
}
