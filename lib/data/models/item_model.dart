/// Modelo de Item (reemplaza WordModel en la nueva arquitectura)
/// Un item puede ser una palabra, sufijo, número, frase o regla gramatical.
/// Más flexible que WordModel para soportar todos los módulos del nivel básico.

enum ItemType {
  word,       // Palabra simple: Allqu = Perro
  suffix,     // Sufijo: -pi = en (locativo)
  number,     // Número: Chunka = 10
  phrase,     // Frase: Ñuqa llamkani = Yo trabajo
  sentence,   // Oración completa: Allquy pukllachkan wasipi
  rule,       // Regla gramatical explicativa
  conjugation,// Forma conjugada: kani, kanki, kan
}

class ItemModel {
  final int? id;
  final int lessonId;
  final ItemType itemType;

  // Contenido principal
  final String contentQuechua;  // La palabra/sufijo/número en quechua
  final String contentSpanish;  // Traducción al español
  final String phonetic;        // Transcripción fonética

  // Contenido enriquecido (opcional)
  final String? exampleQuechua; // Ej: "Wasipi kani" (para sufijos)
  final String? exampleSpanish; // Ej: "Estoy en la casa"
  final String? note;           // Nota aclaratoria adicional

  // Assets multimedia (URLs Firebase)
  final String? imagePath;
  final String? audioPath;
  final String? model3dPath;    // GLB para AR

  final int orderIndex;

  ItemModel({
    this.id,
    required this.lessonId,
    required this.itemType,
    required this.contentQuechua,
    required this.contentSpanish,
    required this.phonetic,
    this.exampleQuechua,
    this.exampleSpanish,
    this.note,
    this.imagePath,
    this.audioPath,
    this.model3dPath,
    this.orderIndex = 0,
  });

  factory ItemModel.fromMap(Map<String, dynamic> map) {
    return ItemModel(
      id: map['id'] as int?,
      lessonId: map['lesson_id'] as int,
      itemType: ItemType.values.firstWhere(
            (e) => e.name == (map['item_type'] as String),
        orElse: () => ItemType.word,
      ),
      contentQuechua: map['content_quechua'] as String,
      contentSpanish: map['content_spanish'] as String,
      phonetic: map['phonetic'] as String,
      exampleQuechua: map['example_quechua'] as String?,
      exampleSpanish: map['example_spanish'] as String?,
      note: map['note'] as String?,
      imagePath: map['image_path'] as String?,
      audioPath: map['audio_path'] as String?,
      model3dPath: map['model_3d_path'] as String?,
      orderIndex: map['order_index'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'lesson_id': lessonId,
      'item_type': itemType.name,
      'content_quechua': contentQuechua,
      'content_spanish': contentSpanish,
      'phonetic': phonetic,
      'example_quechua': exampleQuechua,
      'example_spanish': exampleSpanish,
      'note': note,
      'image_path': imagePath,
      'audio_path': audioPath,
      'model_3d_path': model3dPath,
      'order_index': orderIndex,
    };
  }

  /// Compatibilidad con pantallas que aún usan WordModel
  bool get hasImage => imagePath != null && imagePath!.isNotEmpty && imagePath!.startsWith('http');
  bool get hasAudio => audioPath != null && audioPath!.isNotEmpty && audioPath!.startsWith('http');
  bool get has3dModel => model3dPath != null && model3dPath!.isNotEmpty && model3dPath!.startsWith('http');
  bool get hasExample => exampleQuechua != null && exampleQuechua!.isNotEmpty;

  @override
  String toString() => 'ItemModel{id: $id, type: ${itemType.name}, quechua: $contentQuechua}';
}