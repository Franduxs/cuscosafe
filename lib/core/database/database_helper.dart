import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// DatabaseHelper implementa el patrón Singleton para la base de datos local SQLite.
/// Soporta la arquitectura Offline-First (Store & Forward) para operar en los cañones
/// urbanos de piedra del Centro Histórico de Cusco donde la señal 4G/datos es discontinua.
class DatabaseHelper {
  static const String _dbName = 'cuscosafe_local.db';
  static const int _dbVersion = 2;

  // Nombres de Tablas
  static const String tableLocations = 'offline_locations';
  static const String tableSosEvents = 'sos_events';

  DatabaseHelper._internal();
  static final DatabaseHelper instance = DatabaseHelper._internal();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final String dbPath = await getDatabasesPath();
    final String path = join(dbPath, _dbName);

    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // 1. Tabla de Ubicaciones Offline del Turista
    await db.execute('''
      CREATE TABLE $tableLocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tour_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        accuracy REAL NOT NULL,
        speed REAL NOT NULL,
        timestamp INTEGER NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 2. Tabla de Eventos Críticos de Emergencia (Botón SOS)
    await db.execute('''
      CREATE TABLE $tableSosEvents (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tour_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        battery_level INTEGER,
        timestamp INTEGER NOT NULL,
        status TEXT NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0,
        remote_id TEXT,
        attended_by TEXT,
        attended_at INTEGER,
        was_offline_captured INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // Índices B-Tree para optimizar las consultas asíncronas de Store & Forward
    await db.execute(
      'CREATE INDEX idx_locations_sync ON $tableLocations (is_synced);',
    );
    await db.execute(
      'CREATE INDEX idx_sos_sync ON $tableSosEvents (is_synced);',
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final List<Map<String, dynamic>> columns =
          await db.rawQuery('PRAGMA table_info($tableSosEvents);');
      final Set<String> existingNames =
          columns.map((c) => c['name']?.toString() ?? '').toSet();

      final Map<String, String> newColumns = <String, String>{
        'remote_id': 'TEXT',
        'attended_by': 'TEXT',
        'attended_at': 'INTEGER',
        'was_offline_captured': 'INTEGER NOT NULL DEFAULT 0',
      };

      for (final entry in newColumns.entries) {
        if (!existingNames.contains(entry.key)) {
          await db.execute(
            'ALTER TABLE $tableSosEvents ADD COLUMN ${entry.key} ${entry.value};',
          );
        }
      }
    }
  }

  // ==========================================
  // OPERACIONES CRUD: POSICIONES GPS
  // ==========================================

  /// Inserta una nueva lectura de ubicación capturada en segundo plano
  Future<int> insertLocation(Map<String, dynamic> locationData) async {
    final Database db = await database;
    return db.insert(
      tableLocations,
      locationData,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Retorna puntos pendientes de sincronización hacia el backend REST
  Future<List<Map<String, dynamic>>> getUnsyncedLocations({int limit = 50}) async {
    final Database db = await database;
    return db.query(
      tableLocations,
      where: 'is_synced = ?',
      whereArgs: <Object?>[0],
      orderBy: 'timestamp ASC',
      limit: limit,
    );
  }

  /// Retorna el conteo exacto de puntos pendientes de sincronización
  Future<int> getUnsyncedLocationsCount() async {
    final Database db = await database;
    final List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT COUNT(*) FROM $tableLocations WHERE is_synced = 0;',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Marca registros como sincronizados después de transmitirlos con éxito al servidor
  Future<int> markLocationsAsSynced(List<int> ids) async {
    if (ids.isEmpty) return 0;
    final Database db = await database;
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    return db.update(
      tableLocations,
      <String, Object?>{'is_synced': 1},
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// Depuración preventiva de datos antiguos ya sincronizados (>48 horas) para liberar memoria
  Future<int> purgeOldSyncedLocations(int olderThanTimestamp) async {
    final Database db = await database;
    return db.delete(
      tableLocations,
      where: 'is_synced = 1 AND timestamp < ?',
      whereArgs: <Object?>[olderThanTimestamp],
    );
  }

  // ==========================================
  // OPERACIONES CRUD: EVENTOS SOS
  // ==========================================

  /// Registra el evento SOS inmediatamente de forma local
  Future<int> insertSosEvent(Map<String, dynamic> sosData) async {
    final Database db = await database;
    return db.insert(
      tableSosEvents,
      sosData,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Retorna eventos SOS pendientes de envío
  Future<List<Map<String, dynamic>>> getUnsyncedSosEvents() async {
    final Database db = await database;
    return db.query(
      tableSosEvents,
      where: 'is_synced = ?',
      whereArgs: <Object?>[0],
      orderBy: 'timestamp ASC',
    );
  }

  /// Retorna el último evento SOS local registrado para un turista
  Future<Map<String, dynamic>?> getLatestSosEventForUser(String userId) async {
    final Database db = await database;
    final List<Map<String, dynamic>> rows = await db.query(
      tableSosEvents,
      where: 'user_id = ?',
      whereArgs: <Object?>[userId],
      orderBy: 'timestamp DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  /// Marca un evento SOS como sincronizado y opcionalmente guarda su remote_id y estado
  Future<int> markSosEventAsSynced(
    int id, {
    String? remoteId,
    String status = 'SENT',
  }) async {
    final Database db = await database;
    return db.update(
      tableSosEvents,
      <String, Object?>{
        'is_synced': 1,
        'status': status,
        if (remoteId != null) 'remote_id': remoteId,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Actualiza el estado local de atención SOS a partir de la respuesta del servidor
  Future<int> updateSosEventFromRemote({
    required String userId,
    String? remoteId,
    required String status,
    String? attendedBy,
    DateTime? attendedAt,
  }) async {
    final Database db = await database;
    final Map<String, Object?> values = <String, Object?>{
      'status': status,
      'is_synced': 1,
      if (remoteId != null) 'remote_id': remoteId,
      if (attendedBy != null) 'attended_by': attendedBy,
      if (attendedAt != null) 'attended_at': attendedAt.millisecondsSinceEpoch,
    };

    if (remoteId != null && remoteId.isNotEmpty) {
      final int updatedByRemote = await db.update(
        tableSosEvents,
        values,
        where: 'remote_id = ?',
        whereArgs: <Object?>[remoteId],
      );
      if (updatedByRemote > 0) return updatedByRemote;
    }

    final Map<String, dynamic>? latest = await getLatestSosEventForUser(userId);
    if (latest == null || latest['id'] == null) return 0;

    return db.update(
      tableSosEvents,
      values,
      where: 'id = ?',
      whereArgs: <Object?>[latest['id']],
    );
  }

  /// Cierre de la conexión
  Future<void> close() async {
    final Database? db = _database;
    if (db != null && db.isOpen) {
      await db.close();
      _database = null;
    }
  }
}
