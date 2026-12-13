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
      tour_name TEXT,
      group_label TEXT,
      technician_name TEXT NOT NULL,
      guide_name TEXT,
      status TEXT NOT NULL,
      started_at TEXT,
      finished_at TEXT,
      current_point_id TEXT,
      checkpoints_json TEXT,
      exceptional_access_json TEXT NOT NULL,
      created_at TEXT,
      updated_at TEXT
    );

    CREATE TABLE IF NOT EXISTS reservations (
      id TEXT PRIMARY KEY,
      tour_id TEXT NOT NULL,
      tour_type TEXT NOT NULL,
      schedule TEXT,
      shift TEXT NOT NULL,
      hotel TEXT,
      meeting_point TEXT,
      notes TEXT,
      status TEXT NOT NULL DEFAULT 'activa',
      created_by TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT
    );

    CREATE INDEX IF NOT EXISTS idx_reservations_tour_id ON reservations(tour_id);

    CREATE TABLE IF NOT EXISTS tourists (
      id TEXT PRIMARY KEY,
      tour_id TEXT NOT NULL,
      reservation_id TEXT,
      name TEXT NOT NULL,
      passport_number TEXT,
      phone TEXT,
      is_lead INTEGER NOT NULL DEFAULT 0,
      consent_authorized INTEGER NOT NULL DEFAULT 0,
      consent_updated_at TEXT,
      last_location_json TEXT,
      last_message TEXT,
      last_message_at TEXT
    );

    CREATE TABLE IF NOT EXISTS incidents (
      id TEXT PRIMARY KEY,
      tour_id TEXT NOT NULL,
      tourist_id TEXT NOT NULL,
      tourist_name TEXT,
      status TEXT NOT NULL,
      current_step TEXT,
      guide_with_group INTEGER NOT NULL DEFAULT 1,
      notes TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT,
      reincorporated_at TEXT,
      steps_json TEXT
    );

    CREATE INDEX IF NOT EXISTS idx_incidents_tour_id ON incidents(tour_id);
    CREATE INDEX IF NOT EXISTS idx_incidents_tourist_id ON incidents(tourist_id);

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

    CREATE TABLE IF NOT EXISTS tourist_messages (
      id TEXT PRIMARY KEY,
      tour_id TEXT NOT NULL,
      tourist_id TEXT NOT NULL,
      tourist_name TEXT,
      message TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pendiente',
      created_at TEXT NOT NULL,
      received_at TEXT NOT NULL,
      attended_at TEXT,
      attended_by TEXT,
      lat REAL,
      lng REAL,
      accuracy REAL,
      was_offline_captured INTEGER NOT NULL DEFAULT 0,
      extra_json TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_messages_tour_id ON tourist_messages(tour_id);
    CREATE INDEX IF NOT EXISTS idx_messages_tourist_id ON tourist_messages(tourist_id);
    CREATE INDEX IF NOT EXISTS idx_messages_status ON tourist_messages(status);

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

  ensureColumn('tours', 'tour_name', 'TEXT');
  ensureColumn('tours', 'group_label', 'TEXT');
  ensureColumn('tours', 'guide_name', 'TEXT');
  ensureColumn('tours', 'started_at', 'TEXT');
  ensureColumn('tours', 'finished_at', 'TEXT');
  ensureColumn('tours', 'current_point_id', 'TEXT');
  ensureColumn('tours', 'checkpoints_json', 'TEXT');
  ensureColumn('reservations', 'notes', 'TEXT');
  ensureColumn('tourists', 'reservation_id', 'TEXT');
  ensureColumn('tourists', 'passport_number', 'TEXT');
  ensureColumn('tourists', 'phone', 'TEXT');
  ensureColumn('tourists', 'is_lead', 'INTEGER NOT NULL DEFAULT 0');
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
      tourName: r.tour_name || r.name,
      groupLabel: r.group_label || r.name,
      technicianName: r.technician_name,
      guideName: r.guide_name || '',
      status: r.status,
      startedAt: r.started_at || null,
      finishedAt: r.finished_at || null,
      currentPointId: r.current_point_id || null,
      checkpoints: JSON.parse(r.checkpoints_json || '{}'),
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
    reservationId: tr.reservation_id || null,
    name: tr.name,
    passportNumber: tr.passport_number || null,
    phone: tr.phone || null,
    isLead: Boolean(tr.is_lead),
    consentAuthorized: Boolean(tr.consent_authorized),
    consentUpdatedAt: tr.consent_updated_at || null,
    lastLocation: tr.last_location_json ? JSON.parse(tr.last_location_json) : null,
    lastMessage: tr.last_message || null,
    lastMessageAt: tr.last_message_at || null,
    locationHistory: historyByTourist.get(tr.id) || []
  }));

  const reservationRows = db
    .prepare('SELECT * FROM reservations ORDER BY created_at DESC')
    .all();
  const reservations = reservationRows.map((rv) => ({
    id: rv.id,
    tourId: rv.tour_id,
    tourType: rv.tour_type,
    schedule: rv.schedule || null,
    shift: rv.shift,
    hotel: rv.hotel || null,
    meetingPoint: rv.meeting_point || null,
    notes: rv.notes || null,
    status: rv.status || 'activa',
    createdBy: rv.created_by || null,
    createdAt: rv.created_at,
    updatedAt: rv.updated_at || null
  }));

  const incidentRows = db
    .prepare('SELECT * FROM incidents ORDER BY created_at DESC')
    .all();
  const incidents = incidentRows.map((inc) => ({
    id: inc.id,
    tourId: inc.tour_id,
    touristId: inc.tourist_id,
    touristName: inc.tourist_name || '',
    status: inc.status,
    currentStep: inc.current_step || null,
    guideWithGroup: Boolean(inc.guide_with_group),
    notes: inc.notes || '',
    createdAt: inc.created_at,
    updatedAt: inc.updated_at || null,
    reincorporatedAt: inc.reincorporated_at || null,
    steps: inc.steps_json ? JSON.parse(inc.steps_json) : []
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

  const messageRows = db.prepare('SELECT * FROM tourist_messages ORDER BY created_at DESC').all();
  const messages = messageRows.map((mr) => {
    const extra = mr.extra_json ? JSON.parse(mr.extra_json) : {};
    return {
      ...extra,
      id: mr.id,
      tourId: mr.tour_id,
      touristId: mr.tourist_id,
      touristName: mr.tourist_name || null,
      message: mr.message,
      status: mr.status,
      createdAt: mr.created_at,
      receivedAt: mr.received_at,
      attendedAt: mr.attended_at || null,
      attendedBy: mr.attended_by || null,
      lat: mr.lat ?? null,
      lng: mr.lng ?? null,
      accuracy: mr.accuracy ?? null,
      wasOfflineCaptured: Boolean(mr.was_offline_captured)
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
    reservations,
    sosAlerts: sosEvents,
    messages,
    incidents,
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
      DELETE FROM reservations;
      DELETE FROM incidents;
      DELETE FROM sos_events;
      DELETE FROM tourist_messages;
      DELETE FROM schedules;
      DELETE FROM exceptional_access_logs;
      DELETE FROM tours;
    `);

    const insertTour = db.prepare(`
      INSERT INTO tours (
        id, name, tour_name, group_label, technician_name, guide_name,
        status, started_at, finished_at, current_point_id, checkpoints_json,
        exceptional_access_json, created_at, updated_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);
    for (const tour of Object.values(store.tours || {})) {
      insertTour.run(
        tour.id,
        tour.name,
        tour.tourName || tour.name,
        tour.groupLabel || tour.name,
        tour.technicianName || '',
        tour.guideName || '',
        tour.status || 'activo',
        tour.startedAt || null,
        tour.finishedAt || null,
        tour.currentPointId || null,
        JSON.stringify(tour.checkpoints || {}),
        JSON.stringify(tour.exceptionalAccess ?? null),
        tour.createdAt || null,
        tour.updatedAt || null
      );
    }

    const insertReservation = db.prepare(`
      INSERT INTO reservations (
        id, tour_id, tour_type, schedule, shift, hotel, meeting_point, notes,
        status, created_by, created_at, updated_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);
    for (const rv of store.reservations || []) {
      insertReservation.run(
        rv.id,
        rv.tourId,
        rv.tourType,
        rv.schedule || null,
        rv.shift,
        rv.hotel || null,
        rv.meetingPoint || null,
        rv.notes || null,
        rv.status || 'activa',
        rv.createdBy || null,
        rv.createdAt,
        rv.updatedAt || null
      );
    }

    const insertTourist = db.prepare(`
      INSERT INTO tourists (
        id, tour_id, reservation_id, name, passport_number, phone, is_lead,
        consent_authorized, consent_updated_at, last_location_json, last_message, last_message_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);
    const insertLocation = db.prepare(`
      INSERT INTO locations_history (tourist_id, tour_id, lat, lng, accuracy, captured_at, received_at, source, message)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);

    for (const t of store.tourists || []) {
      insertTourist.run(
        t.id,
        t.tourId,
        t.reservationId || null,
        t.name,
        t.passportNumber || null,
        t.phone || null,
        t.isLead ? 1 : 0,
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

    const insertMessage = db.prepare(`
      INSERT INTO tourist_messages (
        id, tour_id, tourist_id, tourist_name, message, status, created_at, received_at,
        attended_at, attended_by, lat, lng, accuracy, was_offline_captured, extra_json
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);
    for (const m of store.messages || []) {
      const {
        id, tourId, touristId, touristName, message, status, createdAt, receivedAt,
        attendedAt, attendedBy, lat, lng, accuracy, wasOfflineCaptured, extra_json, ...rest
      } = m;
      insertMessage.run(
        id, tourId, touristId, touristName || null, message, status || 'pendiente',
        createdAt || receivedAt || new Date().toISOString(),
        receivedAt || createdAt || new Date().toISOString(),
        attendedAt || null, attendedBy || null,
        typeof lat === 'number' ? lat : null,
        typeof lng === 'number' ? lng : null,
        typeof accuracy === 'number' ? accuracy : null,
        wasOfflineCaptured ? 1 : 0,
        Object.keys(rest).length ? JSON.stringify(rest) : (extra_json || null)
      );
    }

    const insertIncident = db.prepare(`
      INSERT INTO incidents (
        id, tour_id, tourist_id, tourist_name, status, current_step,
        guide_with_group, notes, created_at, updated_at, reincorporated_at, steps_json
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `);
    for (const inc of store.incidents || []) {
      insertIncident.run(
        inc.id,
        inc.tourId,
        inc.touristId,
        inc.touristName || null,
        inc.status,
        inc.currentStep || null,
        inc.guideWithGroup ? 1 : 0,
        inc.notes || '',
        inc.createdAt,
        inc.updatedAt || null,
        inc.reincorporatedAt || null,
        JSON.stringify(inc.steps || [])
      );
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
