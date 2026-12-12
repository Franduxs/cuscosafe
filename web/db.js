import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

export function resolveDbPath({ dbFile, dataFile, baseDir }) {
  if (dbFile) return dbFile;
  if (process.env.CUSCOSAFE_DB_FILE) return process.env.CUSCOSAFE_DB_FILE;
  if (dataFile) {
    return dataFile.endsWith('.json')
      ? dataFile.replace(/\.json$/i, '.db')
      : `${dataFile}.db`;
  }
  return path.join(baseDir, 'data', 'cuscosafe.db');
}

export function openCuscoSafeDb(dbPath) {
  if (dbPath !== ':memory:') {
    fs.mkdirSync(path.dirname(dbPath), { recursive: true });
  }
  const db = new DatabaseSync(dbPath);
  db.exec('PRAGMA journal_mode = WAL;');
  db.exec('PRAGMA synchronous = NORMAL;');
  db.exec('PRAGMA foreign_keys = ON;');

  db.exec(`
    CREATE TABLE IF NOT EXISTS tours (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      technician_name TEXT NOT NULL,
      status TEXT NOT NULL,
      exceptional_access_json TEXT NOT NULL,
      created_at TEXT,
      updated_at TEXT
    );

    CREATE TABLE IF NOT EXISTS tourists (
      id TEXT PRIMARY KEY,
      tour_id TEXT NOT NULL,
      name TEXT NOT NULL,
      consent_authorized INTEGER NOT NULL DEFAULT 0,
      consent_updated_at TEXT,
      last_location_json TEXT,
      last_message TEXT,
      last_message_at TEXT
    );

    CREATE TABLE IF NOT EXISTS locations_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tourist_id TEXT NOT NULL,
      tour_id TEXT NOT NULL,
      lat REAL NOT NULL,
      lng REAL NOT NULL,
      accuracy REAL,
      captured_at TEXT NOT NULL,
      received_at TEXT NOT NULL,
      source TEXT,
      message TEXT
    );

    CREATE INDEX IF NOT EXISTS idx_locations_tour_id ON locations_history(tour_id);
    CREATE INDEX IF NOT EXISTS idx_locations_tourist_id ON locations_history(tourist_id);

    CREATE TABLE IF NOT EXISTS sos_events (
      id TEXT PRIMARY KEY,
      tour_id TEXT NOT NULL,
      tourist_id TEXT NOT NULL,
      tourist_name TEXT,
      message TEXT,
      status TEXT NOT NULL,
      created_at TEXT NOT NULL,
      received_at TEXT,
      attended_at TEXT,
      attended_by TEXT,
      lat REAL,
      lng REAL,
      extra_json TEXT
    );

    CREATE INDEX IF NOT EXISTS idx_sos_tour_id ON sos_events(tour_id);

    CREATE TABLE IF NOT EXISTS schedules (
      id TEXT PRIMARY KEY,
      tour_id TEXT NOT NULL,
      title TEXT NOT NULL,
      complex_name TEXT,
      scheduled_at TEXT NOT NULL,
      status TEXT NOT NULL,
      created_by TEXT,
      updated_at TEXT
    );

    CREATE TABLE IF NOT EXISTS exceptional_access_logs (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tour_id TEXT NOT NULL,
      action TEXT NOT NULL,
      actor TEXT,
      reason TEXT,
      created_at TEXT NOT NULL,
      extra_json TEXT
    );

    CREATE TABLE IF NOT EXISTS operator_sessions (
      token TEXT PRIMARY KEY,
      username TEXT NOT NULL,
      role TEXT NOT NULL,
      tour_id TEXT,
      created_at TEXT NOT NULL,
      expires_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS auth_audit_logs (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      username TEXT,
      role TEXT,
      action TEXT NOT NULL,
      ip TEXT,
      user_agent TEXT,
      created_at TEXT NOT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_auth_audit_created ON auth_audit_logs(id DESC);
  `);

  const ensureColumn = (table, column, typeSql) => {
    const cols = db.prepare(`PRAGMA table_info(${table})`).all();
    if (!cols.some((c) => c.name === column)) {
      db.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${typeSql};`);
    }
  };

  ensureColumn('tourists', 'last_message', 'TEXT');
  ensureColumn('tourists', 'last_message_at', 'TEXT');
  ensureColumn('locations_history', 'message', 'TEXT');
  ensureColumn('operator_sessions', 'tour_id', 'TEXT');

  return db;
}

export function isDbEmpty(db) {
  const row = db.prepare('SELECT COUNT(*) AS cnt FROM tours').get();
  return !row || row.cnt === 0;
}

export function loadStateFromDb(db) {
  if (isDbEmpty(db)) return null;

  const tours = {};
  const tourRows = db.prepare('SELECT * FROM tours').all();
  for (const r of tourRows) {
    tours[r.id] = {
      id: r.id,
      name: r.name,
      technicianName: r.technician_name,
      status: r.status,
      exceptionalAccess: JSON.parse(r.exceptional_access_json || 'null'),
      createdAt: r.created_at || undefined,
      updatedAt: r.updated_at || undefined
    };
  }

  const locationRows = db
    .prepare('SELECT * FROM locations_history ORDER BY id ASC')
    .all();
  const historyByTourist = new Map();
  for (const lr of locationRows) {
    if (!historyByTourist.has(lr.tourist_id)) {
      historyByTourist.set(lr.tourist_id, []);
    }
    historyByTourist.get(lr.tourist_id).push({
      lat: lr.lat,
      lng: lr.lng,
      accuracy: lr.accuracy ?? null,
      capturedAt: lr.captured_at,
      receivedAt: lr.received_at,
      source: lr.source || undefined,
      message: lr.message || undefined
    });
  }

  const touristRows = db.prepare('SELECT * FROM tourists').all();
  const tourists = touristRows.map((tr) => ({
    id: tr.id,
    tourId: tr.tour_id,
    name: tr.name,
    consentAuthorized: Boolean(tr.consent_authorized),
    consentUpdatedAt: tr.consent_updated_at || null,
    lastLocation: tr.last_location_json ? JSON.parse(tr.last_location_json) : null,
    lastMessage: tr.last_message || null,
    lastMessageAt: tr.last_message_at || null,
    locationHistory: historyByTourist.get(tr.id) || []
  }));

  const sosRows = db.prepare('SELECT * FROM sos_events').all();
  const sosEvents = sosRows.map((sr) => {
    const extra = sr.extra_json ? JSON.parse(sr.extra_json) : {};
    return {
      ...extra,
      id: sr.id,
      tourId: sr.tour_id,
      touristId: sr.tourist_id,
      touristName: sr.tourist_name || undefined,
      message: sr.message || undefined,
      status: sr.status,
      createdAt: sr.created_at,
      receivedAt: sr.received_at || undefined,
      attendedAt: sr.attended_at || null,
      attendedBy: sr.attended_by || null,
      lat: sr.lat ?? undefined,
      lng: sr.lng ?? undefined
    };
  });

  const scheduleRows = db.prepare('SELECT * FROM schedules').all();
  const schedules = scheduleRows.map((sc) => ({
    id: sc.id,
    tourId: sc.tour_id,
    title: sc.title,
    complexName: sc.complex_name || undefined,
    scheduledAt: sc.scheduled_at,
    status: sc.status,
    createdBy: sc.created_by || undefined,
    updatedAt: sc.updated_at || undefined
  }));

  const logRows = db
    .prepare('SELECT * FROM exceptional_access_logs ORDER BY id ASC')
    .all();
  const exceptionalAccessLogs = logRows.map((lg) => {
    const extra = lg.extra_json ? JSON.parse(lg.extra_json) : {};
    return {
      ...extra,
      tourId: lg.tour_id,
      action: lg.action,
      actor: lg.actor || undefined,
      reason: lg.reason || undefined,
      createdAt: lg.created_at
    };
  });

  return {
    tours,
    tourists,
    sosAlerts: sosEvents,
    schedules,
    exceptionalAccessLogs
  };
}

export function persistStateToDb(db, store) {
  db.exec('BEGIN IMMEDIATE;');
  try {
    db.exec(`
      DELETE FROM locations_history;
      DELETE FROM tourists;
      DELETE FROM sos_events;
      DELETE FROM schedules;
      DELETE FROM exceptional_access_logs;
      DELETE FROM tours;
    `);

    const insertTour = db.prepare(`
      INSERT INTO tours (id, name, technician_name, status, exceptional_access_json, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)
    `);
    for (const tour of Object.values(store.tours || {})) {
      insertTour.run(
        tour.id,
        tour.name,
        tour.technicianName || '',
        tour.status || 'activo',
        JSON.stringify(tour.exceptionalAccess ?? null),
        tour.createdAt || null,
        tour.updatedAt || null
      );
    }

    const insertTourist = db.prepare(`
      INSERT INTO tourists (id, tour_id, name, consent_authorized, consent_updated_at, last_location_json, last_message, last_message_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    `);
    const insertLocation = db.prepare(`
      INSERT INTO locations_history (tourist_id, tour_id, lat, lng, accuracy, captured_at, received_at, source, message)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);

    for (const t of store.tourists || []) {
      insertTourist.run(
        t.id,
        t.tourId,
        t.name,
        t.consentAuthorized ? 1 : 0,
        t.consentUpdatedAt || null,
        t.lastLocation ? JSON.stringify(t.lastLocation) : null,
        t.lastMessage || null,
        t.lastMessageAt || null
      );
      for (const loc of t.locationHistory || []) {
        if (typeof loc.lat === 'number' && typeof loc.lng === 'number') {
          insertLocation.run(
            t.id,
            t.tourId,
            loc.lat,
            loc.lng,
            loc.accuracy ?? null,
            loc.capturedAt || loc.receivedAt || new Date().toISOString(),
            loc.receivedAt || loc.capturedAt || new Date().toISOString(),
            loc.source || null,
            loc.message || null
          );
        }
      }
    }

    const insertSos = db.prepare(`
      INSERT INTO sos_events (id, tour_id, tourist_id, tourist_name, message, status, created_at, received_at, attended_at, attended_by, lat, lng, extra_json)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);
    for (const s of store.sosAlerts || store.sosEvents || []) {
      const {
        id,
        tourId,
        touristId,
        touristName,
        message,
        status,
        createdAt,
        receivedAt,
        attendedAt,
        attendedBy,
        lat,
        lng,
        ...rest
      } = s;
      insertSos.run(
        id,
        tourId,
        touristId,
        touristName || null,
        message || null,
        status,
        createdAt || receivedAt || rest.capturedAt || new Date().toISOString(),
        receivedAt || null,
        attendedAt || null,
        attendedBy || null,
        typeof lat === 'number' ? lat : null,
        typeof lng === 'number' ? lng : null,
        Object.keys(rest).length ? JSON.stringify(rest) : null
      );
    }

    const insertSchedule = db.prepare(`
      INSERT INTO schedules (id, tour_id, title, complex_name, scheduled_at, status, created_by, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    `);
    for (const sc of store.schedules || []) {
      insertSchedule.run(
        sc.id,
        sc.tourId,
        sc.title,
        sc.complexName || null,
        sc.scheduledAt,
        sc.status,
        sc.createdBy || null,
        sc.updatedAt || null
      );
    }

    const insertLog = db.prepare(`
      INSERT INTO exceptional_access_logs (tour_id, action, actor, reason, created_at, extra_json)
      VALUES (?, ?, ?, ?, ?, ?)
    `);
    for (const lg of store.exceptionalAccessLogs || []) {
      const { tourId, action, actor, reason, createdAt, ...rest } = lg;
      insertLog.run(
        tourId,
        action,
        actor || null,
        reason || null,
        createdAt || new Date().toISOString(),
        Object.keys(rest).length ? JSON.stringify(rest) : null
      );
    }

    db.exec('COMMIT;');
  } catch (err) {
    db.exec('ROLLBACK;');
    throw err;
  }
}

export function getMetricsFromDb(db, { tourId, role }) {
  const locRow = db
    .prepare('SELECT COUNT(*) AS total FROM locations_history WHERE tour_id = ?')
    .get(tourId);

  const sosRows = db
    .prepare('SELECT status, COUNT(*) AS cnt FROM sos_events WHERE tour_id = ? GROUP BY status')
    .all(tourId);

  const sosByStatus = {
    pendiente: 0,
    enviada_recibida: 0,
    atendida: 0
  };
  let totalSos = 0;
  for (const r of sosRows) {
    totalSos += r.cnt;
    if (r.status in sosByStatus) {
      sosByStatus[r.status] = r.cnt;
    } else {
      sosByStatus[r.status] = r.cnt;
    }
  }

  const avgRow = db
    .prepare(`
      SELECT AVG((julianday(attended_at) - julianday(created_at)) * 86400.0) AS avg_sec
      FROM sos_events
      WHERE tour_id = ? AND attended_at IS NOT NULL AND created_at IS NOT NULL
    `)
    .get(tourId);

  const avgResponseSeconds =
    avgRow && typeof avgRow.avg_sec === 'number'
      ? Math.round(avgRow.avg_sec * 10) / 10
      : null;

  const recentSos = db
    .prepare(`
      SELECT id, tourist_id, tourist_name, status, message, created_at, attended_at
      FROM sos_events
      WHERE tour_id = ?
      ORDER BY created_at DESC
      LIMIT 5
    `)
    .all(tourId)
    .map((r) => ({
      id: r.id,
      touristId: r.tourist_id,
      touristName: r.tourist_name || r.tourist_id,
      status: r.status,
      message: r.message || '',
      createdAt: r.created_at,
      attendedAt: r.attended_at || null
    }));

  const recentLogs = db
    .prepare(`
      SELECT action, actor, reason, created_at
      FROM exceptional_access_logs
      WHERE tour_id = ?
      ORDER BY id DESC
      LIMIT 5
    `)
    .all(tourId)
    .map((r) => ({
      action: r.action,
      actor: r.actor || '',
      reason: r.reason || '',
      createdAt: r.created_at
    }));

  return {
    tourId,
    role,
    totalLocations: locRow ? locRow.total : 0,
    sos: {
      total: totalSos,
      pendiente: sosByStatus.pendiente || 0,
      enviada_recibida: sosByStatus.enviada_recibida || 0,
      atendida: sosByStatus.atendida || 0,
      avgResponseSeconds
    },
    recentEvents: recentSos,
    recentExceptionalLogs: recentLogs
  };
}

export function createOperatorSession(db, { token, username, role, tourId = null, createdAt, expiresAt }) {
  if (!db) return;
  db.prepare(
    'INSERT INTO operator_sessions (token, username, role, tour_id, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)'
  ).run(token, username, role, tourId || null, createdAt, expiresAt);
}

export function getOperatorSession(db, token, nowIso) {
  if (!db || !token) return null;
  const row = db
    .prepare('SELECT token, username, role, tour_id, created_at, expires_at FROM operator_sessions WHERE token = ?')
    .get(token);
  if (!row) return null;
  if (nowIso && row.expires_at <= nowIso) {
    db.prepare('DELETE FROM operator_sessions WHERE token = ?').run(token);
    return null;
  }
  return {
    token: row.token,
    username: row.username,
    role: row.role,
    tourId: row.tour_id || null,
    createdAt: row.created_at,
    expiresAt: row.expires_at
  };
}

export function deleteOperatorSession(db, token) {
  if (!db || !token) return;
  db.prepare('DELETE FROM operator_sessions WHERE token = ?').run(token);
}

export function insertAuthAuditLog(db, { username, role, action, ip, userAgent, createdAt }) {
  if (!db) return;
  db.prepare(
    'INSERT INTO auth_audit_logs (username, role, action, ip, user_agent, created_at) VALUES (?, ?, ?, ?, ?, ?)'
  ).run(
    username || null,
    role || null,
    action,
    ip || null,
    userAgent || null,
    createdAt
  );
}

export function getAuthAuditLogs(db, limit = 50) {
  if (!db) return [];
  const safeLimit = Math.max(1, Math.min(100, Number(limit) || 50));
  return db
    .prepare(
      'SELECT id, username, role, action, ip, user_agent, created_at FROM auth_audit_logs ORDER BY id DESC LIMIT ?'
    )
    .all(safeLimit)
    .map((row) => ({
      id: row.id,
      username: row.username || 'desconocido',
      role: row.role || 'sin_rol',
      action: row.action,
      ip: row.ip || '',
      userAgent: row.user_agent || '',
      createdAt: row.created_at
    }));
}
