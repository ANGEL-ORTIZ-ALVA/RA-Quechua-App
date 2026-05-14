/// Modelo de Módulo — Arquitectura Option A (v24)
/// Incluye nivel (basico/intermedio/avanzado) y bloque pedagógico (A-I).
class ModuleModel {
  final int? id;
  final String name;
  final String nameQuechua;
  final String description;
  final String icon;
  final int orderIndex;
  final String imagePath;

  // Estructura pedagógica lingüística
  final String level;      // 'basico' | 'intermedio' | 'avanzado'
  final String block;      // 'A' | 'B' | 'C' | 'D' | 'E' | 'F' | 'G' | 'H' | 'I'
  final String blockName;  // 'Fundamentos' | 'Descripción y vocabulario' | etc.

  ModuleModel({
    this.id,
    required this.name,
    required this.nameQuechua,
    required this.description,
    required this.icon,
    required this.orderIndex,
    this.level = 'basico',
    this.block = 'A',
    this.blockName = '',
    this.imagePath = '',
  });

  factory ModuleModel.fromMap(Map<String, dynamic> map) {
    return ModuleModel(
      id: map['id'] as int?,
      name: map['name'] as String,
      nameQuechua: map['name_quechua'] as String,
      description: map['description'] as String,
      icon: map['icon'] as String,
      orderIndex: map['order_index'] as int,
      level: map['level'] as String? ?? 'basico',
      block: map['block'] as String? ?? 'A',
      blockName: map['block_name'] as String? ?? '',
      imagePath: map['image_path'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'name_quechua': nameQuechua,
      'description': description,
      'icon': icon,
      'order_index': orderIndex,
      'level': level,
      'block': block,
      'block_name': blockName,
      'image_path': imagePath,
    };
  }

  /// Nombre del nivel en español para mostrar en UI.
  String get levelDisplay {
    switch (level) {
      case 'intermedio': return 'Intermedio';
      case 'avanzado': return 'Avanzado';
      default: return 'Básico';
    }
  }

  /// Nombre del nivel en Quechua Chanka.
  String get levelQuechua {
    switch (level) {
      case 'intermedio': return 'Yachaq';
      case 'avanzado': return "Hamawt'a";
      default: return 'Qallariq';
    }
  }

  @override
  String toString() =>
      'ModuleModel{id: $id, name: $name, level: $level, block: $block}';
}