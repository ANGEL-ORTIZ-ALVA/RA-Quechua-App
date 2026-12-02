import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import '../models/lesson_model.dart';
import '../models/item_model.dart';
import '../models/lesson_progress_model.dart';
import '../models/module_model.dart';
import '../models/evaluation_model.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('quechua_app.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(
      path,
      version: 36,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  // ================================================================
  // CREAR BD DESDE CERO (instalación fresca — versión 36)
  // _populateAllModules inserta los datos en su estado final;
  // _applyItemImages y _migrateV33 completan las imágenes de ítems.
  // v36 solo corrige progreso guardado: en una BD nueva no hay nada que
  // corregir, así que _migrateV36 no se llama aquí.
  // ================================================================
  Future<void> _createDB(Database db, int version) async {
    await db.execute('PRAGMA foreign_keys = ON');

    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        avatar TEXT DEFAULT '🦙',
        level TEXT DEFAULT 'Qallariq',
        xp_total INTEGER DEFAULT 0,
        birthday TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE modules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        name_quechua TEXT NOT NULL,
        description TEXT NOT NULL,
        icon TEXT NOT NULL,
        level TEXT NOT NULL DEFAULT 'basico',
        block TEXT NOT NULL DEFAULT 'A',
        block_name TEXT NOT NULL DEFAULT '',
        order_index INTEGER NOT NULL,
        image_path TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE lessons (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        module_id INTEGER NOT NULL,
        title TEXT NOT NULL,
        title_quechua TEXT NOT NULL,
        theory TEXT NOT NULL,
        lesson_type TEXT NOT NULL DEFAULT 'vocabulary',
        order_index INTEGER NOT NULL,
        xp_reward INTEGER NOT NULL DEFAULT 10,
        FOREIGN KEY (module_id) REFERENCES modules (id)
      )
    ''');

    await db.execute('''
      CREATE TABLE items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lesson_id INTEGER NOT NULL,
        item_type TEXT NOT NULL DEFAULT 'word',
        content_quechua TEXT NOT NULL,
        content_spanish TEXT NOT NULL,
        phonetic TEXT NOT NULL,
        example_quechua TEXT,
        example_spanish TEXT,
        note TEXT,
        image_path TEXT,
        audio_path TEXT,
        model_3d_path TEXT,
        order_index INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (lesson_id) REFERENCES lessons (id)
      )
    ''');

    await db.execute('''
      CREATE TABLE exercises (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lesson_id INTEGER NOT NULL,
        exercise_type TEXT NOT NULL DEFAULT 'multipleChoice',
        question TEXT NOT NULL,
        correct_answer TEXT NOT NULL,
        options_json TEXT NOT NULL DEFAULT '[]',
        hint TEXT,
        audio_url TEXT,
        image_url TEXT,
        item_id INTEGER,
        order_index INTEGER NOT NULL DEFAULT 0,
        xp_reward INTEGER NOT NULL DEFAULT 5,
        FOREIGN KEY (lesson_id) REFERENCES lessons (id),
        FOREIGN KEY (item_id) REFERENCES items (id)
      )
    ''');

    await db.execute('''
      CREATE TABLE lesson_progress (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        lesson_id INTEGER NOT NULL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        best_score REAL NOT NULL DEFAULT 0.0,
        attempts INTEGER NOT NULL DEFAULT 0,
        stars INTEGER NOT NULL DEFAULT 0,
        xp_earned INTEGER NOT NULL DEFAULT 0,
        last_attempt TEXT,
        FOREIGN KEY (user_id) REFERENCES users (id),
        FOREIGN KEY (lesson_id) REFERENCES lessons (id),
        UNIQUE(user_id, lesson_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE evaluations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        module_id INTEGER NOT NULL,
        user_id INTEGER NOT NULL,
        correct_answers INTEGER NOT NULL,
        total_questions INTEGER NOT NULL,
        percentage REAL NOT NULL,
        completed_at TEXT NOT NULL,
        FOREIGN KEY (module_id) REFERENCES modules (id),
        FOREIGN KEY (user_id) REFERENCES users (id)
      )
    ''');

    await _populateAllModules(db);
    await _applyItemImages(db); // ← nuevo
    await _migrateV33(db);
  }

  // ================================================================
  // MIGRACIÓN DESDE VERSIONES ANTERIORES
  //
  // v35: la cadena ahora es ACUMULATIVA (if oldVersion < N).
  // Antes cada condición exigía oldVersion >= N-1, así que un salto de
  // varias versiones (ej. v31 → v34) ejecutaba solo la primera migración
  // y se saltaba el resto. Además _migrateV34 nunca estaba conectada.
  // ================================================================
  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    print('🔄 Upgrade BD: v$oldVersion → v$newVersion');

    // BD anteriores a v26: reconstrucción completa (antes el corte era v24).
    // _migrateV26 inserta M24/M25/M26 con las funciones actuales, que ya
    // incluyen image_path, y esa columna recién existe desde v32: fallaría.
    if (oldVersion < 26) {
      print('🔄 BD v$oldVersion demasiado antigua: reconstrucción completa...');
      await _dropAllTables(db);
      await _createDB(db, newVersion);
      print('✅ Reconstrucción completada (v$newVersion)');
      return;
    }
    if (oldVersion < 27) await _migrateV27(db);
    if (oldVersion < 28) await _migrateV28(db);
    if (oldVersion < 29) await _migrateV29(db);
    if (oldVersion < 30) await _migrateV30(db);
    if (oldVersion < 31) await _migrateV31(db);
    if (oldVersion < 32) await _migrateV32(db);
    if (oldVersion < 33) await _migrateV33(db);
    if (oldVersion < 34) await _migrateV34(db);
    if (oldVersion < 35) await _migrateV35(db);
    if (oldVersion < 36) await _migrateV36(db);
  }

  Future<void> _dropAllTables(Database db) async {
    final tables = [
      'lesson_progress', 'exercises', 'items', 'lessons',
      'evaluations', 'progress', 'words', 'modules', 'users'
    ];
    for (final t in tables) {
      try { await db.execute('DROP TABLE IF EXISTS $t'); } catch (_) {}
    }
  }

  // ================================================================
  // MIGRACIÓN v24 → v25
  // Histórica: desde v35 ya no se ejecuta (las BD < v26 se reconstruyen).
  // ================================================================
  // ignore: unused_element
  Future<void> _migrateV25(Database db) async {
    print('🔄 Migración v24→v25...');
    final pluralFixes = [
      {'quechua': 'Ñuqanchik', 'exQ': 'Ñuqanchik llamkanchik', 'exE': 'Nosotros trabajamos (tú incluido)'},
      {'quechua': 'Ñuqayku',   'exQ': 'Ñuqayku llamkayku',     'exE': 'Nosotros trabajamos (tú no estás incluido)'},
      {'quechua': 'Qamkuna',   'exQ': 'Qamkuna mikunkichik',    'exE': 'Ustedes comen'},
      {'quechua': 'Paykuna',   'exQ': 'Paykuna purinkun',       'exE': 'Ellos/Ellas caminan'},
    ];
    for (final fix in pluralFixes) {
      await db.rawUpdate('''
        UPDATE items SET example_quechua = ?, example_spanish = ?
        WHERE content_quechua = ?
          AND lesson_id IN (SELECT id FROM lessons WHERE title = ?)
      ''', [fix['exQ'], fix['exE'], fix['quechua'], 'Nosotros, Ustedes, Ellos']);
    }
    const newTheory = 'El verbo SER (ka-) se conjuga añadiendo terminaciones al pronombre.\n'
        'Las terminaciones personales son:\n'
        '• -ni = yo (ka-ni → kani)\n'
        '• -nki = tú (ka-nki → kanki)\n'
        '• -n = él/ella (ka-n → kan)\n'
        '• -nchik = nosotros inclusivo (ka-nchik → kanchik)\n'
        '• -nkichik = ustedes (ka-nkichik → kankichik)\n'
        '• -nku = ellos/ellas (ka-nku → kanku)\n\n'
        'Aprenderás estas terminaciones en profundidad en el módulo Verbos.';
    await db.rawUpdate('UPDATE lessons SET theory = ? WHERE title = ?',
        [newTheory, 'Verbo SER — Soy, Eres, Es']);
    final lr = await db.rawQuery('SELECT id FROM lessons WHERE title = ?',
        ['Verbo SER — Soy, Eres, Es']);
    if (lr.isNotEmpty) {
      final lid = lr.first['id'] as int;
      final ex = await db.rawQuery(
          'SELECT COUNT(*) as c FROM items WHERE lesson_id = ? AND content_quechua = ?',
          [lid, 'Ñuqanchik kanchik']);
      if ((ex.first['c'] as int) == 0) {
        for (final v in [
          {'content_quechua': 'Ñuqanchik kanchik', 'content_spanish': 'Nosotros somos (inclusivo)',
            'phonetic': 'ÑU-qan-chik KAN-chik', 'item_type': 'phrase',
            'example_quechua': 'Ñuqanchik warmikuna kanchik',
            'example_spanish': 'Nosotros somos mujeres (tú incluido)', 'order_index': 6},
          {'content_quechua': 'Qamkuna kankichik', 'content_spanish': 'Ustedes son',
            'phonetic': 'qam-KU-na kan-KI-chik', 'item_type': 'phrase',
            'example_quechua': 'Qamkuna runakunam kankichik',
            'example_spanish': 'Ustedes son personas', 'order_index': 7},
          {'content_quechua': 'Paykuna kanku', 'content_spanish': 'Ellos/Ellas son',
            'phonetic': 'pay-KU-na KAN-ku', 'item_type': 'phrase',
            'example_quechua': 'Paykuna allinkunam kanku',
            'example_spanish': 'Ellos/Ellas son buenos', 'order_index': 8},
        ]) {
          await db.insert('items', {
            'lesson_id': lid, 'item_type': v['item_type'],
            'content_quechua': v['content_quechua'], 'content_spanish': v['content_spanish'],
            'phonetic': v['phonetic'], 'example_quechua': v['example_quechua'],
            'example_spanish': v['example_spanish'], 'note': null,
            'image_path': '', 'audio_path': '', 'model_3d_path': '',
            'order_index': v['order_index'],
          });
        }
      }
    }
    print('✅ Migración v25 completada');
  }

  // ================================================================
  // MIGRACIÓN v25 → v26
  // Histórica: desde v35 ya no se ejecuta (las BD < v26 se reconstruyen).
  // ================================================================
  // ignore: unused_element
  Future<void> _migrateV26(Database db) async {
    print('🔄 Migración v25→v26...');
    await db.rawUpdate('''
      UPDATE items SET content_quechua = 'Misi', phonetic = 'MI-si', audio_path = ''
      WHERE content_quechua = 'Michi'
        AND lesson_id IN (SELECT id FROM lessons WHERE module_id = 5)
    ''');
    await db.rawUpdate('''
      UPDATE items SET example_quechua = 'Misi uchuy'
      WHERE example_quechua = 'Michi uchuy'
    ''');
    final m21 = await db.rawQuery('SELECT id FROM lessons WHERE module_id = 21 LIMIT 1');
    if (m21.isNotEmpty) {
      final lid = m21.first['id'] as int;
      final maxIdx = await db.rawQuery('SELECT MAX(order_index) as m FROM items WHERE lesson_id = ?', [lid]);
      var next = ((maxIdx.first['m'] as int?) ?? 5) + 1;
      for (final item in [
        {'content_quechua': 'Achachay!', 'content_spanish': '¡Qué frío!',
          'phonetic': 'a-CHA-chay', 'note': 'Expresión de frío intenso — muy usada en los Andes'},
        {'content_quechua': 'Alalaw!', 'content_spanish': '¡Qué frío! (muy intenso)',
          'phonetic': 'a-LA-law', 'note': 'Expresa frío extremo. Ej: Alalaw, chirím!'},
        {'content_quechua': 'Qayniy!', 'content_spanish': '¡Qué calor!',
          'phonetic': 'QAY-niy', 'note': 'Expresión de calor intenso — complemento de Achachay'},
      ]) {
        final ex = await db.rawQuery(
            'SELECT COUNT(*) as c FROM items WHERE lesson_id = ? AND content_quechua = ?',
            [lid, item['content_quechua']]);
        if ((ex.first['c'] as int) == 0) {
          await db.insert('items', {
            'lesson_id': lid, 'item_type': 'phrase',
            'content_quechua': item['content_quechua'], 'content_spanish': item['content_spanish'],
            'phonetic': item['phonetic'], 'example_quechua': null,
            'example_spanish': null, 'note': item['note'],
            'image_path': '', 'audio_path': '', 'model_3d_path': '', 'order_index': next++,
          });
        }
      }
    }
    for (final id in [1, 2, 4, 5, 6, 11, 20]) {
      await db.rawUpdate('UPDATE modules SET level = ? WHERE id = ?', ['basico', id]);
    }
    for (final id in [3, 7, 8, 9, 10, 12, 13, 17, 18, 19, 21, 22]) {
      await db.rawUpdate('UPDATE modules SET level = ? WHERE id = ?', ['intermedio', id]);
    }
    for (final id in [14, 15, 16, 23]) {
      await db.rawUpdate('UPDATE modules SET level = ? WHERE id = ?', ['avanzado', id]);
    }
    final orderMap = {
      1: 3, 2: 4, 4: 5, 5: 6, 6: 7, 11: 8, 20: 9,
      3: 10, 7: 11, 8: 12, 9: 13, 10: 14, 12: 15,
      13: 16, 17: 17, 18: 18, 19: 19, 21: 20, 22: 21,
      14: 23, 15: 24, 16: 25, 23: 26,
    };
    for (final e in orderMap.entries) {
      await db.rawUpdate('UPDATE modules SET order_index = ? WHERE id = ?', [e.value, e.key]);
    }
    if ((await db.rawQuery('SELECT COUNT(*) as c FROM modules WHERE id = 24')).first['c'] as int == 0) {
      await _insertM24(db);
    }
    if ((await db.rawQuery('SELECT COUNT(*) as c FROM modules WHERE id = 25')).first['c'] as int == 0) {
      await _insertM25(db);
    }
    if ((await db.rawQuery('SELECT COUNT(*) as c FROM modules WHERE id = 26')).first['c'] as int == 0) {
      await _insertM26(db);
    }
    print('✅ Migración v26 completada');
  }

  // ================================================================
  // MIGRACIÓN v26 → v27
  // ================================================================
  Future<void> _migrateV27(Database db) async {
    print('🔄 Migración v26→v27...');
    await db.rawUpdate('''
      UPDATE items SET phonetic = ?
      WHERE content_quechua = 'H'
        AND lesson_id IN (SELECT id FROM lessons WHERE module_id = 25)
    ''', ['h — se pronuncia como "j" suave en español (no muda como en español)']);
    await db.rawUpdate('''
      UPDATE items SET phonetic = ?, note = ?
      WHERE content_quechua = 'Q'
        AND lesson_id IN (SELECT id FROM lessons WHERE module_id = 25)
    ''', [
      'q — como "j" fuerte en español, más intensa que H (desde la úvula)',
      'La Q suena como doble-j: más fuerte que H pero en el mismo lugar',
    ]);
    await db.rawUpdate('''
      UPDATE items SET example_quechua = 'Lumu', example_spanish = 'Yuca', note = ?
      WHERE content_quechua = 'L'
        AND lesson_id IN (SELECT id FROM lessons WHERE module_id = 25)
    ''', ['L es simple — diferente de LL (que es otra letra del alfabeto)']);
    await db.rawUpdate('UPDATE modules SET icon = ? WHERE id = 25', ['sort_by_alpha']);
    final lessonVocales = await db.rawQuery('SELECT id FROM lessons WHERE module_id = 24 LIMIT 1');
    if (lessonVocales.isNotEmpty) {
      final lid = lessonVocales.first['id'] as int;
      final maxIdx = await db.rawQuery('SELECT MAX(order_index) as m FROM items WHERE lesson_id = ?', [lid]);
      var next = ((maxIdx.first['m'] as int?) ?? 2) + 1;
      for (final item in [
        {
          'content_quechua': 'E (prestada)', 'content_spanish': 'Vocal E — solo en préstamos',
          'phonetic': 'E — igual que en español', 'example_quechua': 'Iskuyla (de escuela)',
          'example_spanish': 'escuela → iskuyla (E→I en quechua puro)',
          'note': 'E no existe en Quechua Chanka puro. En quechua puro la E se convierte en I.',
          'order_index': next++,
        },
        {
          'content_quechua': 'O (prestada)', 'content_spanish': 'Vocal O — solo en préstamos',
          'phonetic': 'O — igual que en español', 'example_quechua': 'Punchu (de poncho)',
          'example_spanish': 'poncho → punchu (O→U en quechua puro)',
          'note': 'O no existe en Quechua Chanka puro. En quechua puro la O se convierte en U.',
          'order_index': next,
        },
      ]) {
        final exists = await db.rawQuery(
            'SELECT COUNT(*) as c FROM items WHERE lesson_id = ? AND content_quechua = ?',
            [lid, item['content_quechua']]);
        if ((exists.first['c'] as int) == 0) {
          await db.insert('items', {
            'lesson_id': lid, 'item_type': 'rule',
            'content_quechua': item['content_quechua'], 'content_spanish': item['content_spanish'],
            'phonetic': item['phonetic'], 'example_quechua': item['example_quechua'],
            'example_spanish': item['example_spanish'], 'note': item['note'],
            'image_path': '', 'audio_path': '', 'model_3d_path': '', 'order_index': item['order_index'],
          });
        }
      }
    }
    await db.rawUpdate('UPDATE lessons SET theory = ? WHERE module_id = 25', [
      'El alfabeto oficial del Quechua Chanka (MINEDU 2013) tiene 18 letras.\n\n'
          'NO tiene: b, c, d, e, f, g, j, o, v, x, z\n\n'
          'Letras especiales:\n'
          '• CH: un solo sonido (como en "choclo")\n'
          '• LL: un solo sonido (como en "llama") — diferente de L\n'
          '• H: suena como "j" suave en español — siempre se pronuncia\n'
          '• Q: suena como "j" fuerte en español — más intensa que H\n'
          '• W: como "hu" en "hueso"\n\n'
          'Regla de las vocales: en quechua puro solo A, I, U.\n'
          'Las palabras con E u O son préstamos del español.\n\n'
          'Sin aspiradas ni eyectivas → diferencia clave con el Quechua Cusco-Collao.',
    ]);
    print('✅ Migración v27 completada');
  }

  // ================================================================
  // MIGRACIÓN v27 → v28
  // ================================================================
  Future<void> _migrateV28(Database db) async {
    print('🔄 Migración v27→v28: Paqu (no Paqocha) — MINEDU pág. 91...');
    await db.rawUpdate(
      '''UPDATE items
         SET content_quechua = ?, content_spanish = ?, phonetic = ?, note = ?
         WHERE content_quechua = 'Paqocha'
           AND lesson_id IN (SELECT id FROM lessons WHERE module_id = 5)''',
      [
        'Paqu', 'Alpaca', 'PA-qu',
        'Paqu = alpaca (MINEDU Simi Qullqa pág. 91). Paqocha = forma diminutiva con sufijo -cha. Chanka es trivocálico: sin O en vocabulario base.',
      ],
    );
    await db.rawUpdate(
      '''UPDATE items SET example_quechua = ?, example_spanish = ?
         WHERE example_quechua = 'Paqochap llichwan' ''',
      ['Paqup millwan', 'Lana de alpaca'],
    );
    print('✅ Migración v28 completada — Paqu corregido');
  }

  // ================================================================
  // MIGRACIÓN v28 → v29
  // 1. M24 Vocales: eliminar E/O prestadas (solo A, I, U)
  // 2. M20: quitar "Fuente: Municipalidad de Lima" de la teoría
  // 3. M12 decenas: mejorar teoría con ejemplos 22, 37, 48
  // 4. M13: añadir lección de Direcciones e indicaciones
  // 5. M18: añadir lección de Los meses del año + fechas
  // ================================================================
  Future<void> _migrateV29(Database db) async {
    print('🔄 Migración v28→v29: Vocales solo A/I/U, Direcciones, Meses, Fechas...');

    // FIX 1: Eliminar E (prestada) y O (prestada) de M24 Vocales
    await db.rawDelete('''
      DELETE FROM items
      WHERE lesson_id IN (SELECT id FROM lessons WHERE module_id = 24)
        AND content_quechua IN ('E (prestada)', 'O (prestada)')
    ''');
    print('✅ FIX: E/O prestadas eliminadas de M24 — quedan solo A, I, U');

    // FIX 2: M20 teoría — quitar referencia a Municipalidad de Lima
    await db.rawUpdate(
      'UPDATE lessons SET theory = ? WHERE module_id = 20',
      ['Los saludos varían según la hora del día.'],
    );
    print('✅ FIX: Teoría M20 actualizada sin referencia externa');

    // FIX 3: M12 decenas — teoría con ejemplos 22, 37, 48
    await db.rawUpdate(
      'UPDATE lessons SET theory = ? WHERE module_id = 12 AND order_index = 1',
      [
        'Decenas: número × chunka (10)\n'
            '20 = iskay chunka · 30 = kimsa chunka\n\n'
            'Para números intermedios añade la unidad con -niyuq:\n'
            '22 = iskay chunka iskayniyuq\n'
            '37 = kimsa chunka qanchisniyuq\n'
            '48 = tawa chunka pusaqniyuq\n'
            '99 = isqun chunka isqunniyuq\n\n'
            'Regla: [decena] + [unidad + niyuq]\n'
            'El patrón es idéntico al 11-19, solo cambia la decena inicial.',
      ],
    );
    print('✅ FIX: Teoría M12 decenas mejorada con 22/37/48');

    // FIX 4: M13 — añadir lección de Direcciones e indicaciones
    final m13Lessons = await db.rawQuery(
        'SELECT COUNT(*) as c FROM lessons WHERE module_id = 13 AND order_index = 2');
    if ((m13Lessons.first['c'] as int) == 0) {
      await _insertM13DirectionsLesson(db);
      print('✅ NEW: Lección Direcciones añadida a M13');
    }

    // FIX 5: M18 — añadir lección de meses del año + fechas
    final m18Lessons = await db.rawQuery(
        'SELECT COUNT(*) as c FROM lessons WHERE module_id = 18 AND order_index = 2');
    if ((m18Lessons.first['c'] as int) == 0) {
      await _insertM18MonthsLesson(db);
      print('✅ NEW: Lección Meses del año añadida a M18');
    }

    print('✅ Migración v29 completada');
  }

  // Lección de Direcciones para M13 (order_index = 2)
  Future<void> _insertM13DirectionsLesson(Database db) async {
    final lid = await db.insert('lessons', {
      'module_id': 13,
      'title': 'Direcciones e indicaciones',
      'title_quechua': 'Lloq\'e, Paña, Ñawpaman...',
      'theory':
      'Para dar indicaciones de camino en Quechua Chanka:\n\n'
          '• Sigue recto: Ñawpallata riy\n'
          '• Gira a la izquierda: Lloq\'eman kutiy\n'
          '• Gira a la derecha: Pañaman kutiy\n'
          '• Da la vuelta / Regresa: Kutimuy\n\n'
          'El sufijo -man indica dirección (hacia):\n'
          'lloq\'e + man = lloq\'eman (hacia la izquierda)\n'
          'paña + man = pañaman (hacia la derecha)',
      'lesson_type': 'vocabulary',
      'order_index': 2,
      'xp_reward': 12,
    });
    await _insertItems(db, lid, [
      _item('Lloq\'e', 'Izquierda', 'LLOQ-e', type: 'word',
          exQ: 'Lloq\'eman kutiy', exE: 'Gira a la izquierda', img: '', aud: ''),
      _item('Paña', 'Derecha', 'PA-ña', type: 'word',
          exQ: 'Pañaman kutiy', exE: 'Gira a la derecha', img: '', aud: ''),
      _item('Ñawpallata riy', 'Sigue recto', 'ñaw-pa-LLA-ta RI-y', type: 'phrase',
          note: 'Ñawpa = adelante · -llata = directamente · riy = ve (imperativo)', img: '', aud: ''),
      _item('Kutimuy', 'Da la vuelta / Regresa', 'ku-ti-MUY', type: 'word',
          exQ: 'Kutimuy wasiman', exE: 'Regresa a la casa', img: '', aud: ''),
      _item('Haykapuy', 'Entra', 'hay-KA-puy', type: 'word',
          exQ: 'Wasipi haykapuy', exE: 'Entra en la casa', img: '', aud: ''),
      _item('Lluqsiy', 'Sal / Salir', 'LLUQ-siy', type: 'word',
          exQ: 'Wasimanta lluqsiy', exE: 'Sal de la casa', img: '', aud: ''),
      _item('Lloq\'eman kutiy', 'Gira a la izquierda', 'lloq-e-MAN ku-TIY', type: 'phrase',
          img: '', aud: ''),
      _item('Pañaman kutiy', 'Gira a la derecha', 'pa-ña-MAN ku-TIY', type: 'phrase',
          img: '', aud: ''),
    ]);
  }

  // Lección de Meses del año para M18 (order_index = 2)
  Future<void> _insertM18MonthsLesson(Database db) async {
    final lid = await db.insert('lessons', {
      'module_id': 18,
      'title': 'Los meses del año',
      'title_quechua': 'Wata killakuna',
      'theory':
      'En Quechua Chanka los meses se forman con: número + killa.\n\n'
          'Killa significa tanto "luna" como "mes" — igual que en muchas culturas '
          'antiguas que medían el tiempo por ciclos lunares.\n\n'
          'Regla: número ordinal + killa\n'
          'Huk killa = primer mes = enero\n'
          'Iskay killa = segundo mes = febrero\n\n'
          '─── Cómo decir una fecha completa ───\n'
          'Estructura: [día] + [número+killa] + [año+wata]\n\n'
          'Ejemplo — 16 de marzo de 2026:\n'
          '"Chunka suqtaniyuq, kimsa killa,\n'
          'iskay waranka iskay chunka suqtaniyuq wata"',
      'lesson_type': 'vocabulary',
      'order_index': 2,
      'xp_reward': 12,
    });
    await _insertItems(db, lid, [
      _item('Huk killa',    'Enero (1° mes)',     'HUK KI-lla',                   type: 'phrase', note: 'huk (1) + killa (mes/luna)', img: '', aud: ''),
      _item('Iskay killa',  'Febrero (2° mes)',   'IS-kay KI-lla',                 type: 'phrase', img: '', aud: ''),
      _item('Kimsa killa',  'Marzo (3° mes)',     'KIM-sa KI-lla',                 type: 'phrase', img: '', aud: ''),
      _item('Tawa killa',   'Abril (4° mes)',     'TA-wa KI-lla',                  type: 'phrase', img: '', aud: ''),
      _item('Pichqa killa', 'Mayo (5° mes)',      'PICH-qa KI-lla',                type: 'phrase', img: '', aud: ''),
      _item('Suqta killa',  'Junio (6° mes)',     'SUQ-ta KI-lla',                 type: 'phrase', img: '', aud: ''),
      _item('Qanchis killa','Julio (7° mes)',     'QAN-chis KI-lla',               type: 'phrase', img: '', aud: ''),
      _item('Pusaq killa',  'Agosto (8° mes)',    'PU-saq KI-lla',                 type: 'phrase', img: '', aud: ''),
      _item('Isqun killa',  'Septiembre (9° mes)','IS-qun KI-lla',                type: 'phrase', img: '', aud: ''),
      _item('Chunka killa', 'Octubre (10° mes)', 'CHUN-ka KI-lla',                type: 'phrase', img: '', aud: ''),
      _item('Chunka hukniyuq killa',   'Noviembre (11° mes)', 'CHUN-ka huk-ni-yuq KI-lla',   type: 'phrase', img: '', aud: ''),
      _item('Chunka iskayniyuq killa', 'Diciembre (12° mes)', 'CHUN-ka is-KAY-ni-yuq KI-lla', type: 'phrase', img: '', aud: ''),
      _item(
        'Chunka suqtaniyuq, kimsa killa, iskay waranka iskay chunka suqtaniyuq wata',
        '16 de marzo de 2026 (ejemplo de fecha completa)',
        'CHUN-ka SUQ-ta-ni-yuq · KIM-sa KI-lla · is-KAY wa-RAN-ka...',
        type: 'rule',
        note: 'Estructura de fecha: [día] + [mes en número+killa] + [año+wata].\n'
            'Día 16 = chunka suqtaniyuq\n'
            'Marzo = kimsa killa (3° mes)\n'
            '2026 = iskay waranka iskay chunka suqtaniyuq wata',
        img: '', aud: '',
      ),
    ]);
  }


  // ================================================================
  // MIGRACIÓN v29 → v30
  // Ítem de fecha larga: phrase → rule (tarjeta azul informativa)
  // ================================================================
  Future<void> _migrateV30(Database db) async {
    print("🔄 Migración v29→v30: Fecha como tarjeta rule en M18...");
    await db.rawUpdate("""
      UPDATE items SET item_type = 'rule'
      WHERE lesson_id IN (
        SELECT id FROM lessons WHERE module_id = 18 AND order_index = 2
      )
      AND content_spanish LIKE '%fecha completa%'
    """);
    print("✅ Migración v30 completada");
  }

  // ================================================================
  // MIGRACIÓN v30 → v31
  // Eliminar lección "Los meses del año" de M18.
  // Expandir nota del ítem Killa con regla de meses + fecha completa.
  // ================================================================

  // Nota expandida del ítem Killa — usada en fresh install y migración
  static const String _killaNote =
      'Killa = mes y luna a la vez — igual que en culturas antiguas que medían '
      'el tiempo por ciclos lunares.\n\n'
      'MESES: número ordinal + killa\n'
      '• Enero = Huk killa\n'
      '• Febrero = Iskay killa\n'
      '• Marzo = Kimsa killa\n'
      '• Abril = Tawa killa\n'
      '• Mayo = Pichqa killa\n'
      '• Junio = Suqta killa\n'
      '• Julio = Qanchis killa\n'
      '• Agosto = Pusaq killa\n'
      '• Septiembre = Isqun killa\n'
      '• Octubre = Chunka killa\n'
      '• Noviembre = Chunka hukniyuq killa\n'
      '• Diciembre = Chunka iskayniyuq killa\n\n'
      'FECHA COMPLETA: [día] + [mes+killa] + [año+wata]\n'
      'Ej. 16 de marzo de 2026:\n'
      '"Chunka suqtaniyuq, kimsa killa,\n'
      'iskay waranka iskay chunka suqtaniyuq wata"';

  Future<void> _migrateV31(Database db) async {
    print('🔄 Migración v30→v31: Eliminar lección meses, nota Killa expandida...');

    // 1. Eliminar la lección "Los meses del año" de M18 (order_index = 2)
    final monthsLessons = await db.rawQuery(
        'SELECT id FROM lessons WHERE module_id = 18 AND order_index = 2');
    for (final row in monthsLessons) {
      final lid = row['id'] as int;
      await db.rawDelete('DELETE FROM items WHERE lesson_id = ?', [lid]);
      await db.rawDelete('DELETE FROM lessons WHERE id = ?', [lid]);
    }
    print('✅ Lección meses eliminada de M18');

    // 2. Expandir nota del ítem Killa con lista de meses + ejemplo de fecha
    await db.rawUpdate(
      'UPDATE items SET note = ? WHERE content_quechua = ? '
          'AND lesson_id IN (SELECT id FROM lessons WHERE module_id = 18)',
      [_killaNote, 'Killa'],
    );
    print('✅ Nota Killa actualizada con meses y fecha completa');
    print('✅ Migración v31 completada');
  }
  // ================================================================
  // MIGRACIÓN v31 → v32 — image_path en modules + imágenes de ítems
  // ================================================================
  Future<void> _migrateV32(Database db) async {
    print('🔄 Migración v31→v32: image_path en módulos e ítems...');

    // 1. Nueva columna
    await db.execute(
        "ALTER TABLE modules ADD COLUMN image_path TEXT NOT NULL DEFAULT ''");

    // 2. Portadas de módulos
    final portadas = <int, String>{
      1:  'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2Fportada.jpg?alt=media&token=50e3db33-1ba4-4623-9747-8f2388c2a009',
      2:  'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fportada.jpg?alt=media&token=34e3fcd6-3231-4b49-9a87-059e3bfccf1a',
      3:  'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fpresente%20continuo%2Fportada.jpg?alt=media&token=95286276-001c-4338-b544-e3291ebb91b5',
      7:  'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fadjetivos%2Fportada.jpg?alt=media&token=e53838d3-a5d5-41ec-8cf7-4079822d3699',
      8:  'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fposesion%2Fportada.jpg?alt=media&token=0324049a-1bb4-4696-805b-85e6bfced389',
      9:  'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FUbicaci%C3%B3n%2Fportada.jpg?alt=media&token=28d0abc3-c44d-4fc1-b26f-14094258ec89',
      11: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fportada.jpg?alt=media&token=6028924e-0db5-420e-8520-b9465c8d5d2f',
      12: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2Fportada-avanzado.jpg?alt=media&token=95c5b79b-6725-43a3-8657-1fd6a8d4965e',
      13: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2Fportada.jpg?alt=media&token=b77ef194-a9ab-459e-adb4-f2389cbdd482',
      14: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20de%20lugar%2Fportada.jpg?alt=media&token=4092dca3-f432-47b8-9a96-8f932d6e9b0b',
      15: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FTiempo%20pasado%2Fportada.jpg?alt=media&token=bab75cd5-c949-4b34-b27f-add645e50770',
      16: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FTiempo%20futuro%2Fportada.jpg?alt=media&token=afc035f3-c8b6-4d04-ac26-ba4a89ef6bdf',
      17: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FDias%20y%20semanas%2Fportada.jpg?alt=media&token=55519d31-770f-4378-9f6f-ddaf00e6b997',
      18: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2Fportada.jpg?alt=media&token=d4bfc7fd-8cd4-463f-9315-bcbcb6cb93e9',
      19: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2Fportada.jpg?alt=media&token=1d6da05d-e794-4bdc-9189-a066aa012fc2',
      21: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2Fportada.jpg?alt=media&token=eeb2b0b0-d470-4599-976f-b58879c48f3f',
      22: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2Fportada.jpg?alt=media&token=a847e8e3-e046-4389-83e6-fd24d1b43c1f',
      23: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FImayna-como%2Fportada.jpg?alt=media&token=e956b6de-56df-4eea-9479-9d578cefa0ee',
      24: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FVocales%2Fportada%20vocales.jpg?alt=media&token=1b3d5e9b-ff3b-41a0-9f2b-72e43fb3e73a',
      25: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FVocales%2Fportada%20vocales.jpg?alt=media&token=1b3d5e9b-ff3b-41a0-9f2b-72e43fb3e73a',
      26: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2Fportada.jpg?alt=media&token=46073a06-c388-40f9-bedd-cd36ec1e548f',
    };
    for (final e in portadas.entries) {
      await db.rawUpdate(
          'UPDATE modules SET image_path = ? WHERE id = ?', [e.value, e.key]);
    }
    await _applyItemImages(db); // ← solo la llamada, sin consts aquí
    print('✅ Migración v32 completada');
  }
  Future<void> _applyItemImages(Database db) async {
    // 3. Imágenes de ítems ──────────────────────────────────────────
    // Vocales
    const vA = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FVocales%2FA.jpg?alt=media&token=c7c47eb7-6715-41fd-9b9e-d7c926a2e783';
    const vI = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FVocales%2FI.jpg?alt=media&token=70c8c2a1-a2ec-4986-bd3b-e0ac3fbf7b51';
    const vU = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FVocales%2FU.jpg?alt=media&token=8a23e6e9-a6cf-434c-9e3c-f7d5cc6a7c48';
    // Abecedario
    const aH  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FAbecedario%2FH.jpg?alt=media&token=0857a614-6669-40b0-b4dc-49d9f97f0295';
    const aL  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FAbecedario%2FL.jpg?alt=media&token=c0db26a0-d681-4c65-846b-472086d14d59';
    const aLL = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FAbecedario%2FLL.jpg?alt=media&token=2b57f223-e331-42b3-a03b-ec9767136450';
    const aM  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FAbecedario%2FM.jpg?alt=media&token=8951d781-6136-484b-a7b4-357f3871834d';
    const aNt = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FAbecedario%2F%C3%91.jpg?alt=media&token=ee019148-fc08-4275-bbc5-b51d940016b7';
    const aQ  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FAbecedario%2FQ.jpg?alt=media&token=93aaded0-7994-4b1c-90fb-fd37e38a58ba';
    // Pronombres
    const pTu  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2Ftu.jpg?alt=media&token=972c9dc9-409e-4bcb-90d4-c0f3d20524da';
    const pEE  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2FelElla.jpg?alt=media&token=55b0ebc0-7357-423a-8466-976d0242c612';
    const pEEs = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2FellosEllas.jpg?alt=media&token=bae80c18-5304-4a87-83fc-8e9e39f9b1f6';
    const pNI  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2Fnosotros-Incluido.jpg?alt=media&token=2670a091-fbf1-45e4-a6e8-5a763ed299f4';
    const pNE  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2Fnosotros-excluido.jpg?alt=media&token=90c7781f-7f93-48ef-9195-b1bbd9dfac40';
    const pUs  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2Fustedes.jpg?alt=media&token=d55145e0-eff2-4960-a5c4-a3bfebe90d45';
    // Verbos
    const vBailar  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fbailar.jpg?alt=media&token=2ba77949-e3fc-46e9-9112-b5d71268a80d';
    const vBeber   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fbeber.jpg?alt=media&token=c481bb31-d2c4-49c0-9803-7ab3721e5ada';
    const vCaminar = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fcaminar.jpg?alt=media&token=2127ebcb-a6c5-4414-8592-5096654f6f20';
    const vCantar  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fcantar.jpg?alt=media&token=1e5eaf3d-e13e-45d1-a6cf-7d37ae29f376';
    const vCocinar = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fcocinar.jpg?alt=media&token=d6e6272f-5f08-4ff1-9c44-f5395b7130f5';
    const vComer   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fcomer.jpg?alt=media&token=945eee68-e0a1-44c9-842b-0568bd30c0d4';
    const vDormir  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fdormir.jpg?alt=media&token=7fbaa3f8-152e-4539-9adf-15413f820fb8';
    const vHablar  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fhablar.jpg?alt=media&token=4edd1be8-73af-409e-8189-f58bdac1d0ce';
    const vJugar   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fjugar.jpg?alt=media&token=a720141e-dc05-4a9a-9a14-9fb235322fdc';
    const vChkan   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fpresente%20continuo%2Fchkan.jpg?alt=media&token=a48ee40c-66f3-47bb-80d6-badbd273dc81';
    // Adjetivos
    const adjWira    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fadjetivos%2Fwira.jpg?alt=media&token=ce716413-81ed-42f3-9366-1586a5fd0e7c';
    const adjWayra   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fadjetivos%2FWayra.jpg?alt=media&token=892a32db-f078-4d81-b64b-eed3c3e91823';
    const adjMiski   = "https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fadjetivos%2FMisk'i.jpg?alt=media&token=0b76116f-722d-4271-976b-6b861bbb4f20";
    const adjSasa    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fadjetivos%2FSasa.jpg?alt=media&token=cc30fabf-7893-4e8a-aaf0-4635b9e6763e';
    // Posesión / Ubicación / Formación
    const sfPa    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fposesion%2Fpa.jpg?alt=media&token=9fb5a5ac-e2b9-4c90-9094-fed7ce626b00';
    const sfKama  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FUbicaci%C3%B3n%2Fkama.jpg?alt=media&token=1c6401c0-5afd-4340-ba21-0ff467b6de1c';
    const sfMan   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FUbicaci%C3%B3n%2Fman.jpg?alt=media&token=1a7f7b3f-9aed-4412-a9be-49f6717c5845';
    const sfManta = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FUbicaci%C3%B3n%2Fmanta.jpg?alt=media&token=f0cdaa3b-2023-4bed-9065-88979480b0c9';
    const sfWan   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FUbicaci%C3%B3n%2Fwan.jpg?alt=media&token=c188d97a-bfe7-4155-886c-94cce2e8a2bf';
    const sfCha   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FFormaci%C3%B3n%20de%20palabras%2Fcha.jpg?alt=media&token=46dda181-8b39-4786-a303-4eda273029bd';
    const sfKuna  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FFormaci%C3%B3n%20de%20palabras%2Fkuna.jpg?alt=media&token=399c0b6b-235e-4859-8bb6-a1f85a635541';
    // Espacio y posición
    const eHawa   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FHawa.jpg?alt=media&token=4ad30dc2-4af3-4036-9eb1-76758f627d07';
    const eUku    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FUku.jpg?alt=media&token=07280091-6123-4acd-a27a-9f853b5dd594';
    const eNawpa  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2F%C3%91awpa.jpg?alt=media&token=7b4c453c-98f8-414b-bfde-e24e82125c9b';
    const eQipa   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FQipa.jpg?alt=media&token=2960f51c-ed7c-452d-b09d-26b3f9a69fbc';
    const eChawpi = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FChawpi.jpg?alt=media&token=d8d21de3-a8bf-4bcf-9e81-f271a1dfa887';
    const eQaylla = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FQaylla.jpg?alt=media&token=9b459d04-e519-44d1-bdf5-192098ea48cf';
    const eKaru   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FKaru.jpg?alt=media&token=ea97904e-3b52-4fd8-b7f9-2a3af4b1bee4';
    const eLloqe  = "https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FLloq'e.jpg?alt=media&token=c536109c-770e-48fa-a25f-84f71607b624";
    const ePana   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FPa%C3%B1a.jpg?alt=media&token=6145831f-6427-4857-96b4-938062de4df6';
    const eNawpallata = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2F%C3%91awpallata%20riy.jpg?alt=media&token=f63605b2-4670-401d-ae32-4695c9ae0a98';
    const eKutimuy    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2FKutimuy.jpg?alt=media&token=82d43dae-cd7d-40c1-bf91-632d00e28308';
    // Preguntas
    const qMaypi    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2FMaypi.jpg?alt=media&token=f6309c8c-998f-4979-a306-0fde78f3cfd6';
    const qMaymanta = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20de%20lugar%2FMaymanta.jpg?alt=media&token=900f77a8-c9fc-4c41-acc4-4101cb4cf1bc';
    const qMaymantan= 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20de%20lugar%2FMaymantan.jpg?alt=media&token=e116fa0f-a3c0-461f-9448-d29cec54c274';
    const qMaykaqmi = "https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20de%20lugar%2FMayk'aqmi.jpg?alt=media&token=b183bb43-9fd7-4649-bbe0-2f2e50ac2c8f";
    const qImataq   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2FImataq.jpg?alt=media&token=c0cb6341-b47f-4942-bcce-30fad157298f';
    const qPitaq    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2FPitaq.jpg?alt=media&token=624b603d-5ac8-47fc-a873-1cfb2da3fd09';
    const qHaykaq   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2FHaykaq.jpg?alt=media&token=5e1fdbd1-48b1-43cf-89d0-071177328217';
    const qImayna   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2FImayna.jpg?alt=media&token=8c347b57-7575-4193-8692-b05d7adef76b';
    const qImaq     = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2FImaq.jpg?alt=media&token=0d69acde-b636-4120-9288-d785db6e64c6';
    // Imayna
    const imTam  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FImayna-como%2FImaynatam.jpg?alt=media&token=73be1138-41fe-427d-b646-bbef3c83eaa0';
    const imLla  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FImaynalla%20kachkanki.jpg?alt=media&token=dd52bb11-3306-4087-bdbd-89eecc284f49';
    // Meses y tiempo
    const tQayna    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2FQayna.jpg?alt=media&token=e3e0161d-ba3b-4194-898f-f7009d8894af';
    const tKunan    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2FKunan.jpg?alt=media&token=728e8309-215d-4029-8472-a1b8598edd15';
    const tPaqarin  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2FPaqarin.jpg?alt=media&token=da7fd669-0e65-4163-b4b9-b93449c3d277';
    const tQaynaP   = "https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2FQayna%20p'unchaw.jpg?alt=media&token=d6b60f24-b8ac-4717-b909-758a232f10f1";
    const tHamuqP   = "https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2FHamuq%20p'unchaw.jpg?alt=media&token=cc31ce46-693a-4b88-ac78-54cf810fe0c5";
    const tWata     = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2FWata.jpg?alt=media&token=3b777430-f265-43d9-bd1c-cadcb84c9812';
    // Días
    const dMartes    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FDias%20y%20semanas%2FMartes.jpg?alt=media&token=85c3e271-5e54-472e-bfe6-4d8c02c57517';
    const dMiercoles = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FDias%20y%20semanas%2FMi%C3%A9rcoles.jpg?alt=media&token=09c6d7d6-2620-4597-938f-f76eeb0df2f2';
    const dJueves    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FDias%20y%20semanas%2FJueves.jpg?alt=media&token=44e152cd-b47c-4315-a690-443b53e882de';
    const dViernes   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FDias%20y%20semanas%2FViernes.jpg?alt=media&token=3ad95655-4656-4200-b08f-cc5aea0083e7';
    const dSabado    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FDias%20y%20semanas%2FS%C3%A1bado.jpg?alt=media&token=23e2c11c-1754-45d5-8e56-f127c4b966a4';
    // Estados de ánimo
    const anKusiy    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2FKusiy.jpg?alt=media&token=f872416c-94a2-4649-bf17-896e5894557b';
    const anLlaki    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2FLlaki.jpg?alt=media&token=ddefd4af-423d-48b7-b9e2-1b0ae20b4465';
    const anPhina    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2FPhi%C3%B1a.jpg?alt=media&token=21fa9292-3c21-441a-818e-c7c96d2ca613';
    const anManchay  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2FManchay.jpg?alt=media&token=6af00ba0-bb6d-48da-8b64-bfd7b6833c39';
    const anMunayn   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2FMunayniyuq.jpg?alt=media&token=c9cab619-baf8-4568-956a-ff871947f566';
    const anSayaylla = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2FSayaylla.jpg?alt=media&token=59999f5e-f79c-41dc-9ff7-c0cedb6a2d84';
    // Interjecciones
    const inAchachay = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2FAchachay.jpg?alt=media&token=f188fe3c-7a87-4f30-a3b9-3f812696a089';
    const inAchakaw  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2FAchakaw.jpg?alt=media&token=d7e42cee-4c84-4981-91a3-8b34e91ea3e6';
    const inAnanaw   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2FAnanaw.jpg?alt=media&token=d3b703a2-41fe-4e1c-ab51-c144d8f7154a';
    const inAri      = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2FAr%C3%AD.jpg?alt=media&token=9993f88b-dcd5-4e98-bd9f-69c0e2bde869';
    const inAtataw   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2FAtataw.jpg?alt=media&token=75bc21e6-a127-4684-b7e0-aabe171144a6';
    const inManan    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2FManan.jpg?alt=media&token=146c5a6a-ae84-483f-8171-bae5c45da1d6';
    const inQayniy   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2FQayniy.jpg?alt=media&token=434cd07d-96f9-44ed-8ddb-1302cab9180e';
    // Palabras prestadas
    const prPapa    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FPapa.jpg?alt=media&token=4342c35c-4c9e-439c-a0cd-9f74f0a68b99';
    const prPuma    = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FPuma.jpg?alt=media&token=e2a74200-05d4-41f4-8738-85aa1e546c91';
    const prKancha  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FKancha.jpg?alt=media&token=e71dfda4-9c42-4649-9701-68e8261a02c9';
    const prChuqllu = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FChuqllu.jpg?alt=media&token=3c290591-d36b-4eb5-b5c0-ed56620ec5a5';
    const prPalta   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FPalta.jpg?alt=media&token=aed727d8-4ca5-4104-b7aa-5cc645e0eb3d';
    const prQalata  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FQalata.jpg?alt=media&token=8bc51651-5020-41da-9635-c39f6229e315';
    const prKarpa   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FKarpa.jpg?alt=media&token=ab13e875-bb34-47c9-aec6-201c0f8558d6';
    const prAutoy   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FAutoy.jpg?alt=media&token=ff381f3f-30df-466b-808a-88eb2d7224c6';
    const prCelular = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FCelularpi.jpg?alt=media&token=bf5a324a-5368-44e5-aaaf-eda56e556253';
    const prTV      = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FTelevisi%C3%B3npi.jpg?alt=media&token=809b01c2-8d5a-4763-9061-64f39f8023ed';
    const prComput  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FComputadorawan.jpg?alt=media&token=bae280dc-768d-4fba-ab6f-91cca528ee32';
    const prHospital= 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2FHospitalman.jpg?alt=media&token=a0d44af6-fd3b-4088-b946-1fde1cbad400';
    // Reutilizadas (naturaleza / animales / familia)
    const rUrqu   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FMonta%C3%B1a.jpg?alt=media&token=903d47f0-de4d-4dfb-870a-e9acee4409cf';
    const rTika   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FFlor.jpg?alt=media&token=49b200e8-0833-498c-9c4d-fdf710401f85';
    const rRumi   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FPiedra.jpg?alt=media&token=15a202ec-e461-4b6b-aa6f-dd99f6fb4e40';
    const rMisi   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FGato.jpg?alt=media&token=05850973-8bf0-4fe7-954f-9332feddac57';
    const rAllqu  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FPerro.jpg?alt=media&token=d8157b5d-93f9-44d0-a33b-da0a1becff3c';
    const rWasi   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FCasa.jpg?alt=media&token=bd6b7ebc-866f-45e6-b635-580a0091d122';
    const rInti   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FSol.jpg?alt=media&token=5c211b42-d40c-4735-bbf5-276f7de41af5';
    const rKilla  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FLuna.jpg?alt=media&token=162d37ea-ad8c-4e74-92b3-f60cae76639b';
    const rLlama  = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FLlama.jpg?alt=media&token=6c7d9b5d-e795-47e7-a334-88764f5854bc';
    const rKuntur = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FC%C3%B3ndor.jpg?alt=media&token=9fd31aa7-b3a9-415f-a333-bc938c1efb2b';
    const rPaqu   = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FAlpaca.jpg?alt=media&token=93040399-2380-4eeb-955d-53ee1b76f520';
    // Números 11-19
    const n11='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F11.jpg?alt=media&token=83f6ffec-717f-41a7-bb08-22ccd8eb1799';
    const n12='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F12.jpg?alt=media&token=97d31f5e-e78b-4034-8515-ef006225f388';
    const n13='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F13.jpg?alt=media&token=4fcbaf36-e8da-48d4-b21f-e724dcf6baf7';
    const n14='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F14.jpg?alt=media&token=f5890330-0f81-40b9-9e76-2b7e61532395';
    const n15='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F15.jpg?alt=media&token=524b365e-f875-4201-99d5-78b2865ec2b4';
    const n16='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F16.jpg?alt=media&token=c2b730e9-0016-4cca-97dc-a4b29bb9b57b';
    const n17='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F17.jpg?alt=media&token=71a762e8-fe9d-4410-aa10-2296b527ac81';
    const n18='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F18.jpg?alt=media&token=d4bfc76c-0b78-405c-8dcb-5f24b2bab520';
    const n19='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2011%20al%2019%2F19.jpg?alt=media&token=b9b9d4e9-b03c-4ccd-898c-ac9fe1a559ad';
    // Números 20-90
    const n20='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F20.jpg?alt=media&token=88a6c44f-4587-4a73-a80e-8720e5f775ee';
    const n30='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F30.jpg?alt=media&token=0be80779-d1e2-41fd-a4ff-f5bcdcbaa9cd';
    const n40='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F40.jpg?alt=media&token=10a8d322-59df-4d0c-a853-26df523c508b';
    const n50='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F50.jpg?alt=media&token=75f57c85-7cad-4b06-b126-ca209742e0a6';
    const n60='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F60.jpg?alt=media&token=44c6f27b-a553-4fd2-a726-c289740a7494';
    const n70='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F70.jpg?alt=media&token=1f638bea-01e6-4fcc-90c9-f6105fa7ff2b';
    const n80='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F80.jpg?alt=media&token=98883282-1f8b-4d5e-bc76-ee6798fbff40';
    const n90='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2F90.jpg?alt=media&token=782c7e26-e369-4c80-aa09-0e985ea2f274';
    // Centenas y miles
    const n100  ='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fcentenas%20y%20miles%2F100.jpg?alt=media&token=17344468-9ee0-4593-b660-f4c1073b4aa7';
    const n200  ='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fcentenas%20y%20miles%2F200.jpg?alt=media&token=96f80bfd-b227-41d3-be41-7869d7803f76';
    const n500  ='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fcentenas%20y%20miles%2F500.jpg?alt=media&token=29dd0ba3-b5e0-4714-b002-0be61506bb59';
    const n1000 ='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fcentenas%20y%20miles%2F1000.jpg?alt=media&token=126357d7-12c5-431b-ad76-11973daba6d3';
    const n2000 ='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fcentenas%20y%20miles%2F2000.jpg?alt=media&token=34f55338-c8bb-4dd5-934c-0013d6707ba8';
    const n10000='https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fcentenas%20y%20miles%2F10000.jpg?alt=media&token=df891f31-8ad7-4758-9c65-7776806e1af9';
    // Helper con constraint de módulo (evita colisiones entre módulos)
    Future<void> updM(String cq, String url, int mid) => db.rawUpdate(
        'UPDATE items SET image_path = ? WHERE content_quechua = ? '
            'AND lesson_id IN (SELECT id FROM lessons WHERE module_id = ?)',
        [url, cq, mid]);
    // Helper sin constraint (filtra por image_path vacío — seguro para CQs únicos)
    Future<void> upd(String cq, String url) => db.rawUpdate(
        'UPDATE items SET image_path = ? '
            'WHERE content_quechua = ? AND (image_path IS NULL OR image_path = ?)',
        [url, cq, '']);

    // M24 Vocales
    await updM('A', vA, 24); await updM('I', vI, 24); await updM('U', vU, 24);
    // M25 Abecedario
    await updM('A', vA, 25); await updM('H', aH,  25); await updM('I', vI, 25);
    await updM('L', aL, 25); await updM('LL',aLL, 25); await updM('M', aM, 25);
    await updM('Ñ', aNt,25); await updM('Q', aQ,  25); await updM('U', vU, 25);
    // M1 Pronombres — ítems sueltos
    await updM('Ñuqa',     aNt, 1); await updM('Qam',     pTu, 1);
    await updM('Pay',      pEE, 1); await updM('Ñuqanchik',pNI, 1);
    await updM('Ñuqayku',  pNE, 1); await updM('Qamkuna', pUs, 1);
    await updM('Paykuna',  pEEs,1);
    // M1 Pronombres — frases conjugadas (lección 3)
    await updM('Ñuqa kani',        aNt, 1); await updM('Qam kanki',       pTu, 1);
    await updM('Pay kan',          pEE, 1); await updM('Ñuqanchik kanchik',pNI, 1);
    await updM('Qamkuna kankichik',pUs, 1); await updM('Paykuna kanku',    pEEs,1);
    // M2 Verbos
    await updM('Llamkay',aLL,      2); await updM('Mikuy',  vComer,  2);
    await updM('Puriy',  vCaminar, 2); await updM('Puñuy',  vDormir, 2);
    await updM('Rimay',  vHablar,  2); await updM('Upyay',  vBeber,  2);
    await updM('Pukllay',vJugar,   2); await updM('Tusuy',  vBailar, 2);
    await updM('Takiy',  vCantar,  2); await updM('Yanuy',  vCocinar,2);
    // M3 Presente continuo
    await updM('-chkan', vChkan, 3);
    // M7 Adjetivos
    await updM('Hatun',   rUrqu,    7); await updM('Uchuy',  rMisi,    7);
    await updM('Wira',    adjWira,  7); await updM('Sumaq',  rTika,    7);
    await updM("Misk'i",  adjMiski, 7); await updM('Qaqa',   rRumi,    7);
    await updM('Wayra',   adjWayra, 7); await updM('Sasa',   adjSasa,  7);
    // M8 Posesión
    await updM('-y',  rWasi, 8); await updM('-yki',rAllqu,8);
    await updM('-n',  rWasi, 8); await updM('-pa', sfPa,  8);
    // M9 Ubicación
    await updM('-pi',   rWasi,  9); await updM('-manta',sfManta,9);
    await updM('-man',  sfMan,  9); await updM('-kama', sfKama, 9);
    await updM('-wan',  sfWan,  9);
    // M10 Formación
    await updM('-kuna', sfKuna,  10); await updM('-yuq',  rWasi,   10);
    await updM('-na',   vCocinar,10); await updM('-qa',   vChkan,  10);
    await updM('-cha',  sfCha,   10);
    // M11 Del 11 al 19
    await updM('Chunka hukniyuq',    n11,11); await updM('Chunka iskayniyuq',  n12,11);
    await updM('Chunka kimsaniyuq',  n13,11); await updM('Chunka tawaniyuq',   n14,11);
    await updM('Chunka pichqaniyuq', n15,11); await updM('Chunka suqtaniyuq',  n16,11);
    await updM('Chunka qanchisniyuq',n17,11); await updM('Chunka pusaqniyuq',  n18,11);
    await updM('Chunka isqunniyuq',  n19,11);
    // M12 Decenas
    await updM('Iskay chunka',  n20,12); await updM('Kimsa chunka',  n30,12);
    await updM('Tawa chunka',   n40,12); await updM('Pichqa chunka', n50,12);
    await updM('Suqta chunka',  n60,12); await updM('Qanchis chunka',n70,12);
    await updM('Pusaq chunka',  n80,12); await updM('Isqun chunka',  n90,12);
    // M12 Centenas y miles
    await updM('Pachak',       n100,  12); await updM('Iskay pachak',  n200,  12);
    await updM('Pichqa pachak',n500,  12); await updM('Waranka',       n1000, 12);
    await updM('Iskay waranka',n2000, 12); await updM('Chunka waranka',n10000,12);
    // M13 Espacio — posición
    await updM('Hawa',  eHawa,  13); await updM('Uku',   eUku,   13);
    await updM('Ñawpa', eNawpa, 13); await updM('Qipa',  eQipa,  13);
    await updM('Chawpi',eChawpi,13); await updM('Qaylla',eQaylla,13);
    await updM('Karu',  eKaru,  13);
    // M13 Espacio — direcciones
    await updM("Lloq'e",         eLloqe,      13); await updM('Paña',           ePana,       13);
    await updM('Ñawpallata riy', eNawpallata, 13); await updM('Kutimuy',        eKutimuy,    13);
    await updM('Haykapuy',       rWasi,       13); await updM('Lluqsiy',        rWasi,       13);
    await updM("Lloq'eman kutiy",eLloqe,      13); await updM('Pañaman kutiy',  ePana,       13);
    // M14 Preguntas de lugar
    await upd('Maypi?',     qMaypi);   await upd('Maymanta?',  qMaymanta);
    await upd('Maymantan?', qMaymantan); await upd("Mayk'aqmi?", qMaykaqmi);
    // M15 + M18: Qayna y Paqarin (mismo token, ambos módulos con image_path='')
    await upd('Qayna',   tQayna);  await upd('Paqarin', tPaqarin);
    // M18 Meses y tiempo
    await updM('Kunan',         tKunan, 18); await updM("Qayna p'unchaw",tQaynaP,18);
    await updM("Hamuq p'unchaw",tHamuqP,18); await updM('Killa',        rKilla, 18);
    await updM('Wata',          tWata,  18);
    // M17 Días y semanas
    await updM('Killachaw',    rKilla,    17); await updM('Intichaw',    rInti,    17);
    await updM('Atipachaw',    dMartes,   17); await updM('Qoyllurchaw', dMiercoles,17);
    await updM('Illapachaw',   dJueves,   17); await updM("Ch'askachaw", dViernes,  17);
    await updM("K'uychichaw",  dSabado,   17);
    // M19 Emociones
    await updM('Kusiy',     anKusiy,   19); await updM('Llaki',     anLlaki,   19);
    await updM('Phiña',     anPhina,   19); await updM('Manchay',   anManchay, 19);
    await updM('Munayniyuq',anMunayn,  19); await updM('Sayaylla',  anSayaylla,19);
    // M21 Interjecciones
    await updM('Achakaw!', inAchakaw, 21); await updM('Ananaw!',  inAnanaw, 21);
    await updM('Atataw!',  inAtataw,  21); await updM('Achachay!',inAchachay,21);
    await updM('Alalaw!',  inAchachay,21); // reusa Achachay
    await updM('Qayniy!',  inQayniy,  21); await updM('Arí',      inAri,    21);
    await updM('Manan',    inManan,   21); await updM('Ari chayá!',inAri,   21);
    // M22 Preguntas básicas
    await updM('Imataq?',qImataq, 22); await updM('Pitaq?', qPitaq,  22);
    await updM('Maypi?', qMaypi,  22); await updM('Haykaq?',qHaykaq, 22);
    await updM('Imayna?',qImayna, 22); await updM('Imaq?',  qImaq,   22);
    // M23 Imayna
    await updM('Imaynatam?',  imTam,    23);
    await updM('Imaynata?',   qImayna,  23); // reusa Imayna PB
    await updM('Imaynallas?', imLla,    23);
    // M26 Palabras prestadas — quechuismos (M5 ya tiene imgs → upd con filtro vacío es seguro)
    await upd('Papa',   prPapa);  await upd('Llama',  rLlama);  await upd('Kuntur', rKuntur);
    await upd('Paqu',   rPaqu);   await upd('Puma',   prPuma);  await upd('Kancha', prKancha);
    await upd('Chuqllu',prChuqllu);await upd('Palta',  prPalta); await upd('Qalata', prQalata);
    await upd('Karpa',  prKarpa);
    // M26 Mundo moderno
    await updM('Autoy',         prAutoy,  26); await updM('Celularpi',      prCelular,26);
    await updM('Televisiónpi',  prTV,     26); await updM('Computadorawan', prComput, 26);
    await updM('Hospitalman',   prHospital,26);await updM('Allqu ✓',        rAllqu,   26);
    await updM('Misi ✓',        rMisi,    26); await updM('Wasi ✓',         rWasi,    26);
    await updM('Llamkay ✓',     aLL,      26);

    // 4. Fix nota Atipachaw (parametrizada)
    await db.rawUpdate(
        'UPDATE items SET note = ? WHERE content_quechua = ?',
        ['Atipa (victoria/triunfo) + chaw (día)', 'Atipachaw']);

    print('✅ Imágenes de ítems aplicadas');
  }

  // ================================================================
  // MIGRACIÓN v32 → v33 — imágenes de letras del abecedario
  // ================================================================
  Future<void> _migrateV33(Database db) async {
    print('🔄 Migración v32→v33: imágenes letras del abecedario...');

    const base = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/';

    final letrasImg = <String, String>{
      'CH': '${base}images%2Ffamilia%2FCharango.jpg?alt=media&token=fdcd4af7-99e6-4df7-816f-c9288bc84602',
      'K':  '${base}images%2Fnaturaleza%2FLuna.jpg?alt=media&token=162d37ea-ad8c-4e74-92b3-f60cae76639b',
      'N':  '${base}images%2Fnaturaleza%2FFuego.jpg?alt=media&token=328d11e9-2016-4aea-8eed-6f6d93481e1c',
      'P':  '${base}images%2Fanimales%2FPajaro.jpg?alt=media&token=bb473960-9604-413d-8993-8732fd421344',
      'R':  '${base}images%2Fnaturaleza%2FPiedra.jpg?alt=media&token=15a202ec-e461-4b6b-aa6f-dd99f6fb4e40',
      'S':  '${base}images%2Fnaturaleza%2F%C3%81rbol.jpg?alt=media&token=d46ee95e-3881-4714-84b0-b2b37a6e6398',
      'T':  '${base}images%2Fnaturaleza%2FFlor.jpg?alt=media&token=49b200e8-0833-498c-9c4d-fdf710401f85',
      'W':  '${base}images%2Ffamilia%2FCasa.jpg?alt=media&token=bd6b7ebc-866f-45e6-b635-580a0091d122',
      'Y':  '${base}images%2Fnaturaleza%2FAgua.jpg?alt=media&token=9fe52f30-adea-4606-afb7-b7cd15374299',
    };

    for (final e in letrasImg.entries) {
      await db.rawUpdate(
        'UPDATE items SET image_path = ? WHERE content_quechua = ? '
            'AND lesson_id IN (SELECT id FROM lessons WHERE module_id = 25)',
        [e.value, e.key],
      );
    }

    print('✅ Migración v33 completada — letras CH/K/N/P/R/S/T/W/Y con imagen');
  }

  // ================================================================
  // MIGRACIÓN v33 → v34 — portadas faltantes (idempotente)
  // ================================================================
  Future<void> _migrateV34(Database db) async {
    print('🔄 Migración v33→v34: portadas faltantes M4/M5/M6/M10/M20...');

    const base = 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/';

    final portadasFaltantes = <int, String>{
      4:  '${base}images%2FColores%2Fportada.jpg?alt=media&token=86ac6679-f21c-4d5c-bd3c-85db66f539e2',
      5:  '${base}images%2Fanimales%2Fportada.jpg?alt=media&token=65140295-1231-42cc-8306-19ed888716a8',
      6:  '${base}images%2Ffamilia%2Fportada.jpg?alt=media&token=053f4f56-b889-4ee2-8b18-ef4896c41836',
      10: '${base}images%2FFormaci%C3%B3n%20de%20palabras%2Fportada.jpg?alt=media&token=4b7ffdfb-6bf0-4984-b0c0-efaa26c4b184',
      20: '${base}images%2FSaludos%20y%20Cortes%C3%ADa%2Fportada.jpg?alt=media&token=9825642b-d66c-479e-b0a0-3787416d3a7d',
    };

    for (final e in portadasFaltantes.entries) {
      await db.rawUpdate(
        'UPDATE modules SET image_path = ? WHERE id = ? AND (image_path IS NULL OR image_path = ?)',
        [e.value, e.key, ''],
      );
    }

    print('✅ Migración v34 completada — portadas M4/M5/M6/M10/M20 corregidas');
  }

  // ================================================================
  // MIGRACIÓN v34 → v35
  // 1. Reaplica las migraciones de imágenes (todas idempotentes) para
  //    reparar dispositivos que se saltaron v33/v34 por la cadena anterior.
  //    v34 nunca estuvo conectada: ningún dispositivo la recibió por upgrade.
  // 2. Portada propia para M25 Abecedario (Q.jpg).
  // 3. Nombre de M25 en español ('Alphabet' → 'Abecedario').
  // ================================================================
  static const String _m25CoverUrl =
      'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FAbecedario%2FQ.jpg?alt=media&token=93aaded0-7994-4b1c-90fb-fd37e38a58ba';

  Future<void> _migrateV35(Database db) async {
    print('🔄 Migración v34→v35: reparación de imágenes y portada M25...');

    await _applyItemImages(db);
    await _migrateV33(db);
    await _migrateV34(db);

    await db.rawUpdate(
      'UPDATE modules SET image_path = ?, name = ? WHERE id = ?',
      [_m25CoverUrl, 'Abecedario', 25],
    );

    print('✅ Migración v35 completada — portada y nombre de M25 corregidos');
  }

  // ================================================================
  // MIGRACIÓN v35 → v36
  // M23 Imayna y M24 Vocales ya tienen evaluación (mínimo 3 ítems,
  // EvaluationScreen.minItems). Antes no la tenían y completar su lección
  // daba 3 estrellas directas. Ahora siguen la regla general: la lección
  // da 2 y la 3ª se gana aprobando la evaluación (≥ 70 %).
  // Se bajan a 2 las lecciones de esos módulos que tenían 3 sin una
  // evaluación aprobada. Idempotente.
  // ================================================================
  Future<void> _migrateV36(Database db) async {
    print('🔄 Migración v35→v36: estrellas de M23 y M24...');

    for (final moduleId in const [23, 24]) {
      final passed = await db.rawQuery(
        'SELECT 1 FROM evaluations WHERE module_id = ? AND percentage >= ? LIMIT 1',
        [moduleId, 70.0],
      );
      if (passed.isNotEmpty) continue;

      await db.rawUpdate(
        'UPDATE lesson_progress SET stars = ? WHERE stars > ? '
            'AND lesson_id IN (SELECT id FROM lessons WHERE module_id = ?)',
        [2, 2, moduleId],
      );
    }

    print('✅ Migración v36 completada — la 3ª estrella de M23/M24 viene de la evaluación');
  }

  // ================================================================
  // DATOS INICIALES: TODOS LOS MÓDULOS
  // ================================================================
  Future<void> _populateAllModules(Database db) async {
    await _populateBloqueIntro(db); // M24 Vocales, M25 Abecedario
    await _populateBloqueA(db);     // M1 Pronombres, M2 Verbos, M3 Presente continuo
    await _populateBloqueB(db);     // M4 Colores, M5 Animales, M6 Cultura, M7 Adjetivos
    await _populateBloqueC(db);     // M8 Posesión, M9 Ubicación, M10 Formación
    await _populateBloqueD(db);     // M11 Números básicos, M12 Números avanzados
    await _populateBloqueE(db);     // M13 Espacio, M14 Preguntas de lugar
    await _populateBloqueF(db);     // M15 Tiempo pasado, M16 Tiempo futuro
    await _populateBloqueG(db);     // M17 Días, M18 Meses
    await _populateBloqueH(db);     // M19 Emociones, M20 Saludos, M21 Interjecciones
    await _populateBloqueI(db);     // M22 Preguntas básicas, M23 Imayna
    await _populateBloqueJ(db);     // M26 Palabras prestadas
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE INTRO: M24 Vocales (solo A,I,U), M25 Abecedario
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueIntro(Database db) async {
    await _insertM24(db);
    await _insertM25(db);
  }

  // v29: Solo 3 ítems (A, I, U) — sin E/O prestadas
  Future<void> _insertM24(Database db) async {
    await db.insert('modules', {
      'id': 24, 'name': 'Vocales', 'name_quechua': 'Kimsa shimicha',
      'description': 'Las 3 vocales del Quechua Chanka: A, I, U',
      'icon': 'abc', 'level': 'basico', 'block': '0',
      'block_name': 'Introducción', 'order_index': 1,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FVocales%2Fportada%20vocales.jpg?alt=media&token=1b3d5e9b-ff3b-41a0-9f2b-72e43fb3e73a',
    });
    final lv = await db.insert('lessons', {
      'module_id': 24, 'title': 'Las 3 vocales del Quechua Chanka',
      'title_quechua': 'Kimsa shimicha: A, I, U',
      'theory':
      'El Quechua Chanka tiene solo 3 vocales propias: A, I, U.\n'
          'El español tiene 5 (a, e, i, o, u), pero el Quechua usa solo tres.\n\n'
          '• E y O solo aparecen en palabras prestadas del español:\n'
          '  escuela → iskuyla (E→I)\n'
          '  poncho → punchu (O→U)\n\n'
          'En Quechua Chanka puro no existen palabras con E u O.\n'
          'Esta es una diferencia clave con el Quechua Cusco-Collao.',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    // v29: solo 3 ítems — sin E/O prestadas
    await _insertItems(db, lv, [
      _item('A', 'Vocal A', 'A — abierta, como en español', type: 'rule',
          exQ: 'Allqu · Allpa · Anka', exE: 'Perro · Tierra · Águila',
          note: 'La A quechua suena igual que en español. Es la vocal más frecuente.'),
      _item('I', 'Vocal I', 'I — cerrada, como en español', type: 'rule',
          exQ: 'Inti · Iskay · Ika', exE: 'Sol · Dos · Llame',
          note: 'La I quechua nunca suena como E. Siempre es I pura.'),
      _item('U', 'Vocal U', 'U — redondeada, como en español', type: 'rule',
          exQ: 'Urqu · Uwiha · Uku', exE: 'Montaña · Oveja · Adentro',
          note: 'La U quechua nunca suena como O. Siempre es U pura.'),
    ]);
  }

  Future<void> _insertM25(Database db) async {
    await db.insert('modules', {
      'id': 25, 'name': 'Abecedario', 'name_quechua': 'Qillqa kamachiy',
      'description': 'Las 18 letras del alfabeto Quechua Chanka (MINEDU)',
      'icon': 'sort_by_alpha', 'level': 'basico', 'block': '0',
      'block_name': 'Introducción', 'order_index': 2,
      'image_path': _m25CoverUrl, // v35: portada propia (Q.jpg)
    });
    final la = await db.insert('lessons', {
      'module_id': 25, 'title': 'Las 18 letras del Quechua Chanka',
      'title_quechua': 'Chunka pusaqniyuq qillqakuna',
      'theory':
      'El alfabeto oficial del Quechua Chanka (MINEDU 2013) tiene 18 letras.\n\n'
          'NO tiene: b, c, d, e, f, g, j, o, v, x, z\n\n'
          'Letras especiales:\n'
          '• CH: un solo sonido (como en "choclo")\n'
          '• LL: un solo sonido (como en "llama") — diferente de L\n'
          '• H: suena como "j" suave en español — siempre se pronuncia\n'
          '• Q: suena como "j" fuerte en español — más intensa que H\n'
          '• W: como "hu" en "hueso"\n\n'
          'Regla de las vocales: en quechua puro solo A, I, U.\n'
          'Las palabras con E u O son préstamos del español.\n\n'
          'Sin aspiradas ni eyectivas → diferencia clave con el Quechua Cusco-Collao.',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 15,
    });
    final letters = [
      ('A',  'Vocal A',          'A',                                                           'Allqu',   'Perro',     null),
      ('CH', 'Dígrafo CH',       'ch — como en choclo',                                         'Charango', 'Charango', 'CH es un solo sonido, no C + H separados'),
      ('H',  'Letra H',          'h — se pronuncia como "j" suave en español (no muda)',        'Hatun',   'Grande',    'A diferencia del español, la H quechua SÍ se pronuncia — como "j" suave'),
      ('I',  'Vocal I',          'I',                                                           'Inti',    'Sol',       null),
      ('K',  'Letra K',          'k — como C en "casa"',                                        'Killa',   'Luna',      null),
      ('L',  'Letra L',          'l',                                                           'Lumu',    'Yuca',      'L es simple — diferente de LL (que es otra letra del alfabeto)'),
      ('LL', 'Dígrafo LL',       'll — como en llama (animal)',                                 'Llamkay', 'Trabajar',  'LL es un solo sonido distinto a L'),
      ('M',  'Letra M',          'm',                                                           'Mama',    'Madre',     null),
      ('N',  'Letra N',          'n',                                                           'Nina',    'Fuego',     null),
      ('Ñ',  'Letra Ñ',          'ñ — como en "ñoño"',                                         'Ñuqa',    'Yo',        null),
      ('P',  'Letra P',          'p',                                                           'Pisqu',   'Pájaro',    null),
      ('Q',  'Letra Q (uvular)', 'q — como "j" fuerte en español, más intensa que H',           'Qumir',   'Verde',     'La Q suena como doble-j: más fuerte que H pero en el mismo lugar'),
      ('R',  'Letra R',          'r — vibrante simple',                                        'Rumi',    'Piedra',    null),
      ('S',  'Letra S',          's',                                                           'Sacha',   'Árbol',     null),
      ('T',  'Letra T',          't',                                                           'Tika',    'Flor',      null),
      ('U',  'Vocal U',          'U',                                                           'Urqu',    'Montaña',   null),
      ('W',  'Letra W',          'w — como "hu" en hueso',                                     'Wasi',    'Casa',      'La W quechua suena como "u" semiconsonántica'),
      ('Y',  'Letra Y',          'y — como en "yo"',                                           'Yaku',    'Agua',      null),
    ];
    for (var i = 0; i < letters.length; i++) {
      final (q, e, ph, exQ, exE, note) = letters[i];
      await db.insert('items', {
        'lesson_id': la, 'item_type': 'rule',
        'content_quechua': q, 'content_spanish': e, 'phonetic': ph,
        'example_quechua': exQ, 'example_spanish': exE, 'note': note,
        'image_path': '', 'audio_path': '', 'model_3d_path': '', 'order_index': i,
      });
    }
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE A: M1 Pronombres, M2 Verbos, M3 Presente continuo
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueA(Database db) async {
    await db.insert('modules', {
      'id': 1, 'name': 'Pronombres', 'name_quechua': 'Ñuqa kani',
      'description': 'Pronombres personales y verbo SER del Quechua Chanka',
      'icon': 'person', 'level': 'basico', 'block': 'A',
      'block_name': 'Fundamentos', 'order_index': 3,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPronombres%2Fportada.jpg?alt=media&token=50e3db33-1ba4-4623-9747-8f2388c2a009',
    });
    final l1 = await db.insert('lessons', {
      'module_id': 1, 'title': 'Yo, Tú, Él/Ella', 'title_quechua': 'Ñuqa, Qam, Pay',
      'theory': 'El Quechua Chanka tiene 3 pronombres singulares. '
          'No distingue género (Pay = Él y Ella). '
          'Son la base de toda construcción gramatical.',
      'lesson_type': 'grammar', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l1, [
      _item('Ñuqa', 'Yo', 'ÑU-qa', type: 'conjugation', exQ: 'Ñuqa kani', exE: 'Yo soy'),
      _item('Qam', 'Tú', 'QAM', type: 'conjugation', exQ: 'Qam kanki', exE: 'Tú eres'),
      _item('Pay', 'Él / Ella', 'PAY', type: 'conjugation', exQ: 'Pay kan', exE: 'Él/Ella es',
          note: 'Pay no distingue género: es Él y Ella a la vez'),
    ]);
    final l2 = await db.insert('lessons', {
      'module_id': 1, 'title': 'Nosotros, Ustedes, Ellos',
      'title_quechua': 'Ñuqanchik, Qamkuna, Paykuna',
      'theory': 'El Quechua tiene DOS formas de "nosotros":\n'
          '• Ñuqanchik: incluye al oyente (nosotros incluido tú)\n'
          '• Ñuqayku: excluye al oyente (nosotros sin ti)\n'
          'Esta distinción inclusivo/exclusivo no existe en español.',
      'lesson_type': 'grammar', 'order_index': 2, 'xp_reward': 10,
    });
    await _insertItems(db, l2, [
      _item('Ñuqanchik', 'Nosotros (tú incluido)', 'ÑU-qan-chik', type: 'conjugation',
          exQ: 'Ñuqanchik llamkanchik', exE: 'Nosotros trabajamos (tú incluido)',
          note: 'Inclusivo: el oyente está incluido'),
      _item('Ñuqayku', 'Nosotros (sin ti)', 'ÑU-qay-ku', type: 'conjugation',
          exQ: 'Ñuqayku llamkayku', exE: 'Nosotros trabajamos (tú no estás incluido)',
          note: 'Exclusivo: el oyente NO está incluido'),
      _item('Qamkuna', 'Ustedes', 'qam-KU-na', type: 'conjugation',
          exQ: 'Qamkuna mikunkichik', exE: 'Ustedes comen'),
      _item('Paykuna', 'Ellos / Ellas', 'pay-KU-na', type: 'conjugation',
          exQ: 'Paykuna purinkun', exE: 'Ellos/Ellas caminan'),
    ]);
    final l3 = await db.insert('lessons', {
      'module_id': 1, 'title': 'Verbo SER — Soy, Eres, Es', 'title_quechua': 'Ka- ñiynin',
      'theory': 'El verbo SER (ka-) se conjuga añadiendo terminaciones al pronombre.\n'
          'Las terminaciones personales son:\n'
          '• -ni = yo (ka-ni → kani)\n'
          '• -nki = tú (ka-nki → kanki)\n'
          '• -n = él/ella (ka-n → kan)\n'
          '• -nchik = nosotros inclusivo (ka-nchik → kanchik)\n'
          '• -nkichik = ustedes (ka-nkichik → kankichik)\n'
          '• -nku = ellos/ellas (ka-nku → kanku)\n\n'
          'Aprenderás estas terminaciones en profundidad en el módulo Verbos.',
      'lesson_type': 'grammar', 'order_index': 3, 'xp_reward': 15,
    });
    await _insertItems(db, l3, [
      _item('Ñuqa kani', 'Yo soy', 'ÑU-qa KA-ni', type: 'phrase', exQ: 'Ñuqa Angel kani', exE: 'Yo soy Angel'),
      _item('Qam kanki', 'Tú eres', 'qam KAN-ki', type: 'phrase', exQ: 'Qam sumaqmi kanki', exE: 'Tú eres bonito/a'),
      _item('Pay kan', 'Él/Ella es', 'pay KAN', type: 'phrase', exQ: 'Pay hatun kan', exE: 'Él/Ella es grande'),
      _item('Ñuqanchik kanchik', 'Nosotros somos (inclusivo)', 'ÑU-qan-chik KAN-chik', type: 'phrase',
          exQ: 'Ñuqanchik warmikuna kanchik', exE: 'Nosotros somos mujeres (tú incluido)'),
      _item('Qamkuna kankichik', 'Ustedes son', 'qam-KU-na kan-KI-chik', type: 'phrase',
          exQ: 'Qamkuna runakunam kankichik', exE: 'Ustedes son personas'),
      _item('Paykuna kanku', 'Ellos/Ellas son', 'pay-KU-na KAN-ku', type: 'phrase',
          exQ: 'Paykuna allinkunam kanku', exE: 'Ellos/Ellas son buenos'),
    ]);

    await db.insert('modules', {
      'id': 2, 'name': 'Verbos', 'name_quechua': 'Llamkay',
      'description': 'Verbos comunes y conjugación en presente simple',
      'icon': 'directions_run', 'level': 'basico', 'block': 'A',
      'block_name': 'Fundamentos', 'order_index': 4,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fverbos%2Fportada.jpg?alt=media&token=34e3fcd6-3231-4b49-9a87-059e3bfccf1a',
    });
    final l4 = await db.insert('lessons', {
      'module_id': 2, 'title': 'Verbos esenciales', 'title_quechua': 'Llamkaykunap kallariy',
      'theory': 'En Quechua Chanka, el infinitivo termina en -y. '
          'Para conjugar, elimina la -y y añade la terminación:\n'
          '-ni (yo) · -nki (tú) · -n (él/ella)',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l4, [
      _item('Llamkay', 'Trabajar', 'LLAM-kay', type: 'word', exQ: 'Ñuqa llamkani', exE: 'Yo trabajo', img: '', aud: ''),
      _item('Mikuy',   'Comer',    'MI-kuy',   type: 'word', exQ: 'Qam mikunki',   exE: 'Tú comes',   img: '', aud: ''),
      _item('Puriy',   'Caminar',  'PU-riy',   type: 'word', exQ: 'Pay purin',     exE: 'Él/Ella camina', img: '', aud: ''),
      _item('Puñuy',   'Dormir',   'PU-ñuy',   type: 'word', exQ: 'Ñuqa puñuni',  exE: 'Yo duermo',  img: '', aud: ''),
      _item('Rimay',   'Hablar',   'RI-may',   type: 'word', exQ: 'Ñuqa rimani',  exE: 'Yo hablo',   img: '', aud: ''),
      _item('Upyay',   'Beber',    'UP-yay',   type: 'word', exQ: 'Yakuta upyani',exE: 'Bebo agua',  img: '', aud: ''),
      _item('Pukllay', 'Jugar',    'PUK-llay', type: 'word', exQ: 'Wawakuna pukllankun', exE: 'Los niños juegan', img: '', aud: ''),
      _item('Tusuy',   'Bailar',   'TU-suy',   type: 'word', exQ: 'Ñuqa tusuni',  exE: 'Yo bailo',   img: '', aud: ''),
      _item('Takiy',   'Cantar',   'TA-kiy',   type: 'word', exQ: 'Qam takinki',  exE: 'Tú cantas',  img: '', aud: ''),
      _item('Yanuy',   'Cocinar',  'YA-nuy',   type: 'word', exQ: 'Mamay yanun',  exE: 'Mi mamá cocina', img: '', aud: ''),
    ]);
    final l5 = await db.insert('lessons', {
      'module_id': 2, 'title': 'Presente simple: -ni, -nki, -n',
      'title_quechua': 'Kunan pacha: -ni, -nki, -n',
      'theory': 'Conjugación del presente simple:\n'
          '• Ñuqa → raíz + ni (llamka-ni)\n'
          '• Qam → raíz + nki (llamka-nki)\n'
          '• Pay → raíz + n (llamka-n)\n'
          '• Ñuqanchik → raíz + nchik\n'
          '• Qamkuna → raíz + nkichik\n'
          '• Paykuna → raíz + nku',
      'lesson_type': 'grammar', 'order_index': 2, 'xp_reward': 15,
    });
    await _insertItems(db, l5, [
      _item('-ni',     'Primera persona (yo)',       'ni · Ñuqa llamkani',  type: 'suffix', exQ: 'Llamkay → llamkani',  exE: 'Trabajar → Yo trabajo'),
      _item('-nki',    'Segunda persona (tú)',        'nki · Qam llamkanki', type: 'suffix', exQ: 'Mikuy → mikunki',     exE: 'Comer → Tú comes'),
      _item('-n',      'Tercera persona (él/ella)',   'n · Pay llamkan',     type: 'suffix', exQ: 'Puriy → purin',       exE: 'Caminar → Él camina'),
      _item('-nchik',  'Nosotros (inclusivo)',        'nchik',               type: 'suffix', exQ: 'Pukllaynchik',        exE: 'Nosotros jugamos (tú incluido)'),
      _item('-nkichik','Ustedes',                     'nkichik',             type: 'suffix', exQ: 'Tusunkichik',         exE: 'Ustedes bailan'),
      _item('-nku',    'Ellos/Ellas',                 'nku',                 type: 'suffix', exQ: 'Takinku',             exE: 'Ellos/Ellas cantan'),
    ]);

    await db.insert('modules', {
      'id': 3, 'name': 'Presente continuo', 'name_quechua': 'Kunanlla ruwachkan',
      'description': 'Acción en progreso: sufijo -chka',
      'icon': 'play_circle', 'level': 'intermedio', 'block': 'A',
      'block_name': 'Fundamentos', 'order_index': 10,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fpresente%20continuo%2Fportada.jpg?alt=media&token=95286276-001c-4338-b544-e3291ebb91b5',
    });
    final l6 = await db.insert('lessons', {
      'module_id': 3, 'title': 'Está haciendo: -chka', 'title_quechua': '-chkan ñiynin',
      'theory': 'El sufijo -chka indica acción en progreso (equivale a "estar + -ando").\n'
          'raíz + chka + terminación\n'
          'Ejemplo: miku + chka + n = mikuchkan (está comiendo)',
      'lesson_type': 'grammar', 'order_index': 1, 'xp_reward': 15,
    });
    await _insertItems(db, l6, [
      _item('-chkan',         'Está haciendo (él/ella)',  'chkan · Pay mikuchkan', type: 'suffix',
          exQ: 'Allquy pukllachkan', exE: 'Mi perro está jugando'),
      _item('Mikuchkani',     'Estoy comiendo',           'mi-ku-CHKA-ni',  type: 'phrase',
          exQ: 'Ñuqa mikuchkani', exE: 'Yo estoy comiendo'),
      _item('Llamkachkanki',  'Estás trabajando',         'llam-ka-CHKAN-ki',type: 'phrase',
          exQ: 'Qam llamkachkanki', exE: 'Tú estás trabajando'),
      _item('Purihchkan',     'Está caminando',           'pu-ri-CHKAN',    type: 'phrase',
          exQ: 'Pay purihchkan', exE: 'Él/Ella está caminando'),
      _item('Takichkanchik',  'Estamos cantando',         'ta-ki-CHKAN-chik',type: 'phrase',
          exQ: 'Ñuqanchik takichkanchik', exE: 'Nosotros estamos cantando'),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE B: M4 Colores, M5 Animales, M6 Cultura, M7 Adjetivos
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueB(Database db) async {
    await db.insert('modules', {
      'id': 4, 'name': 'Colores', 'name_quechua': 'Llimpikuna',
      'description': 'Colores del Quechua Chanka y su uso descriptivo',
      'icon': 'palette', 'level': 'basico', 'block': 'B',
      'block_name': 'Descripción y vocabulario', 'order_index': 5,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2Fportada.jpg?alt=media&token=86ac6679-f21c-4d5c-bd3c-85db66f539e2',
    });
    final l7 = await db.insert('lessons', {
      'module_id': 4, 'title': 'Los colores', 'title_quechua': 'Llinpikuna',
      'theory': 'Los colores en Quechua van DESPUÉS del sustantivo que modifican.\n'
          'Ejemplo: Allqu yana (perro negro) → no "yana allqu".\n'
          'La -mi indica afirmación: Tikaq pukam (la flor es roja).',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l7, [
      _item('Puka',     'Rojo',    'PU-ka',      type: 'word', exQ: 'Tika puka',         exE: 'Flor roja',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FPuka.jpg?alt=media&token=7b6a08e9-efaa-4cda-bc60-51e0439c053e',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fpuka.mp3?alt=media&token=a8ef8ba2-3f01-49f4-9a89-e60d9500895b'),
      _item('Qillu',    'Amarillo','QI-llu',     type: 'word', exQ: 'Inti qillu',        exE: 'Sol amarillo',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FQillu.jpg?alt=media&token=f9631e3f-6469-4b49-9bd4-79021296b347',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fqillu.mp3?alt=media&token=c3f0797f-7d60-48e9-a88d-ec42c22ff777'),
      _item('Anqas',    'Azul',    'AN-qas',     type: 'word', exQ: 'Hanaq pacha anqas', exE: 'El cielo es azul',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FAnqas.jpg?alt=media&token=06876634-d925-43c6-b7eb-3a76a689d546',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fanqas.mp3?alt=media&token=f7b56e58-0f40-4c32-a26e-a2a113372202'),
      _item('Qumir',    'Verde',   'QU-mir',     type: 'word', exQ: 'Sacha qumir',       exE: 'Árbol verde',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FQumir.jpg?alt=media&token=a2c8ac29-1b8d-40bb-88d2-a85092c7347a',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fqumir.mp3?alt=media&token=735e71ae-6661-4f3a-af35-79ea455be42b'),
      _item('Yana',     'Negro',   'YA-na',      type: 'word', exQ: 'Allqu yana',        exE: 'Perro negro',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FYana.jpg?alt=media&token=e4bb14e7-12d5-4400-959e-6f6e3993b117',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fyana.mp3?alt=media&token=90018990-50cb-4c65-9bcc-2e9b00771cdc'),
      _item('Yuraq',    'Blanco',  'YU-raq',     type: 'word', exQ: 'Urpi yuraq',        exE: 'Paloma blanca',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FYuraq.jpg?alt=media&token=5393cb76-db23-4b82-bc98-96f8ae14056a',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fyuraq.mp3?alt=media&token=8888c3d6-6aaf-4a2e-9fe9-430a4f29b029'),
      _item('Uqi',      'Gris',    'U-qi',       type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FUqi.jpg?alt=media&token=dcf263f3-dcf8-4733-86cd-781b28c59745',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fuqi.mp3?alt=media&token=1a2a0a6a-5079-4bbb-9cec-55c92ed0cb8e'),
      _item('Chumpi',   'Marrón',  'CHUM-pi',    type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FChumpi.jpg?alt=media&token=260dc6b1-b9a8-4cd8-82b9-6f6de19175c4',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fchumpi.mp3?alt=media&token=bccf595a-e652-4786-8784-c02b106b19e2'),
      _item('Qillu puka','Naranja','QI-llu PU-ka',type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FQillu%20puka.jpg?alt=media&token=7cecaaad-db73-4e63-9cf0-c506a5a1d1a4',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fqillu_puka.mp3?alt=media&token=55ca4b1f-c13c-4f51-b49c-6db2879397e6'),
      _item('Kulli',    'Morado',  'KU-lli',     type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FColores%2FKulli.jpg?alt=media&token=09fa3c9c-f5d8-4998-954a-a678c94bae78',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FColores%2Fkulli.mp3?alt=media&token=8f4c9cf7-6742-47f8-9774-e2f8803b712a'),
    ]);

    await db.insert('modules', {
      'id': 5, 'name': 'Animales y Naturaleza', 'name_quechua': 'Uywakunawan Pachamama',
      'description': 'Animales y naturaleza con modelos 3D en Realidad Aumentada',
      'icon': 'pets', 'level': 'basico', 'block': 'B',
      'block_name': 'Descripción y vocabulario', 'order_index': 6,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2Fportada.jpg?alt=media&token=65140295-1231-42cc-8306-19ed888716a8',
    });
    final l8 = await db.insert('lessons', {
      'module_id': 5, 'title': 'Animales andinos', 'title_quechua': 'Andiy uywakunakuna',
      'theory': 'Los animales en Quechua Chanka. '
          'Usa el sufijo -kuna para el plural (Allqukuna = perros). '
          'Recuerda: el adjetivo va DESPUÉS del sustantivo.',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l8, [
      _item('Allqu',  'Perro',   'ALL-qu',   type: 'word', exQ: 'Allquy hatunmi', exE: 'Mi perro es grande',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FPerro.jpg?alt=media&token=d8157b5d-93f9-44d0-a33b-da0a1becff3c',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Falqo.mp3?alt=media&token=3a47b687-0fc6-4b6b-b705-cd3e904d2d20',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fallqu.glb?alt=media&token=dc6ca802-5b9b-42ac-a216-93d1c83d281e'),
      _item('Misi',   'Gato',    'MI-si',    type: 'word', note: 'Misi = gato (MINEDU). Michi = pastear (verbo distinto)',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FGato.jpg?alt=media&token=05850973-8bf0-4fe7-954f-9332feddac57', aud: '',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fmichi.glb?alt=media&token=8f6b90d9-08f0-4d1b-b570-523d42a547d4'),
      _item('Pisqu',  'Pájaro',  'PIS-qu',   type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FPajaro.jpg?alt=media&token=bb473960-9604-413d-8993-8732fd421344',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fpisqo.mp3?alt=media&token=89ac0dfb-b8c9-4d3b-83c0-d023f65512c8',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fpisqu.glb?alt=media&token=dbb370b1-fd42-415c-aea7-1db952c6c366'),
      _item('Llama',  'Llama',   'LLA-ma',   type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FLlama.jpg?alt=media&token=6c7d9b5d-e795-47e7-a334-88764f5854bc',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fllama.mp3?alt=media&token=ee24386f-8a31-4584-872d-1e4924962b0f',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fllama.glb?alt=media&token=d987879e-1318-42f5-ac74-d35be5b630a1'),
      _item('Paqu',   'Alpaca',  'PA-qu',    type: 'word',
          note: 'Paqu = alpaca (MINEDU Simi Qullqa pág. 91). Paqocha = forma diminutiva con sufijo -cha. Chanka es trivocálico: sin O en vocabulario base.',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FAlpaca.jpg?alt=media&token=93040399-2380-4eeb-955d-53ee1b76f520',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fpaqocha.mp3?alt=media&token=954e3f29-7ea0-4c89-bb58-255e7f39bcca',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fpaqocha.glb?alt=media&token=f44f2c31-ef44-4876-89f6-7bf2c7fac95a'),
      _item('Kuntur', 'Cóndor',  'KUN-tur',  type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FC%C3%B3ndor.jpg?alt=media&token=9fd31aa7-b3a9-415f-a333-bc938c1efb2b',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fkuntur.mp3?alt=media&token=bf8495ff-1f8c-44d6-b3aa-6a01e2290e6b',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fkuntur.glb?alt=media&token=89d97e06-133e-4546-be1f-5c48a9b9bbce'),
      _item('Uwiha',  'Oveja',   'u-WI-ha',  type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FOveja.jpg?alt=media&token=4d47b09f-f9b5-4b0c-82bb-51450ce016b5',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fuwiha.mp3?alt=media&token=1d342230-e64c-4a1b-a101-55870bae637f',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fuwiha.glb?alt=media&token=3fa51c64-26df-4c8c-b768-1f4d98869083'),
      _item('Waka',   'Vaca',    'WA-ka',    type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FVaca.jpg?alt=media&token=481ad086-6b39-4672-b1b2-f5a10b96e5f9',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fwaka.mp3?alt=media&token=b253f4ec-818c-44de-91d4-7aada89a17ea',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fwaka.glb?alt=media&token=68024947-25de-41e5-9dac-1a3c00693518'),
      _item('Wallpa', 'Gallina', 'WALL-pa',  type: 'word',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FGallina.jpg?alt=media&token=89015038-a6b2-4147-9890-113600eb4d35',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fwallpa.mp3?alt=media&token=800d2faf-1101-4a9a-b4ff-8c538eb931e6',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fwallpa.glb?alt=media&token=3e99f380-8d00-473a-bc8d-3d123b57adf7'),
      _item('Kawallu','Caballo', 'ka-WA-llu',type: 'word', note: 'Préstamo colonial: caballo → Kawallu',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fanimales%2FCaballo.jpg?alt=media&token=679f66d1-5c28-4cda-ba8d-e0390bf74d94',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fanimales%2Fkawallu.mp3?alt=media&token=0bb50ad2-62a8-4469-abfd-77399b1fce65',
          model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fanimales%2Fkawallux.glb?alt=media&token=d5ee9747-1c60-4704-957a-8fd1ab590429'),
    ]);
    final l9 = await db.insert('lessons', {
      'module_id': 5, 'title': 'Naturaleza andina', 'title_quechua': 'Andiy pachamama',
      'theory': 'La naturaleza es central en la cosmovisión quechua. '
          'La Pachamama (Madre Tierra) incluye todos los elementos naturales.',
      'lesson_type': 'vocabulary', 'order_index': 2, 'xp_reward': 10,
    });
    await _insertItems(db, l9, [
      _item('Inti',  'Sol',     'IN-ti',  type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FSol.jpg?alt=media&token=5c211b42-d40c-4735-bbf5-276f7de41af5', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Finti.mp3?alt=media&token=443566a4-5b84-4f3b-a589-293148e0d7ae', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Finti.glb?alt=media&token=31652247-040f-4f66-a2bd-8e64b7ed2626'),
      _item('Killa', 'Luna',    'KI-lla', type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FLuna.jpg?alt=media&token=162d37ea-ad8c-4e74-92b3-f60cae76639b', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Fkilla.mp3?alt=media&token=04ac3569-e318-4f15-9223-981994fa9762', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Fkilla.glb?alt=media&token=460ec4f0-b1d3-4623-a927-b5e1555b726f'),
      _item('Urqu',  'Montaña', 'UR-qu',  type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FMonta%C3%B1a.jpg?alt=media&token=903d47f0-de4d-4dfb-870a-e9acee4409cf', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Furqu.mp3?alt=media&token=8b3d1c90-6763-4276-9cf9-8549805d7d29', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Furqu.glb?alt=media&token=426d4b1f-7e75-4912-a597-a825653c44bd'),
      _item('Yaku',  'Agua',    'YA-ku',  type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FAgua.jpg?alt=media&token=9fe52f30-adea-4606-afb7-b7cd15374299', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Fyaku.mp3?alt=media&token=abc4d7c5-29ca-4284-9ca4-f4ea20469f1e', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Fyaku.glb?alt=media&token=bf32f02b-96d1-4fc6-b2a5-af6ff6430116'),
      _item('Sacha', 'Árbol',   'SA-cha', type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2F%C3%81rbol.jpg?alt=media&token=d46ee95e-3881-4714-84b0-b2b37a6e6398', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Fsacha.mp3?alt=media&token=ab1b353c-0f12-4d01-bc9f-33cdb7a2fd8d', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Fsacha.glb?alt=media&token=139b75d8-30a3-4d60-977d-dce4e2923ae7'),
      _item('Tika',  'Flor',    'TI-ka',  type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FFlor.jpg?alt=media&token=49b200e8-0833-498c-9c4d-fdf710401f85', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Ftika.mp3?alt=media&token=463c11cb-e46a40ec-a157-842501495ce9', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Ftika.glb?alt=media&token=787ae11f-7986-469e-9c1f-d7d80bcc7cad'),
      _item('Wayra', 'Viento',  'WAY-ra', type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FViento.jpg?alt=media&token=926fcfc7-906e-40cc-be17-30c49b4d95da', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Fwayra.mp3?alt=media&token=b1efe051-cc3f-4534-86ce-4288ee343439', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Fwayra.glb?alt=media&token=30498f1a-f4ed-45d9-af6d-67e466e4de1e'),
      _item('Nina',  'Fuego',   'NI-na',  type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FFuego.jpg?alt=media&token=328d11e9-2016-4aea-8eed-6f6d93481e1c', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Fnina.mp3?alt=media&token=65747862-1f05-4885-9cf4-d71cfb651021', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Fnina.glb?alt=media&token=25bc752d-eb0e-4c89-9aa9-161689fc2078'),
      _item('Rumi',  'Piedra',  'RU-mi',  type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FPiedra.jpg?alt=media&token=15a202ec-e461-4b6b-aa6f-dd99f6fb4e40', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Frumi.mp3?alt=media&token=38f71841-b5b0-466e-8932-f0c2c42334a1', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Frumi.glb?alt=media&token=ff1fd739-8b1b-4800-b672-e951d1f44ee5'),
      _item('Allpa', 'Tierra',  'ALL-pa', type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fnaturaleza%2FTierra.jpg?alt=media&token=6cb0eab2-17c4-4ac7-9807-28df444dc5af', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Fnaturaleza%2Fallpa.mp3?alt=media&token=a21650fe-f73e-404a-b503-f4a22893c4cc', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Fnaturaleza%2Fallpa.glb?alt=media&token=30817295-8380-4c74-ac52-67ba10cb7a76'),
    ]);

    await db.insert('modules', {
      'id': 6, 'name': 'Cultura andina', 'name_quechua': 'Ayllu',
      'description': 'Vestimenta, objetos culturales y vida andina con AR',
      'icon': 'family_restroom', 'level': 'basico', 'block': 'B',
      'block_name': 'Descripción y vocabulario', 'order_index': 7,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2Fportada.jpg?alt=media&token=053f4f56-b889-4ee2-8b18-ef4896c41836',
    });
    final l10 = await db.insert('lessons', {
      'module_id': 6, 'title': 'Objetos y vestimenta andina', 'title_quechua': 'Andiy pachakuna',
      'theory': 'La cultura andina tiene objetos únicos que el español adoptó del quechua. '
          'Muchas de estas palabras son préstamos que ya usas en tu vida diaria.',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l10, [
      _item('Wasi',    'Casa',             'WA-si',     type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FCasa.jpg?alt=media&token=bd6b7ebc-866f-45e6-b635-580a0091d122', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Fwasi.mp3?alt=media&token=28d96c27-2c3c-4f1a-b743-18e33612d046', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Fwasi.glb?alt=media&token=453303fa-5756-4f3c-a35d-018c9262e34a'),
      _item('Punchu',  'Poncho',           'PUN-chu',   type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FPoncho.jpg?alt=media&token=6868024c-c3f0-4882-b63f-9cf70d6172f5', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Fpunchu.mp3?alt=media&token=e517e374-b4e1-4107-81df-74e024963dc1', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Fponcho.glb?alt=media&token=f8b72df0-479b-4b3e-a9a3-4529b907467f'),
      _item('Chuspa',  'Bolsa andina',     'CHUS-pa',   type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FBolsa.jpg?alt=media&token=776908ab-6d63-4085-991d-e4a7cff344dd', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Fchuspa.mp3?alt=media&token=02098a79-44dc-4641-9dce-d44a0c7ca3a4', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Fchuspa.glb?alt=media&token=0cfac584-3cfe-4908-938d-c95a1cd52e80'),
      _item('Charango','Charango',         'cha-RAN-go',type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FCharango.jpg?alt=media&token=fdcd4af7-99e6-4df7-816f-c9288bc84602', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Fcharango.mp3?alt=media&token=5a1b9fd7-7a73-41de-b614-2f03de71828f', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Fcharango.glb?alt=media&token=85a1b697-1a55-4ad0-b9e3-e2c923d46850'),
      _item('Quena',   'Quena (flauta)',   'QE-na',     type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FQuena.jpg?alt=media&token=e80a25c5-f8c8-4a37-aa6e-67d49b296643', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Fquena.mp3?alt=media&token=f291901c-5681-42b9-9d77-6e1a208c59ff', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Fquena.glb?alt=media&token=fc9d8381-c094-455c-93bc-1f004f9f65ae'),
      _item('Tanta',   'Pan',              'TAN-ta',    type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FPan.jpg?alt=media&token=a9f7f95b-21ed-443b-8963-099c732c038c', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Ftanta.mp3?alt=media&token=6bad7955-f613-4e5b-9b0f-72508d1462213', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Ftanta.glb?alt=media&token=74644c55-5532-42f1-b8dd-ebd1974613bc'),
      _item('Mati',    'Calabaza',         'MA-ti',     type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FCalabaza.jpg?alt=media&token=41824ca6-892f-481b-b008-d10d1e671c99', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Fmati.mp3?alt=media&token=74c5abf1-d367-44cd-aafe-f0fe3e88c881', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Fmate.glb?alt=media&token=9713202c-75af-491a-8f44-d2e81b107562'),
      _item('Llawtu',  'Corona andina',    'LLAW-tu',   type: 'word', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Ffamilia%2FCorona%20andina.jpg?alt=media&token=c740507d-56f3-4bf1-925b-4c4170015cc4', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2Ffamilia%2Fllawtu.mp3?alt=media&token=97f923e9-b9b4-4dbb-8bbc-16b06d86c453', model: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/models%2Ffamilia%2Fllawtu.glb?alt=media&token=6e744a3d-196d-4aa0-ba58-3aca7fcf97d2'),
    ]);

    await db.insert('modules', {
      'id': 7, 'name': 'Adjetivos', 'name_quechua': 'Rikchaq rimakuna',
      'description': 'Tamaños, estados y descripciones en Quechua Chanka',
      'icon': 'tune', 'level': 'intermedio', 'block': 'B',
      'block_name': 'Descripción y vocabulario', 'order_index': 11,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fadjetivos%2Fportada.jpg?alt=media&token=e53838d3-a5d5-41ec-8cf7-4079822d3699',
    });
    final l11 = await db.insert('lessons', {
      'module_id': 7, 'title': 'Tamaños y estados', 'title_quechua': 'Hatun, uchuy, wira...',
      'theory': 'Los adjetivos en Quechua van DESPUÉS del sustantivo.\n'
          'Para afirmar usa -mi: Hatunmi (es grande).\n'
          'Para negar: Manam hatunchu (no es grande).',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l11, [
      _item('Hatun',  'Grande',             'HA-tun',  type: 'word', exQ: 'Urqu hatun',   exE: 'La montaña es grande', img: '', aud: ''),
      _item('Uchuy',  'Pequeño',            'U-chuy',  type: 'word', exQ: 'Misi uchuy',   exE: 'El gato es pequeño',   img: '', aud: ''),
      _item('Wira',   'Gordo / Grueso',     'WI-ra',   type: 'word', exQ: 'Allqu wira',   exE: 'El perro es gordo',    img: '', aud: ''),
      _item('Sumaq',  'Bonito / Hermoso',   'SU-maq',  type: 'word', exQ: 'Tika sumaq',   exE: 'La flor es hermosa',   img: '', aud: ''),
      _item('Misk\'i','Dulce / Rico',       'MIS-ki',  type: 'word', exQ: 'Mikuy misk\'i',exE: 'La comida es rica',    img: '', aud: ''),
      _item('Qaqa',   'Duro / Sólido',      'QA-qa',   type: 'word', exQ: 'Rumi qaqa',    exE: 'La piedra es dura',    img: '', aud: ''),
      _item('Wayra',  'Rápido / Como el viento','WAY-ra',type: 'word', note: 'Wayra también significa viento; aquí se usa figurativamente', img: '', aud: ''),
      _item('Sasa',   'Difícil / Pesado',   'SA-sa',   type: 'word', exQ: 'Rumi sasa',    exE: 'La piedra es pesada',  img: '', aud: ''),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE C: M8 Posesión, M9 Ubicación, M10 Formación
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueC(Database db) async {
    await db.insert('modules', {
      'id': 8, 'name': 'Posesión', 'name_quechua': 'Ñuqap wasinmi',
      'description': 'Sufijos posesivos: mi/tuyo/suyo en Quechua Chanka',
      'icon': 'key', 'level': 'intermedio', 'block': 'C',
      'block_name': 'Gramática clave', 'order_index': 12,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fposesion%2Fportada.jpg?alt=media&token=0324049a-1bb4-4696-805b-85e6bfced389',
    });
    final l12 = await db.insert('lessons', {
      'module_id': 8, 'title': 'Mi, tu, su — Sufijos posesivos', 'title_quechua': '-y, -yki, -n, -pa',
      'theory': 'Para indicar posesión se añaden sufijos al sustantivo:\n'
          '• -y = mío (wasi + y = wasiy = mi casa)\n'
          '• -yki = tuyo (wasi + yki = wasiyki = tu casa)\n'
          '• -n = suyo (wasi + n = wasin = su casa)\n'
          '• -pa = de (ñuqa + pa = ñuqap = de mí/mío)',
      'lesson_type': 'grammar', 'order_index': 1, 'xp_reward': 15,
    });
    await _insertItems(db, l12, [
      _item('-y',   'Mío (posesivo 1ra persona)',  'sufijo y',   type: 'suffix', exQ: 'Wasiy hatunmi',     exE: 'Mi casa es grande'),
      _item('-yki', 'Tuyo (posesivo 2da persona)', 'sufijo yki', type: 'suffix', exQ: 'Allquyki mirachkan', exE: 'Tu perro está comiendo'),
      _item('-n',   'Suyo (posesivo 3ra persona)', 'sufijo n',   type: 'suffix', exQ: 'Wasin uchuymi',      exE: 'Su casa es pequeña'),
      _item('-pa',  'De (genitivo)',               'sufijo pa',  type: 'suffix', exQ: 'Mamaypa wasín',      exE: 'La casa de mi mamá',
          note: '-pa convierte cualquier sustantivo en poseedor'),
    ]);

    await db.insert('modules', {
      'id': 9, 'name': 'Ubicación', 'name_quechua': 'Maypi kachkani',
      'description': 'Sufijos locativos: en, de, hacia, con',
      'icon': 'location_on', 'level': 'intermedio', 'block': 'C',
      'block_name': 'Gramática clave', 'order_index': 13,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FUbicaci%C3%B3n%2Fportada.jpg?alt=media&token=28d0abc3-c44d-4fc1-b26f-14094258ec89',
    });
    final l13 = await db.insert('lessons', {
      'module_id': 9, 'title': 'En, de, hacia — Sufijos locativos', 'title_quechua': '-pi, -manta, -man, -kama',
      'theory': 'Los sufijos locativos indican relaciones espaciales:\n'
          '• -pi = en (wasipi = en la casa)\n'
          '• -manta = de/desde (wasimanta = de la casa)\n'
          '• -man = hacia/a (wasiman = hacia la casa)\n'
          '• -kama = hasta (wasikama = hasta la casa)',
      'lesson_type': 'grammar', 'order_index': 1, 'xp_reward': 15,
    });
    await _insertItems(db, l13, [
      _item('-pi',    'En (locativo)',          'sufijo pi',    type: 'suffix', exQ: 'Wasipi kachkani',  exE: 'Estoy en la casa'),
      _item('-manta', 'De / Desde (origen)',    'sufijo manta', type: 'suffix', exQ: 'Limamanta kani',   exE: 'Soy de Lima'),
      _item('-man',   'Hacia / A (dirección)',  'sufijo man',   type: 'suffix', exQ: 'Wasiman purini',   exE: 'Camino hacia la casa'),
      _item('-kama',  'Hasta (límite)',         'sufijo kama',  type: 'suffix', exQ: 'Limakama purini',  exE: 'Camino hasta Lima'),
      _item('-wan',   'Con (compañía)',         'sufijo wan',   type: 'suffix', exQ: 'Mamaywan mikuni',  exE: 'Como con mi mamá'),
    ]);

    await db.insert('modules', {
      'id': 10, 'name': 'Formación de palabras', 'name_quechua': 'Simikuna kamachiy',
      'description': 'Sufijos que forman nuevas palabras: -na, -yuq, -kuna, -mi',
      'icon': 'rule', 'level': 'intermedio', 'block': 'C',
      'block_name': 'Gramática clave', 'order_index': 14,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FFormaci%C3%B3n%20de%20palabras%2Fportada.jpg?alt=media&token=4b7ffdfb-6bf0-4984-b0c0-efaa26c4b184',
    });
    final l14 = await db.insert('lessons', {
      'module_id': 10, 'title': 'Sufijos formadores de palabras', 'title_quechua': '-na, -sqa, -yuq, -kuna',
      'theory': 'El Quechua construye vocabulario añadiendo sufijos a raíces:\n'
          '• -kuna = plural (allqu → allqukuna = perros)\n'
          '• -yuq = que tiene (wasi + yuq = wasiyuq = el que tiene casa)\n'
          '• -na = para hacer (miku + na = mikuna = comida)\n'
          '• -mi = afirmador de certeza (hatun + mi = hatunmi = es grande)',
      'lesson_type': 'grammar', 'order_index': 1, 'xp_reward': 15,
    });
    await _insertItems(db, l14, [
      _item('-kuna',   'Plural',                  'sufijo kuna', type: 'suffix', exQ: 'Allqukuna = perros',  exE: 'Allqu + kuna → Allqukuna'),
      _item('-yuq',    'Que tiene',               'sufijo yuq',  type: 'suffix', exQ: 'Wasiyuq runami',      exE: 'La persona que tiene casa'),
      _item('-na',     'Para / Infinitivo nominal','sufijo na',   type: 'suffix', exQ: 'Mikuna wasipi',       exE: 'Comida en la casa',
          note: 'Mikuy (comer) → mikuna (comida/lo que se come)'),
      _item('-mi / -m','Afirmador de certeza',     'sufijo mi',  type: 'suffix', exQ: 'Hatunmi',             exE: 'Es grande (con certeza)',
          note: 'Se usa -m antes de consonante, -mi antes de vocal'),
      _item('-qa',     'Topicalizador',            'sufijo qa',   type: 'suffix', exQ: 'Allquqa pukllachkan', exE: 'En cuanto al perro, está jugando'),
      _item('-cha',    'Diminutivo / Cariñoso',    'sufijo cha',  type: 'suffix', exQ: 'Wawacha',             exE: 'Niñito (con cariño)'),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE D: M11 Números básicos, M12 Números avanzados
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueD(Database db) async {
    await db.insert('modules', {
      'id': 11, 'name': 'Números básicos', 'name_quechua': 'Yupay kallariy',
      'description': 'Del 1 al 19 en Quechua Chanka',
      'icon': 'pin', 'level': 'basico', 'block': 'D',
      'block_name': 'Números', 'order_index': 8,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fportada.jpg?alt=media&token=6028924e-0db5-420e-8520-b9465c8d5d2f',
    });
    final l15 = await db.insert('lessons', {
      'module_id': 11, 'title': 'Del 1 al 10', 'title_quechua': 'Huk - Chunka',
      'theory': 'Los números del 1 al 10 son la base del sistema numérico quechua. Son palabras independientes.',
      'lesson_type': 'numbers', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l15, [
      _item('Huk',    '1 - Uno',    'HUK',      type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FHuk.jpg?alt=media&token=cddf6580-2a2a-40ed-827a-107188e48c84',    aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fhuk.mp3?alt=media&token=a91251e1-4b26-4d36-bfea-3196290c7d12'),
      _item('Iskay',  '2 - Dos',    'IS-kay',   type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FIskay.jpg?alt=media&token=36fe3df3-e6a0-4cb1-b8df-a45d76326b5c',  aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fiskay.mp3?alt=media&token=7bb41863-75c9-4622-80c3-6e338029c760'),
      _item('Kimsa',  '3 - Tres',   'KIM-sa',   type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FKimsa.jpg?alt=media&token=3a1ee1c6-e1ee-4bdb-96a0-897021f0b03b',  aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fkimsa.mp3?alt=media&token=6f5b8f19-1c6c-44d7-a8ca-c1e0ac524d28'),
      _item('Tawa',   '4 - Cuatro', 'TA-wa',    type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FTawa.jpg?alt=media&token=73c1a9c4-9aee-439a-9a5a-b8840a423fee',   aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Ftawa.mp3?alt=media&token=b12d2f8c-c6bb-4dee-8744-a4f4559dcb1e'),
      _item('Pichqa', '5 - Cinco',  'PICH-qa',  type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FPichqa.jpg?alt=media&token=cc5ce785-2945-4b97-a9ab-a9b2380e35d5', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fpichqa.mp3?alt=media&token=c1d125d5-6af9-46cc-9e87-7a6a707bd4f6'),
      _item('Suqta',  '6 - Seis',   'SUQ-ta',   type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FSuqta.jpg?alt=media&token=7b4e2091-9c09-46b8-9261-8066bee233f0',  aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fsuqta.mp3?alt=media&token=93ce9f92-7e75-4a4d-9270-da1538d8d52a'),
      _item('Qanchis','7 - Siete',  'QAN-chis', type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FQanchis.jpg?alt=media&token=4fb2f830-1974-45c7-86db-0794c7f10541', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fqanchis.mp3?alt=media&token=884d297e-2058-4dd9-9055-c2a1e027daa5'),
      _item('Pusaq',  '8 - Ocho',   'PU-saq',   type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FPusaq.jpg?alt=media&token=e3db6c0b-23d8-4930-99ef-931380d17a97',  aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fpusaq.mp3?alt=media&token=7f7ab42e-d04e-4a7e-922b-8cf9746a6fea'),
      _item('Isqun',  '9 - Nueve',  'IS-qun',   type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FIsqun.jpg?alt=media&token=57151acf-6144-4dee-a7fa-28bbc7a5d3a8',  aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fisqun.mp3?alt=media&token=8cceaca1-18c2-4f38-be13-5d47ce9c28da'),
      _item('Chunka', '10 - Diez',  'CHUN-ka',  type: 'number', img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FChunka.jpg?alt=media&token=304d0d72-7324-4374-b7d0-58f249b124a8', aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FNumeros%2Fchunka.mp3?alt=media&token=da54bb2c-8f33-40c5-a3d4-ddb68d885146'),
    ]);
    final l16 = await db.insert('lessons', {
      'module_id': 11, 'title': 'Del 11 al 19', 'title_quechua': 'Chunka huk - Chunka isqunniyuq',
      'theory': 'Los números del 11 al 19: Chunka (10) + número (1-9) + -niyuq\n'
          'Ejemplo: 11 = Chunka hukniyuq\n'
          '-niyuq = "que tiene" → "diez que tiene uno" = once.',
      'lesson_type': 'numbers', 'order_index': 2, 'xp_reward': 12,
    });
    await _insertItems(db, l16, [
      _item('Chunka hukniyuq',     '11 - Once',       'CHUN-ka huk-ni-yuq',      type: 'number', note: 'Chunka (10) + huk (1) + niyuq', img: '', aud: ''),
      _item('Chunka iskayniyuq',   '12 - Doce',       'CHUN-ka is-KAY-ni-yuq',   type: 'number', img: '', aud: ''),
      _item('Chunka kimsaniyuq',   '13 - Trece',      'CHUN-ka KIM-sa-ni-yuq',   type: 'number', img: '', aud: ''),
      _item('Chunka tawaniyuq',    '14 - Catorce',    'CHUN-ka ta-WA-ni-yuq',    type: 'number', img: '', aud: ''),
      _item('Chunka pichqaniyuq',  '15 - Quince',     'CHUN-ka PICH-qa-ni-yuq',  type: 'number', img: '', aud: ''),
      _item('Chunka suqtaniyuq',   '16 - Dieciséis',  'CHUN-ka SUQ-ta-ni-yuq',   type: 'number', img: '', aud: ''),
      _item('Chunka qanchisniyuq', '17 - Diecisiete', 'CHUN-ka QAN-chis-ni-yuq', type: 'number', img: '', aud: ''),
      _item('Chunka pusaqniyuq',   '18 - Dieciocho',  'CHUN-ka PU-saq-ni-yuq',   type: 'number', img: '', aud: ''),
      _item('Chunka isqunniyuq',   '19 - Diecinueve', 'CHUN-ka IS-qun-ni-yuq',   type: 'number', img: '', aud: ''),
    ]);

    await db.insert('modules', {
      'id': 12, 'name': 'Números avanzados', 'name_quechua': 'Yupay hatun',
      'description': 'Decenas, centenas y miles en Quechua Chanka',
      'icon': 'calculate', 'level': 'intermedio', 'block': 'D',
      'block_name': 'Números', 'order_index': 15,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FNumeros%2FBasicos%2Fdel%2020%20al%2090%2Fportada-avanzado.jpg?alt=media&token=95c5b79b-6725-43a3-8657-1fd6a8d4965e',
    });
    // v29: teoría mejorada con ejemplos 22, 37, 48
    final l17 = await db.insert('lessons', {
      'module_id': 12, 'title': 'Decenas: 20 al 90', 'title_quechua': 'Iskay chunka - Isqun chunka',
      'theory':
      'Decenas: número × chunka (10)\n'
          '20 = iskay chunka · 30 = kimsa chunka\n\n'
          'Para números intermedios añade la unidad con -niyuq:\n'
          '22 = iskay chunka iskayniyuq\n'
          '37 = kimsa chunka qanchisniyuq\n'
          '48 = tawa chunka pusaqniyuq\n'
          '99 = isqun chunka isqunniyuq\n\n'
          'Regla: [decena] + [unidad + niyuq]\n'
          'El patrón es idéntico al 11-19, solo cambia la decena inicial.',
      'lesson_type': 'numbers', 'order_index': 1, 'xp_reward': 12,
    });
    await _insertItems(db, l17, [
      _item('Iskay chunka',   '20 - Veinte',    'IS-kay CHUN-ka',    type: 'number', note: 'iskay (2) × chunka (10)', img: '', aud: ''),
      _item('Kimsa chunka',   '30 - Treinta',   'KIM-sa CHUN-ka',    type: 'number', img: '', aud: ''),
      _item('Tawa chunka',    '40 - Cuarenta',  'TA-wa CHUN-ka',     type: 'number', img: '', aud: ''),
      _item('Pichqa chunka',  '50 - Cincuenta', 'PICH-qa CHUN-ka',   type: 'number', img: '', aud: ''),
      _item('Suqta chunka',   '60 - Sesenta',   'SUQ-ta CHUN-ka',    type: 'number', img: '', aud: ''),
      _item('Qanchis chunka', '70 - Setenta',   'QAN-chis CHUN-ka',  type: 'number', img: '', aud: ''),
      _item('Pusaq chunka',   '80 - Ochenta',   'PU-saq CHUN-ka',    type: 'number', img: '', aud: ''),
      _item('Isqun chunka',   '90 - Noventa',   'IS-qun CHUN-ka',    type: 'number', img: '', aud: ''),
    ]);
    final l18 = await db.insert('lessons', {
      'module_id': 12, 'title': 'Centenas y miles', 'title_quechua': 'Pachak - Waranka',
      'theory': 'Centenas: número × pachak (100)\nMiles: número × waranka (1000)\n100=pachak · 200=iskay pachak · 1000=waranka · 2500=iskay waranka pichqa pachak',
      'lesson_type': 'numbers', 'order_index': 2, 'xp_reward': 15,
    });
    await _insertItems(db, l18, [
      _item('Pachak',         '100 - Cien',       'PA-chak',          type: 'number', img: '', aud: ''),
      _item('Iskay pachak',   '200 - Doscientos', 'IS-kay PA-chak',   type: 'number', img: '', aud: ''),
      _item('Pichqa pachak',  '500 - Quinientos', 'PICH-qa PA-chak',  type: 'number', img: '', aud: ''),
      _item('Waranka',        '1000 - Mil',        'wa-RAN-ka',        type: 'number', img: '', aud: ''),
      _item('Iskay waranka',  '2000 - Dos mil',    'IS-kay wa-RAN-ka', type: 'number', img: '', aud: ''),
      _item('Chunka waranka', '10000 - Diez mil', 'CHUN-ka wa-RAN-ka',type: 'number', img: '', aud: ''),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE E: M13 Espacio y posición (+ Direcciones v29), M14 Preguntas de lugar
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueE(Database db) async {
    await db.insert('modules', {
      'id': 13, 'name': 'Espacio y posición', 'name_quechua': 'Maypi kachkani',
      'description': 'Posición, ubicación y direcciones en Quechua Chanka',
      'icon': 'place', 'level': 'intermedio', 'block': 'E',
      'block_name': 'Espacio y ubicación', 'order_index': 16,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2Fespacio%20y%20posici%C3%B3n%2Fportada.jpg?alt=media&token=b77ef194-a9ab-459e-adb4-f2389cbdd482',

    });
    final l19 = await db.insert('lessons', {
      'module_id': 13, 'title': 'Arriba, abajo, delante, detrás',
      'title_quechua': 'Hawa, uku, ñawpa, qipa',
      'theory': 'Palabras de posición con el sufijo -pi:\nhawapi = encima / ukupi = adentro / ñawpapi = delante / qipapi = detrás',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l19, [
      _item('Hawa',  'Encima / Afuera',      'HA-wa',  type: 'word', exQ: 'Hawapi kachkan',    exE: 'Está encima',     img: '', aud: ''),
      _item('Uku',   'Adentro / Debajo',     'U-ku',   type: 'word', exQ: 'Ukupi kachkan',     exE: 'Está adentro',    img: '', aud: ''),
      _item('Ñawpa', 'Delante / Antes',      'ÑAW-pa', type: 'word', exQ: 'Ñawpapi kachkan',   exE: 'Está delante',    img: '', aud: ''),
      _item('Qipa',  'Detrás / Después',     'QI-pa',  type: 'word', exQ: 'Qipapi kachkan',    exE: 'Está detrás',     img: '', aud: ''),
      _item('Chawpi','En el medio / Centro', 'CHAW-pi',type: 'word', exQ: 'Chawpipi kachkan',  exE: 'Está en el medio',img: '', aud: ''),
      _item('Qaylla','Cerca',                'QAY-lla',type: 'word', exQ: 'Qayllapin kachkan', exE: 'Está cerca',      img: '', aud: ''),
      _item('Karu',  'Lejos',                'KA-ru',  type: 'word', exQ: 'Karupin kachkan',   exE: 'Está lejos',      img: '', aud: ''),
    ]);
    // v29: lección de direcciones e indicaciones
    await _insertM13DirectionsLesson(db);

    await db.insert('modules', {
      'id': 14, 'name': 'Preguntas de lugar', 'name_quechua': 'Maypi, Maymanta',
      'description': 'Preguntas sobre ubicación y origen',
      'icon': 'help_outline', 'level': 'avanzado', 'block': 'E',
      'block_name': 'Espacio y ubicación', 'order_index': 23,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20de%20lugar%2Fportada.jpg?alt=media&token=4092dca3-f432-47b8-9a96-8f932d6e9b0b',
    });
    final l20 = await db.insert('lessons', {
      'module_id': 14, 'title': '¿Dónde? ¿De dónde? ¿Hacia dónde?',
      'title_quechua': 'Maypi? Maymanta? Maymantan?',
      'theory': 'Preguntas de lugar con la raíz "may" + sufijos:\n• Maypi? = ¿Dónde?\n• Maymanta? = ¿De dónde?\n• Maymantan? = ¿Hacia dónde?',
      'lesson_type': 'conversation', 'order_index': 1, 'xp_reward': 12,
    });
    await _insertItems(db, l20, [
      _item('Maypi?',     '¿Dónde?',       'MAY-pi',     type: 'phrase', exQ: 'Maypi kachkanki?',   exE: '¿Dónde estás?',     img: '', aud: ''),
      _item('Maymanta?',  '¿De dónde?',    'may-MAN-ta', type: 'phrase', exQ: 'Maymanta kanki?',    exE: '¿De dónde eres?',   img: '', aud: ''),
      _item('Maymantan?', '¿Hacia dónde?', 'may-MAN-tan',type: 'phrase', exQ: 'Maymantan rinki?',   exE: '¿Hacia dónde vas?', img: '', aud: ''),
      _item('Mayk\'aqmi?','¿Cuándo?',      'mayk-AQ-mi', type: 'phrase', exQ: 'Mayk\'aqmi hamunki?',exE: '¿Cuándo llegas?',   img: '', aud: ''),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE F: M15 Tiempo pasado, M16 Tiempo futuro
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueF(Database db) async {
    await db.insert('modules', {
      'id': 15, 'name': 'Tiempo pasado', 'name_quechua': 'Ñawpaq pacha',
      'description': 'Pasado experimentado: sufijo -rqa',
      'icon': 'history', 'level': 'avanzado', 'block': 'F',
      'block_name': 'Tiempo verbal', 'order_index': 24,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FTiempo%20pasado%2Fportada.jpg?alt=media&token=bab75cd5-c949-4b34-b27f-add645e50770',
    });
    final l21 = await db.insert('lessons', {
      'module_id': 15, 'title': 'Pasado que viví: -rqa', 'title_quechua': '-rqa ñiynin',
      'theory': 'El sufijo -rqa indica pasado experimentado (algo que viviste tú mismo).\n'
          'raíz + rqa + terminación\nEjemplo: miku + rqa + ni = mikurqani (yo comí)',
      'lesson_type': 'grammar', 'order_index': 1, 'xp_reward': 15,
    });
    await _insertItems(db, l21, [
      _item('-rqa + ni',  'Yo (hice) en pasado',      'rqa-ni',  type: 'suffix', exQ: 'Mikurqani',     exE: 'Yo comí'),
      _item('-rqa + nki', 'Tú (hiciste) en pasado',   'rqa-nki', type: 'suffix', exQ: 'Llamkarqanki',  exE: 'Tú trabajaste'),
      _item('-rqa + n',   'Él/Ella (hizo) en pasado', 'rqa-n',   type: 'suffix', exQ: 'Purirqan',      exE: 'Él/Ella caminó'),
      _item('Qayna', 'Ayer', 'QAY-na', type: 'word', exQ: 'Qayna mikurqani', exE: 'Ayer comí', img: '', aud: ''),
    ]);

    await db.insert('modules', {
      'id': 16, 'name': 'Tiempo futuro', 'name_quechua': 'Hamuq pacha',
      'description': 'Futuro simple: -saq, -nqa',
      'icon': 'upcoming', 'level': 'avanzado', 'block': 'F',
      'block_name': 'Tiempo verbal', 'order_index': 25,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FTiempo%20futuro%2Fportada.jpg?alt=media&token=afc035f3-c8b6-4d04-ac26-ba4a89ef6bdf',
    });
    final l22 = await db.insert('lessons', {
      'module_id': 16, 'title': 'Futuro: -saq, -nqa', 'title_quechua': '-saq, -nqa ñiynin',
      'theory': 'El futuro:\n• -saq = yo (haré): Ñuqa mikusaq\n• -nqa = él/ella (hará): Pay miku-nqa\n• -nki = tú (harás): Qam mikunki',
      'lesson_type': 'grammar', 'order_index': 1, 'xp_reward': 15,
    });
    await _insertItems(db, l22, [
      _item('-saq', 'Yo (haré) en futuro',  'saq', type: 'suffix', exQ: 'Mikusaq',      exE: 'Yo comeré'),
      _item('-nki', 'Tú (harás) en futuro', 'nki', type: 'suffix', exQ: 'Mikunki',      exE: 'Tú comerás'),
      _item('-nqa', 'Él/Ella (hará)',        'nqa', type: 'suffix', exQ: 'Pay miku-nqa', exE: 'Él/Ella comerá'),
      _item('Paqarin','Mañana','pa-QA-rin', type: 'word', exQ: 'Paqarin hamusaq', exE: 'Mañana vendré', img: '', aud: ''),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE G: M17 Días, M18 Meses (+ lección meses v29)
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueG(Database db) async {
    await db.insert('modules', {
      'id': 17, 'name': 'Días y semanas', 'name_quechua': 'Punchaw, semana',
      'description': 'Los días de la semana en Quechua Chanka',
      'icon': 'calendar_today', 'level': 'intermedio', 'block': 'G',
      'block_name': 'Tiempo cronológico', 'order_index': 17,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FDias%20y%20semanas%2Fportada.jpg?alt=media&token=55519d31-770f-4378-9f6f-ddaf00e6b997',
    });
    final l23 = await db.insert('lessons', {
      'module_id': 17, 'title': 'Días de la semana', 'title_quechua': 'Semana punchawkuna',
      'theory': 'Los días combinan términos andinos con préstamos coloniales. Punchaw = día.',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l23, [
      _item('Killachaw',   'Lunes',     'KI-lla-chaw',   type: 'word', note: 'Killa (luna) + chaw (día)', img: '', aud: ''),
      _item('Atipachaw',   'Martes',    'a-TI-pa-chaw',  type: 'word', img: '', aud: ''),
      _item('Qoyllurchaw', 'Miércoles', 'QOY-llur-chaw', type: 'word', note: 'Qoyllur = estrella', img: '', aud: ''),
      _item('Illapachaw',  'Jueves',    'i-LLA-pa-chaw', type: 'word', note: 'Illapa = rayo/trueno', img: '', aud: ''),
      _item('Ch\'askachaw','Viernes',   'CHAS-ka-chaw',  type: 'word', note: 'Ch\'aska = Venus', img: '', aud: ''),
      _item('K\'uychichaw','Sábado',    'KUY-chi-chaw',  type: 'word', note: 'K\'uychi = arcoíris', img: '', aud: ''),
      _item('Intichaw',    'Domingo',   'IN-ti-chaw',    type: 'word', note: 'Inti (sol) + chaw (día)', img: '', aud: ''),
    ]);

    await db.insert('modules', {
      'id': 18, 'name': 'Meses y tiempo', 'name_quechua': 'Killa, qayna, paqarin',
      'description': 'Meses del año, expresiones temporales y cómo decir una fecha',
      'icon': 'date_range', 'level': 'intermedio', 'block': 'G',
      'block_name': 'Tiempo cronológico', 'order_index': 18,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FMeses%20y%20tiempo%2Fportada.jpg?alt=media&token=d4bfc7fd-8cd4-463f-9315-bcbcb6cb93e9',
    });
    final l24 = await db.insert('lessons', {
      'module_id': 18, 'title': 'Ayer, hoy, mañana', 'title_quechua': 'Qayna, kunan, paqarin',
      'theory': 'Expresiones temporales básicas en Quechua Chanka.',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l24, [
      _item('Qayna',           'Ayer',          'QAY-na',         type: 'word',   img: '', aud: ''),
      _item('Kunan',           'Hoy / Ahora',   'KU-nan',         type: 'word',   img: '', aud: ''),
      _item('Paqarin',         'Mañana',        'pa-QA-rin',      type: 'word',   img: '', aud: ''),
      _item('Qayna p\'unchaw', 'Anteayer',      'QAY-na PUN-chaw',type: 'phrase', img: '', aud: ''),
      _item('Hamuq p\'unchaw', 'Pasado mañana', 'HA-muq PUN-chaw',type: 'phrase', img: '', aud: ''),
      _item('Killa',           'Mes / Luna',    'KI-lla',         type: 'word',   note: _killaNote, img: '', aud: ''),
      _item('Wata',            'Año',           'WA-ta',          type: 'word',   exQ: 'Iskay wata', exE: 'Dos años', img: '', aud: ''),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE H: M19 Emociones, M20 Saludos, M21 Interjecciones
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueH(Database db) async {
    await db.insert('modules', {
      'id': 19, 'name': 'Estados de ánimo', 'name_quechua': 'Sonqo',
      'description': 'Emociones y estados de ánimo en Quechua Chanka',
      'icon': 'sentiment_satisfied', 'level': 'intermedio', 'block': 'H',
      'block_name': 'Conversación', 'order_index': 19,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FEstados%20de%20animo%2Fportada.jpg?alt=media&token=1d6da05d-e794-4bdc-9189-a066aa012fc2',
    });
    final l25 = await db.insert('lessons', {
      'module_id': 19, 'title': 'Cómo me siento', 'title_quechua': 'Imaynatan sonqoy kachkan',
      'theory': 'Para expresar emociones se usa la raíz del sentimiento + sufijo -mi: Kusinim (estoy alegre).',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l25, [
      _item('Kusiy',      'Alegría / Felicidad',  'KU-siy',        type: 'word', exQ: 'Kusimi kachkani',    exE: 'Estoy feliz',      img: '', aud: ''),
      _item('Llaki',      'Tristeza / Pena',      'LLA-ki',        type: 'word', exQ: 'Llakimi kachkani',   exE: 'Estoy triste',     img: '', aud: ''),
      _item('Phiña',      'Enojo / Rabia',        'PHI-ña',        type: 'word', exQ: 'Phiñami kachkani',   exE: 'Estoy enojado/a',  img: '', aud: ''),
      _item('Manchay',    'Miedo',                'MAN-chay',      type: 'word', exQ: 'Manchaymi kachkani', exE: 'Tengo miedo',      img: '', aud: ''),
      _item('Munayniyuq', 'Con ganas / Motivado', 'mu-NAY-ni-yuq', type: 'word', img: '', aud: ''),
      _item('Sayaylla',   'Cansado',              'sa-YAY-lla',    type: 'word', img: '', aud: ''),
    ]);

    await db.insert('modules', {
      'id': 20, 'name': 'Saludos y conversación', 'name_quechua': 'Napaykuy',
      'description': 'Saludos, despedidas y conversación básica',
      'icon': 'waving_hand', 'level': 'basico', 'block': 'H',
      'block_name': 'Conversación', 'order_index': 9,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2Fportada.jpg?alt=media&token=9825642b-d66c-479e-b0a0-3787416d3a7d',
    });
    final l26 = await db.insert('lessons', {
      'module_id': 20, 'title': 'Saludos del día', 'title_quechua': 'Napaykuykuna',
      // v29: sin referencia a "Municipalidad de Lima"
      'theory': 'Los saludos varían según la hora del día.',
      'lesson_type': 'conversation', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l26, [
      _item('Allin punchaw',       'Buenos días',       'a-LLIN PUN-chaw',         type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FAllin%20punchaw.jpg?alt=media&token=a565ad07-fbaa-439c-a0d3-0c45c084b35d',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Fallin_punchaw.mp3?alt=media&token=e679fd0c-cfb9-4ad2-9a5a-e5cee4fbbefa'),
      _item('Allin suka',          'Buenas tardes',     'a-LLIN SU-ka',            type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FAllin%20chisi.jpg?alt=media&token=b419b01d-9ad8-4354-860b-f1f7e9a3898d',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Fallin_chisi.mp3?alt=media&token=bc0d1cef-8680-4313-8685-2543e4899fcc'),
      _item('Allin tuta',          'Buenas noches',     'a-LLIN TU-ta',            type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FAllin%20tuta.jpg?alt=media&token=b6e9b9af-4f01-460b-93f0-d33878e83a24',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Fallin_tuta.mp3?alt=media&token=83b434e7-7808-41b9-9aa8-e5269d13c4c0'),
      _item('Imaynalla kachkanki?','¿Cómo estás?',     'i-MAY-na-lla kach-KAN-ki', type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FImaynalla%20kachkanki.jpg?alt=media&token=dd52bb11-3306-4087-bdbd-89eecc284f49',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Fimaynalla_kachkanki.mp3?alt=media&token=1f26ad2e-5498-4dc9-ad6e-a0de30ac3bd4'),
      _item('Allillanmi',          'Estoy bien',        'a-LLI-llan-mi',           type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FAllillanmi.jpg?alt=media&token=b33062ac-cf6b-4f36-bc43-bbe2e98b3744',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Fallillanmi.mp3?alt=media&token=9f10b582-ca49-4ab2-859d-face034a043e'),
      _item('Añay',                'Gracias',           'a-ÑAY',                   type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FA%C3%B1ay.jpg?alt=media&token=1856a873-282e-4ab4-afcd-11d38f0f5dcc',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Fa%C3%B1ay.mp3?alt=media&token=ff263cf8-d220-4cdd-93c0-e5daf9c81a4a'),
      _item('Tupananchiskama',     'Hasta luego',       'tu-pa-NAN-chis-KA-ma',    type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FTupananchiskama.jpg?alt=media&token=e099f6b5-236c-4d85-80c2-3b86305de312',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Ftupananchiskama.mp3?alt=media&token=c0a4eb40-889a-427a-a0bf-46fef5d0d49d'),
      _item('Imataq sutiyki?',     '¿Cómo te llamas?', 'i-MA-taq su-TIY-ki',      type: 'phrase',
          img: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FSaludos%20y%20Cortes%C3%ADa%2FImataq%20sutiyki.jpg?alt=media&token=27912077-a9b1-4e52-9af8-16a4a53e5c5a',
          aud: 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/audio%2FSaludos%2Fimataq_sutiyki.mp3?alt=media&token=5c0efecd-bda6-4390-bc8a-375c848fcaf4'),
    ]);

    await db.insert('modules', {
      'id': 21, 'name': 'Interjecciones', 'name_quechua': 'Achakaw!',
      'description': 'Expresiones emocionales e interjecciones quechuas',
      'icon': 'record_voice_over', 'level': 'intermedio', 'block': 'H',
      'block_name': 'Conversación', 'order_index': 20,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FInterjecciones%2Fportada.jpg?alt=media&token=eeb2b0b0-d470-4599-976f-b58879c48f3f',
    });
    final l27 = await db.insert('lessons', {
      'module_id': 21, 'title': '¡Expresiones quechuas!',
      'title_quechua': 'Achakaw, Atataw, Ananaw, Achachay...',
      'theory': 'Las interjecciones transmiten emociones de forma inmediata. '
          'Son únicas en el Quechua y muy usadas en la vida andina diaria.',
      'lesson_type': 'conversation', 'order_index': 1, 'xp_reward': 10,
    });
    await _insertItems(db, l27, [
      _item('Achakaw!',  '¡Ay! / ¡Qué dolor!',        'a-CHA-kaw',  type: 'phrase', note: 'Expresión de dolor o sorpresa negativa',             img: '', aud: ''),
      _item('Ananaw!',   '¡Qué rico! / ¡Qué bonito!',  'a-NA-naw',   type: 'phrase', note: 'Expresión de deleite o admiración',                  img: '', aud: ''),
      _item('Atataw!',   '¡Qué feo! / ¡Qué asco!',     'a-TA-taw',   type: 'phrase', note: 'Expresión de rechazo o disgusto',                    img: '', aud: ''),
      _item('Achachay!', '¡Qué frío!',                  'a-CHA-chay', type: 'phrase', note: 'Expresión de frío intenso (MINEDU) — muy usada en los Andes', img: '', aud: ''),
      _item('Alalaw!',   '¡Qué frío! (muy intenso)',    'a-LA-law',   type: 'phrase', note: 'Expresa frío extremo, más intenso que Achachay',     img: '', aud: ''),
      _item('Qayniy!',   '¡Qué calor!',                 'QAY-niy',    type: 'phrase', note: 'Expresión de calor intenso — complemento de Achachay',img: '', aud: ''),
      _item('Arí',       'Sí',                          'A-rí',       type: 'word',   img: '', aud: ''),
      _item('Manan',     'No',                          'MA-nan',     type: 'word',   note: 'La negación completa es Manam...chu', img: '', aud: ''),
      _item('Ari chayá!','¡Claro que sí!',              'a-RÍ cha-YÁ',type: 'phrase', img: '', aud: ''),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE I: M22 Preguntas básicas, M23 Imayna
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueI(Database db) async {
    await db.insert('modules', {
      'id': 22, 'name': 'Preguntas básicas', 'name_quechua': 'Ima, Pi, May, Hayka',
      'description': 'Palabras interrogativas fundamentales del Quechua Chanka',
      'icon': 'quiz', 'level': 'intermedio', 'block': 'I',
      'block_name': 'Sistema de preguntas', 'order_index': 21,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPreguntas%20basicas%2Fportada.jpg?alt=media&token=a847e8e3-e046-4389-83e6-fd24d1b43c1f',
    });
    final l28 = await db.insert('lessons', {
      'module_id': 22, 'title': 'Las preguntas fundamentales',
      'title_quechua': 'Tapukuykunap kallariy',
      'theory': 'Palabras interrogativas + sufijos:\n• Ima = Qué · Pi = Quién\n• May = Dónde · Hayka = Cuánto',
      'lesson_type': 'conversation', 'order_index': 1, 'xp_reward': 12,
    });
    await _insertItems(db, l28, [
      _item('Imataq?', '¿Qué?',             'i-MA-taq', type: 'phrase', exQ: 'Imataq kay?',            exE: '¿Qué es esto?',         img: '', aud: ''),
      _item('Pitaq?',  '¿Quién?',           'PI-taq',   type: 'phrase', exQ: 'Pitaq pay?',             exE: '¿Quién es él/ella?',    img: '', aud: ''),
      _item('Maypi?',  '¿Dónde?',           'MAY-pi',   type: 'phrase', exQ: 'Maypi kachkanki?',       exE: '¿Dónde estás?',         img: '', aud: ''),
      _item('Haykaq?', '¿Cuántos/Cuánto?',  'HAY-kaq',  type: 'phrase', exQ: 'Haykaq watayuqmi kanki?',exE: '¿Cuántos años tienes?', img: '', aud: ''),
      _item('Imayna?', '¿Cómo?',            'i-MAY-na', type: 'phrase', exQ: 'Imaynalla kachkanki?',   exE: '¿Cómo estás?',          img: '', aud: ''),
      _item('Imaq?',   '¿Para qué/Por qué?','I-maq',    type: 'phrase', exQ: 'Imaqmi hamurqanki?',     exE: '¿Para qué viniste?',    img: '', aud: ''),
    ]);

    await db.insert('modules', {
      'id': 23, 'name': 'Imayna — Cómo', 'name_quechua': 'Imayna',
      'description': 'Preguntas de modo y construcciones con Imayna',
      'icon': 'help', 'level': 'avanzado', 'block': 'I',
      'block_name': 'Sistema de preguntas', 'order_index': 26,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FImayna-como%2Fportada.jpg?alt=media&token=e956b6de-56df-4eea-9479-9d578cefa0ee',
    });
    final l29 = await db.insert('lessons', {
      'module_id': 23, 'title': '¿Cómo? — Construyendo descripciones',
      'title_quechua': 'Imaynata rimay',
      'theory': 'Imayna (¿Cómo?) + -ta para descripción:\nImaynatam kay? = ¿Cómo es esto?\nImaynata llamkanki? = ¿Cómo trabajas?',
      'lesson_type': 'conversation', 'order_index': 1, 'xp_reward': 15,
    });
    await _insertItems(db, l29, [
      _item('Imaynatam?', '¿Cómo es? (descripción)', 'i-may-NA-tam',  type: 'phrase', exQ: 'Imaynatam kay allqu?',  exE: '¿Cómo es este perro?',    img: '', aud: ''),
      _item('Imaynata?',  '¿Cómo? (modo)',           'i-may-NA-ta',   type: 'phrase', exQ: 'Imaynata llamkanki?',   exE: '¿Cómo trabajas?',         img: '', aud: ''),
      _item('Imaynallas?','¿Cómo estás? (informal)', 'i-may-NA-llas', type: 'phrase', exQ: 'Imaynallas kachkanki?', exE: '¿Cómo estás? (informal)', img: '', aud: ''),
    ]);
  }

  // ────────────────────────────────────────────────────────────────
  // BLOQUE J: M26 Palabras prestadas
  // ────────────────────────────────────────────────────────────────
  Future<void> _populateBloqueJ(Database db) async {
    await _insertM26(db);
  }

  Future<void> _insertM26(Database db) async {
    await db.insert('modules', {
      'id': 26, 'name': 'Palabras prestadas', 'name_quechua': 'Mañay simikuna',
      'description': '¡Ya hablas quechua! Y cómo el quechua abraza el mundo moderno',
      'icon': 'translate', 'level': 'intermedio', 'block': 'C',
      'block_name': 'Gramática clave', 'order_index': 22,
      'image_path': 'https://firebasestorage.googleapis.com/v0/b/ra-quechua-app.firebasestorage.app/o/images%2FPalabras%20prestadas%2Fportada.jpg?alt=media&token=46073a06-c388-40f9-bedd-cd36ec1e548f',
    });
    final l1 = await db.insert('lessons', {
      'module_id': 26, 'title': '¡Ya hablas quechua sin saberlo!',
      'title_quechua': 'Manaña yachaspayki qichwa simiyta rimachkanki',
      'theory':
      'Muchas palabras del español peruano y mundial vienen del Quechua Chanka.\n'
          'Durante siglos, el quechua enriqueció al español con cientos de palabras.\n\n'
          'Estas palabras que ya usas en tu vida diaria son quechua puro:\n'
          '• papa, llama, cóndor, alpaca, puma\n'
          '• mate, cancha, choclo, palta, carpa, calato\n\n'
          '¡El quechua está en tu mesa, en tu cocina y en tu vocabulario!',
      'lesson_type': 'vocabulary', 'order_index': 1, 'xp_reward': 12,
    });
    final quechuismos = [
      ('Papa',   'Papa / Patata',         'PA-pa',    'Papata mikuni',  'Como papa',          'El quechua "papa" conquistó el mundo — es igual en decenas de idiomas'),
      ('Llama',  'Llama (animal)',         'LLA-ma',   'Llama sumaqmi',  'La llama es hermosa','Uno de los nombres más reconocidos del mundo andino, adoptado globalmente'),
      ('Kuntur', 'Cóndor',                'KUN-tur',  'Kuntur hatunmi', 'El cóndor es grande','Kuntur → cóndor en español, inglés (condor) y casi todos los idiomas'),
      ('Paqu',   'Alpaca',                'PA-qu',    'Paqup millwan',  'Lana de alpaca',     'Paqu → alpaca, una de las fibras más exportadas del Perú (MINEDU pág. 91)'),
      ('Puma',   'Puma / León americano', 'PU-ma',    'Puma kallpasapam','El puma es fuerte', 'Puma es una de las palabras quechuas más conocidas mundialmente'),
      ('Kancha', 'Cancha',                'KAN-cha',  'Pukllana kancha','Cancha de juego',    'Kancha (espacio abierto) → cancha en el español peruano y chileno'),
      ('Chuqllu','Choclo',                'CHUQ-llu', 'Chuqlluta yanuy','Cocinar choclo',     'Chuqllu → choclo, la forma peruana de decir maíz tierno'),
      ('Palta',  'Palta / Aguacate',      'PAL-ta',   'Palta misk\'im', 'La palta es rica',   'Palta es el nombre quechua del aguacate — usado en todo Sudamérica'),
      ('Qalata', 'Calato (desnudo)',       'qa-LA-ta', 'Wawa qalatan',  'El bebé está desnudo','Qalata → calato, muy usada en el español peruano informal'),
      ('Karpa',  'Carpa (toldo/tienda)',  'KAR-pa',   'Karpapin puñuni','Duermo en la carpa', 'Karpa → carpa en español, originalmente un toldo andino'),
    ];
    for (var i = 0; i < quechuismos.length; i++) {
      final (q, e, ph, exQ, exE, note) = quechuismos[i];
      await db.insert('items', {
        'lesson_id': l1, 'item_type': 'word',
        'content_quechua': q, 'content_spanish': e, 'phonetic': ph,
        'example_quechua': exQ, 'example_spanish': exE, 'note': note,
        'image_path': '', 'audio_path': '', 'model_3d_path': '', 'order_index': i,
      });
    }
    final l2 = await db.insert('lessons', {
      'module_id': 26, 'title': 'El quechua y el mundo moderno',
      'title_quechua': 'Qichwa simi kunan pachapi',
      'theory':
      'El Quechua Chanka es una lengua viva que sigue creciendo.\n\n'
          'Para conceptos modernos sin equivalente quechua:\n'
          'usa la palabra española + sufijos quechuas:\n'
          '  auto + -y = autoy (mi auto)\n'
          '  celular + -pi = celularpi (en el celular)\n\n'
          'REGLA CLAVE:\n'
          '✅ Si existe palabra quechua → úsala siempre\n'
          '   allqu (no "pero"), misi (no "gatu"), wasi (no "kasa")\n\n'
          '📱 Si NO existe equivalente → español + sufijo quechua',
      'lesson_type': 'grammar', 'order_index': 2, 'xp_reward': 15,
    });
    final modernItems = [
      ('Autoy',          'Mi auto',             'au-TO-y',          'phrase', 'Autoy pisiparun',          'Mi auto se averió',          '🆕 Auto + sufijo -y. Sin equivalente quechua propio.'),
      ('Celularpi',      'En el celular',        'ce-lu-LAR-pi',     'phrase', 'Celularpicha qhawani',     'Miro en el celular',         '🆕 Celular + sufijo -pi.'),
      ('Televisiónpi',   'En la televisión',     'te-le-vi-SIÓN-pi', 'phrase', 'Televisiónpi qhawani',    'Veo en la televisión',       '🆕 Televisión + sufijo -pi.'),
      ('Computadorawan', 'Con la computadora',   'com-pu-ta-DO-ra-wan','phrase','Computadorawan llamkani', 'Trabajo con la computadora', '🆕 Computadora + sufijo -wan (con).'),
      ('Hospitalman',    'Al hospital',          'hos-pi-TAL-man',   'phrase', 'Hospitalman risaq',        'Iré al hospital',            '🆕 Hospital + sufijo -man (hacia/a).'),
      ('Allqu ✓',        'Usa: Allqu (no "pero")','ALL-qu',          'word',   'Allquymi wasimpi kachkan', 'Mi perro está en casa',      '✅ USA Allqu. El préstamo "pero" NO se usa.'),
      ('Misi ✓',         'Usa: Misi (no "gatu")', 'MI-si',           'word',   'Misiqa pukllachkan',       'El gato está jugando',       '✅ USA Misi — MINEDU Simi Qullqa pág. 79.'),
      ('Wasi ✓',         'Usa: Wasi (no "kasa")', 'WA-si',           'word',   'Wasiy hatunmi',            'Mi casa es grande',          '✅ USA Wasi.'),
      ('Llamkay ✓',      'Usa: Llamkay',         'LLAM-kay',         'word',   'Ñuqa llamkani',            'Yo trabajo',                 '✅ USA Llamkay.'),
    ];
    for (var i = 0; i < modernItems.length; i++) {
      final (q, e, ph, type, exQ, exE, note) = modernItems[i];
      await db.insert('items', {
        'lesson_id': l2, 'item_type': type,
        'content_quechua': q, 'content_spanish': e, 'phonetic': ph,
        'example_quechua': exQ, 'example_spanish': exE, 'note': note,
        'image_path': '', 'audio_path': '', 'model_3d_path': '', 'order_index': i,
      });
    }
  }

  // ================================================================
  // HELPERS INTERNOS
  // ================================================================
  Map<String, dynamic> _item(
      String quechua, String spanish, String phonetic, {
        String type = 'word',
        String? exQ, String? exE, String? note,
        String? img, String? aud, String? model,
      }) {
    return {
      'item_type': type,
      'content_quechua': quechua, 'content_spanish': spanish, 'phonetic': phonetic,
      'example_quechua': exQ, 'example_spanish': exE, 'note': note,
      'image_path': img ?? '', 'audio_path': aud ?? '', 'model_3d_path': model ?? '',
    };
  }

  Future<void> _insertItems(Database db, int lessonId, List<Map<String, dynamic>> items) async {
    for (var i = 0; i < items.length; i++) {
      await db.insert('items', {'lesson_id': lessonId, 'order_index': i, ...items[i]});
    }
  }

  // ================================================================
  // CRUD — MÓDULOS
  // ================================================================
  Future<List<ModuleModel>> getAllModules() async {
    final db = await database;
    final result = await db.query('modules', orderBy: 'order_index');
    return result.map((m) => ModuleModel.fromMap(m)).toList();
  }

  Future<List<ModuleModel>> getModulesByLevel(String level) async {
    final db = await database;
    final result = await db.query('modules',
        where: 'level = ?', whereArgs: [level], orderBy: 'order_index');
    return result.map((m) => ModuleModel.fromMap(m)).toList();
  }

  // ================================================================
  // CRUD — LECCIONES
  // ================================================================
  Future<List<LessonModel>> getLessonsByModule(int moduleId) async {
    final db = await database;
    final result = await db.query('lessons',
        where: 'module_id = ?', whereArgs: [moduleId], orderBy: 'order_index');
    return result.map((m) => LessonModel.fromMap(m)).toList();
  }

  Future<LessonModel?> getLessonById(int lessonId) async {
    final db = await database;
    final result = await db.query('lessons', where: 'id = ?', whereArgs: [lessonId]);
    if (result.isEmpty) return null;
    return LessonModel.fromMap(result.first);
  }

  // ================================================================
  // CRUD — ITEMS
  // ================================================================
  Future<List<ItemModel>> getItemsByLesson(int lessonId) async {
    final db = await database;
    final result = await db.query('items',
        where: 'lesson_id = ?', whereArgs: [lessonId], orderBy: 'order_index');
    return result.map((m) => ItemModel.fromMap(m)).toList();
  }

  Future<List<ItemModel>> getItemsByModule(int moduleId) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT i.* FROM items i
      INNER JOIN lessons l ON i.lesson_id = l.id
      WHERE l.module_id = ?
      ORDER BY l.order_index, i.order_index
    ''', [moduleId]);
    return result.map((m) => ItemModel.fromMap(m)).toList();
  }

  Future<int> getTotalItemsInLesson(int lessonId) async {
    final db = await database;
    final result = await db.rawQuery(
        'SELECT COUNT(*) as count FROM items WHERE lesson_id = ?', [lessonId]);
    return result.first['count'] as int;
  }

  // ================================================================
  // CRUD — PROGRESO DE LECCIONES
  // ================================================================
  Future<LessonProgressModel?> getLessonProgress(int userId, int lessonId) async {
    final db = await database;
    final result = await db.query('lesson_progress',
        where: 'user_id = ? AND lesson_id = ?', whereArgs: [userId, lessonId]);
    if (result.isEmpty) return null;
    return LessonProgressModel.fromMap(result.first);
  }

  Future<void> updateLessonProgress({
    required int userId, required int lessonId,
    required double score, required int xpEarned,
  }) async {
    final db = await database;
    final existing = await getLessonProgress(userId, lessonId);
    final stars = LessonProgressModel.calculateStars(score);
    final isCompleted = score >= 50.0;
    if (existing == null) {
      await db.insert('lesson_progress', {
        'user_id': userId, 'lesson_id': lessonId,
        'is_completed': isCompleted ? 1 : 0,
        'best_score': score, 'attempts': 1, 'stars': stars,
        'xp_earned': xpEarned, 'last_attempt': DateTime.now().toIso8601String(),
      });
    } else {
      await db.update('lesson_progress', {
        'is_completed': (isCompleted || existing.isCompleted) ? 1 : 0,
        'best_score': score > existing.bestScore ? score : existing.bestScore,
        'attempts': existing.attempts + 1,
        'stars': stars > existing.stars ? stars : existing.stars,
        'xp_earned': existing.xpEarned + xpEarned,
        'last_attempt': DateTime.now().toIso8601String(),
      }, where: 'user_id = ? AND lesson_id = ?', whereArgs: [userId, lessonId]);
    }
    await db.rawUpdate(
        'UPDATE users SET xp_total = xp_total + ? WHERE id = ?', [xpEarned, userId]);
  }

  Future<double> getModuleCompletionPercentage(int userId, int moduleId) async {
    final lessons = await getLessonsByModule(moduleId);
    if (lessons.isEmpty) return 0.0;
    int completed = 0;
    for (final lesson in lessons) {
      final progress = await getLessonProgress(userId, lesson.id!);
      if (progress?.isCompleted == true) completed++;
    }
    return (completed / lessons.length) * 100;
  }

  // ================================================================
  // CRUD — EVALUACIONES
  // ================================================================
  Future<int> insertEvaluation(EvaluationModel evaluation) async {
    final db = await database;
    return await db.insert('evaluations', evaluation.toMap());
  }

  Future<List<EvaluationModel>> getAllEvaluations() async {
    final db = await database;
    final result = await db.query('evaluations', orderBy: 'completed_at DESC');
    return result.map((m) => EvaluationModel.fromMap(m)).toList();
  }

  Future<double> getBestEvaluationScore(int moduleId) async {
    final db = await database;
    final result = await db.rawQuery(
        'SELECT MAX(percentage) as best FROM evaluations WHERE module_id = ? AND user_id = 1',
        [moduleId]);
    if (result.isEmpty || result.first['best'] == null) return 0.0;
    return (result.first['best'] as num).toDouble();
  }

  // ================================================================
  // CRUD — USUARIOS
  // ================================================================
  Future<Map<String, dynamic>?> getUser(int userId) async {
    final db = await database;
    final result = await db.query('users', where: 'id = ?', whereArgs: [userId]);
    return result.isEmpty ? null : result.first;
  }

  Future<void> close() async {
    final db = await database;
    db.close();
  }
}
