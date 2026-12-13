import http from 'http';
import fs from 'fs';
import path from 'path';
import crypto from 'crypto';
import { fileURLToPath } from 'url';
import {
  resolveDbPath,
  openCuscoSafeDb,
  loadStateFromDb,
  persistStateToDb,
  getMetricsFromDb,
  createOperatorSession,
  getOperatorSession,
  deleteOperatorSession,
  insertAuthAuditLog,
  getAuthAuditLogs
} from './db.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT || 3060);
const STALE_LOCATION_SECONDS = 120;
const TECH_USER = process.env.CUSCOSAFE_TECH_USER || 'tecnico';
const TECH_PASS = process.env.CUSCOSAFE_TECH_PASS || 'CuscoTech2026!';
const TECH_A_USER = process.env.CUSCOSAFE_TECH_A_USER || 'tecnico-a';
const TECH_A_PASS = process.env.CUSCOSAFE_TECH_A_PASS || 'CuscoTechA2026!';
const TECH_B_USER = process.env.CUSCOSAFE_TECH_B_USER || 'tecnico-b';
const TECH_B_PASS = process.env.CUSCOSAFE_TECH_B_PASS || 'CuscoTechB2026!';
const RESERVAS_USER = process.env.CUSCOSAFE_RESERVAS_USER || 'reservas';
const RESERVAS_PASS = process.env.CUSCOSAFE_RESERVAS_PASS || 'CuscoRes2026!';

function getClientMeta(req) {
  const fwd = req.headers['x-forwarded-for'];
  const ip = typeof fwd === 'string' && fwd.trim()
    ? fwd.split(',')[0].trim().slice(0, 80)
    : String(req.socket?.remoteAddress || '').slice(0, 80);
  const userAgent = String(req.headers['user-agent'] || '').slice(0, 240);
  return { ip, userAgent };
}

function extractBearerToken(req) {
  const raw = req.headers.authorization || req.headers.Authorization || '';
  if (typeof raw !== 'string') return null;
  const match = raw.match(/^Bearer\s+(.+)$/i);
  return match ? match[1].trim() : null;
}

const MIME_TYPES = {
  '.html': 'text/html; charset=UTF-8',
  '.js': 'application/javascript; charset=UTF-8',
  '.css': 'text/css; charset=UTF-8',
  '.json': 'application/json; charset=UTF-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon'
};

export const PICKUP_POINT = {
  id: 'plaza_regocijo',
  order: 0,
  name: 'Plaza Regocijo (Recojo)',
  lat: -13.5169,
  lng: -71.9799,
  category: 'Punto de Recojo'
};

export const TOUR_POINTS = [
  { id: 'qenqo', order: 1, name: "Q'enqo", lat: -13.5091, lng: -71.9708, category: 'Complejo Arqueológico' },
  { id: 'tambomachay', order: 2, name: 'Tambomachay', lat: -13.4803, lng: -71.9672, category: 'Complejo Arqueológico' },
  { id: 'pucapucara', order: 3, name: 'Puca Pucara', lat: -13.4832, lng: -71.9616, category: 'Complejo Arqueológico' },
  { id: 'sacsayhuaman', order: 4, name: 'Sacsayhuamán', lat: -13.5080, lng: -71.9816, category: 'Complejo Arqueológico' },
  { id: 'sancristobal', order: 5, name: 'San Cristóbal', lat: -13.5133, lng: -71.9806, category: 'Mirador / Templo' },
  { id: 'plaza_armas', order: 6, name: 'Plaza de Armas', lat: -13.5160, lng: -71.9788, category: 'Centro Histórico' },
  { id: 'pampa_castillo', order: 7, name: 'Pampa del Castillo', lat: -13.5191, lng: -71.9767, category: 'Tramo Urbano' },
  { id: 'qoricancha', order: 8, name: 'Qoricancha', lat: -13.5204, lng: -71.9754, category: 'Complejo Arqueológico' }
];

export const AGENCY_OFFICE = {
  name: 'EPG YUYARIY S.A.C.',
  ruc: '20614359863',
  address: 'Av. El Sol 627-A int. 201, Centro Histórico, Cusco',
  lat: -13.5186,
  lng: -71.9772
};

const INCIDENT_STEPS = {
  detectada: 'Incidencia de separación registrada',
  contacto_intentado: 'Intento de llamada / WhatsApp realizado',
  busqueda_presencial: 'Búsqueda presencial iniciada (guía permanece con el grupo)',
  escalada_reservas: 'Incidencia escalada al Área de Reservas',
  reincorporado: 'Turista reincorporado al grupo'
};

function createEmptyCheckpoints() {
  const map = {};
  for (const pt of TOUR_POINTS) {
    map[pt.id] = { arrivalAt: null, departureAt: null };
  }
  return map;
}

export function buildDefaultState(nowDate = new Date()) {
  const nowMs = nowDate.getTime();
  const isoAgo = (minutes) => new Date(nowMs - minutes * 60_000).toISOString();

  const checkpointsA = createEmptyCheckpoints();
  checkpointsA.qenqo = { arrivalAt: isoAgo(75), departureAt: isoAgo(58) };
  checkpointsA.tambomachay = { arrivalAt: isoAgo(50), departureAt: isoAgo(35) };
  checkpointsA.pucapucara = { arrivalAt: isoAgo(32), departureAt: isoAgo(20) };
  checkpointsA.sacsayhuaman = { arrivalAt: isoAgo(12), departureAt: null };

  const checkpointsB = createEmptyCheckpoints();
  checkpointsB.qenqo = { arrivalAt: isoAgo(95), departureAt: isoAgo(80) };
  checkpointsB.tambomachay = { arrivalAt: isoAgo(70), departureAt: isoAgo(55) };
  checkpointsB.pucapucara = { arrivalAt: isoAgo(50), departureAt: isoAgo(38) };
  checkpointsB.sacsayhuaman = { arrivalAt: isoAgo(30), departureAt: isoAgo(16) };
  checkpointsB.sancristobal = { arrivalAt: isoAgo(13), departureAt: isoAgo(6) };
  checkpointsB.plaza_armas = { arrivalAt: isoAgo(4), departureAt: null };

  return {
    tours: {
      'grupo-a': {
        id: 'grupo-a',
        name: 'City Tour VR — Grupo A',
        tourName: 'City Tour VR',
        groupLabel: 'Grupo A',
        technicianName: 'Carlos Quispe',
        guideName: 'Lucía Condori',
        status: 'activo',
        startedAt: isoAgo(80),
        finishedAt: null,
        currentPointId: 'sacsayhuaman',
        checkpoints: checkpointsA,
        exceptionalAccess: {
          active: false,
          reason: '',
          incidentId: null,
          enabledAt: null,
          enabledBy: null,
          endedAt: null
        }
      },
      'grupo-b': {
        id: 'grupo-b',
        name: 'City Tour VR — Grupo B',
        tourName: 'City Tour VR',
        groupLabel: 'Grupo B',
        technicianName: 'Marco Huamán',
        guideName: 'Rosa Mamani',
        status: 'activo',
        startedAt: isoAgo(100),
        finishedAt: null,
        currentPointId: 'plaza_armas',
        checkpoints: checkpointsB,
        exceptionalAccess: {
          active: false,
          reason: '',
          incidentId: null,
          enabledAt: null,
          enabledBy: null,
          endedAt: null
        }
      }
    },
    tourists: [
      {
        id: 'T-A1',
        tourId: 'grupo-a',
        reservationId: null,
        name: 'Mateo Paredes',
        passportNumber: null,
        phone: '+51 984 111 201',
        isLead: false,
        consentAuthorized: false,
        consentUpdatedAt: null,
        lastLocation: null,
        locationHistory: []
      },
      {
        id: 'T-A2',
        tourId: 'grupo-a',
        reservationId: null,
        name: 'Ana García',
        passportNumber: null,
        phone: '+51 984 111 202',
        isLead: false,
        consentAuthorized: true,
        consentUpdatedAt: isoAgo(78),
        lastLocation: {
          lat: -13.5082,
          lng: -71.9814,
          accuracy: 8,
          capturedAt: isoAgo(0.5),
          receivedAt: isoAgo(0.4)
        },
        locationHistory: []
      },
      {
        id: 'T-A3',
        tourId: 'grupo-a',
        reservationId: null,
        name: 'Luis Mendoza',
        passportNumber: null,
        phone: '+51 984 111 203',
        isLead: false,
        consentAuthorized: true,
        consentUpdatedAt: isoAgo(77),
        lastLocation: {
          lat: -13.5094,
          lng: -71.9803,
          accuracy: 16,
          capturedAt: isoAgo(4.2),
          receivedAt: isoAgo(3.8)
        },
        locationHistory: []
      },
      {
        id: 'T-A4',
        tourId: 'grupo-a',
        reservationId: null,
        name: 'Sofía Torres',
        passportNumber: null,
        phone: '+51 984 111 204',
        isLead: false,
        consentAuthorized: false,
        consentUpdatedAt: isoAgo(76),
        lastLocation: null,
        locationHistory: []
      },
      {
        id: 'T-B1',
        tourId: 'grupo-b',
        reservationId: null,
        name: 'Diego Rojas',
        passportNumber: null,
        phone: '+51 984 222 301',
        isLead: false,
        consentAuthorized: true,
        consentUpdatedAt: isoAgo(95),
        lastLocation: {
          lat: -13.5161,
          lng: -71.9789,
          accuracy: 6,
          capturedAt: isoAgo(0.6),
          receivedAt: isoAgo(0.5)
        },
        locationHistory: []
      },
      {
        id: 'T-B2',
        tourId: 'grupo-b',
        reservationId: null,
        name: 'Valeria Vega',
        passportNumber: null,
        phone: '+51 984 222 302',
        isLead: false,
        consentAuthorized: true,
        consentUpdatedAt: isoAgo(94),
        lastLocation: {
          lat: -13.5166,
          lng: -71.9782,
          accuracy: 12,
          capturedAt: isoAgo(1.2),
          receivedAt: isoAgo(1.0)
        },
        locationHistory: []
      }
    ],
    reservations: [],
    sosAlerts: [],
    messages: [],
    incidents: []
  };
}

function parseJsonBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > 1_000_000) {
        reject(Object.assign(new Error('Payload demasiado grande'), { statusCode: 413 }));
        req.destroy();
      }
    });
    req.on('end', () => {
      if (!raw.trim()) {
        resolve({});
        return;
      }
      try {
        const parsed = JSON.parse(raw);
        if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
          reject(Object.assign(new Error('Se esperaba un objeto JSON válido'), { statusCode: 400 }));
          return;
        }
        resolve(parsed);
      } catch {
        reject(Object.assign(new Error('JSON inválido'), { statusCode: 400 }));
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res, statusCode, payload) {
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=UTF-8',
    'Cache-Control': 'no-store'
  });
  res.end(JSON.stringify(payload));
}

function sanitizeTimeInput(rawTime, fallbackDate) {
  if (!rawTime) return fallbackDate.toISOString();
  if (typeof rawTime === 'string' && /^\d{2}:\d{2}$/.test(rawTime.trim())) {
    const [hh, mm] = rawTime.trim().split(':').map(Number);
    const d = new Date(fallbackDate.getTime());
    d.setHours(hh, mm, 0, 0);
    return d.toISOString();
  }
  const parsed = Date.parse(rawTime);
  if (Number.isNaN(parsed)) return null;
  return new Date(parsed).toISOString();
}

function enrichLocation(loc, nowMs) {
  if (!loc) return null;
  const capturedMs = Date.parse(loc.capturedAt);
  const ageSeconds = Number.isNaN(capturedMs) ? null : Math.max(0, Math.round((nowMs - capturedMs) / 1000));
  return {
    lat: loc.lat,
    lng: loc.lng,
    accuracy: loc.accuracy,
    capturedAt: loc.capturedAt,
    receivedAt: loc.receivedAt,
    ...(loc.message ? { message: loc.message } : {}),
    ageSeconds,
    isStale: ageSeconds !== null && ageSeconds > STALE_LOCATION_SECONDS
  };
}

function getPointName(pointId) {
  if (pointId === PICKUP_POINT.id) return PICKUP_POINT.name;
  return TOUR_POINTS.find((p) => p.id === pointId)?.name || 'Sin registrar';
}

function getTour(store, tourId) {
  if (typeof tourId !== 'string' || !Object.hasOwn(store.tours, tourId)) {
    return null;
  }
  return store.tours[tourId];
}

function normalizeStore(loaded) {
  if (!Array.isArray(loaded.reservations)) {
    loaded.reservations = [];
  }
  if (!Array.isArray(loaded.incidents)) {
    loaded.incidents = [];
  }
  if (!Array.isArray(loaded.messages)) {
    loaded.messages = [];
  }
  for (const tour of Object.values(loaded.tours || {})) {
    if (!tour.checkpoints || typeof tour.checkpoints !== 'object' || Array.isArray(tour.checkpoints)) {
      tour.checkpoints = createEmptyCheckpoints();
    } else {
      tour.checkpoints = { ...createEmptyCheckpoints(), ...tour.checkpoints };
    }
  }
  return loaded;
}

function generateUniqueId(prefix, existingItems) {
  const used = new Set((existingItems || []).map((item) => item.id));
  let candidate;
  do {
    candidate = prefix + crypto.randomBytes(3).toString('hex').toUpperCase();
  } while (used.has(candidate));
  return candidate;
}

function validateReservationTourists(rawTourists, existingReservationTourists = []) {
  if (!Array.isArray(rawTourists) || rawTourists.length < 1 || rawTourists.length > 20) {
    return { error: 'Debe ingresar entre 1 y 20 turistas.' };
  }
  const seenPassports = new Set(
    existingReservationTourists
      .map((t) => (typeof t.passportNumber === 'string' ? t.passportNumber.trim().toUpperCase() : ''))
      .filter(Boolean)
  );
  const validated = [];
  for (const item of rawTourists) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) {
      return { error: 'Formato de turista inválido.' };
    }
    const name = typeof item.name === 'string' ? item.name.trim() : '';
    const passportNumber = typeof item.passportNumber === 'string' ? item.passportNumber.trim() : '';
    const rawPhone = item.phone === undefined || item.phone === null ? '' : String(item.phone).trim();
    if (!name || name.length > 120) {
      return { error: 'Cada turista requiere nombre válido (1 a 120 caracteres).' };
    }
    if (!passportNumber || passportNumber.length > 40) {
      return { error: 'Cada turista requiere número de pasaporte válido (1 a 40 caracteres).' };
    }
    if (rawPhone.length > 40) {
      return { error: 'El teléfono del turista no debe superar 40 caracteres.' };
    }
    const passportKey = passportNumber.toUpperCase();
    if (seenPassports.has(passportKey)) {
      return { error: `Pasaporte duplicado en la misma reserva: ${passportNumber}.` };
    }
    seenPassports.add(passportKey);
    validated.push({
      name,
      passportNumber,
      phone: rawPhone || null
    });
  }
  return { tourists: validated };
}

function buildRoleState(store, { role, tourId, touristId, nowDate }) {
  const nowMs = nowDate.getTime();
  const serverTime = nowDate.toISOString();
  const mapMessage = (message, coordinates) => ({
    id: message.id,
    tourId: message.tourId,
    touristId: message.touristId,
    touristName: message.touristName,
    message: message.message,
    status: message.status,
    createdAt: message.createdAt,
    receivedAt: message.receivedAt,
    attendedAt: message.attendedAt,
    attendedBy: message.attendedBy,
    wasOfflineCaptured: Boolean(message.wasOfflineCaptured),
    ...(coordinates === undefined ? {} : {
      lat: coordinates ? message.lat ?? null : null,
      lng: coordinates ? message.lng ?? null : null,
      accuracy: coordinates ? message.accuracy ?? null : null
    })
  });

  if (role === 'tourist') {
    const activeTourist =
      store.tourists.find((t) => t.id === touristId) ||
      store.tourists.find((t) => t.id === 'T-A1') ||
      store.tourists[0];
    const tour = store.tours[activeTourist.tourId];
    const tourActive = tour.status !== 'finalizado';
    const reservation = activeTourist.reservationId
      ? (store.reservations || []).find((r) => r.id === activeTourist.reservationId) || null
      : null;

    return {
      role: 'tourist',
      serverTime,
      pickupPoint: PICKUP_POINT,
      points: TOUR_POINTS,
      agencyOffice: AGENCY_OFFICE,
      selectableTourists: store.tourists
        .filter((t) => t.tourId === tour.id)
        .map((t) => ({ id: t.id, name: t.name, tourId: t.tourId, isLead: Boolean(t.isLead) })),
      tourist: {
        id: activeTourist.id,
        tourId: activeTourist.tourId,
        reservationId: activeTourist.reservationId || null,
        name: activeTourist.name,
        passportNumber: maskPassportNumber(activeTourist.passportNumber),
        phone: activeTourist.phone || null,
        isLead: Boolean(activeTourist.isLead),
        tourType: reservation ? reservation.tourType : (tour.tourName || null),
        schedule: reservation ? reservation.schedule : null,
        shift: reservation ? reservation.shift : null,
        hotel: reservation ? reservation.hotel : null,
        meetingPoint: reservation ? reservation.meetingPoint : null,
        consentAuthorized: activeTourist.consentAuthorized,
        consentUpdatedAt: activeTourist.consentUpdatedAt,
        lastMessage: activeTourist.lastMessage || null,
        lastMessageAt: activeTourist.lastMessageAt || null,
        lastLocation: tourActive && activeTourist.consentAuthorized
          ? enrichLocation(activeTourist.lastLocation, nowMs)
          : null
      },
      availableTours: Object.values(store.tours).map((item) => ({
        id: item.id, name: item.name, tourName: item.tourName, groupLabel: item.groupLabel
      })),
      tour: {
        id: tour.id,
        name: tour.name,
        tourName: tour.tourName,
        groupLabel: tour.groupLabel,
        technicianName: tour.technicianName,
        guideName: tour.guideName,
        status: tour.status,
        startedAt: tour.startedAt,
        finishedAt: tour.finishedAt,
        currentPointId: tour.currentPointId,
        currentPointName: getPointName(tour.currentPointId)
      },
      sosAlerts: store.sosAlerts
        .filter((a) => a.touristId === activeTourist.id)
        .map((a) => ({
          id: a.id,
          status: a.status,
          message: a.message,
          capturedAt: a.capturedAt,
          receivedAt: a.receivedAt,
          attendedAt: a.attendedAt,
          attendedBy: a.attendedBy,
          wasOfflineCaptured: a.wasOfflineCaptured
        })),
      messages: (store.messages || [])
        .filter((m) => m.touristId === activeTourist.id)
        .map((m) => mapMessage(m, undefined))
    };
  }

  if (role === 'technician') {
    const selectedTour = getTour(store, tourId);
    if (!selectedTour) return null;
    const tourActive = selectedTour.status !== 'finalizado';

    const tourists = store.tourists
      .filter((t) => t.tourId === selectedTour.id)
      .map((t) => {
        const canShareLocation = tourActive && t.consentAuthorized;
        return {
          id: t.id,
          tourId: t.tourId,
          reservationId: t.reservationId || null,
          name: t.name,
          passportNumber: t.passportNumber || null,
          phone: t.phone || null,
          isLead: Boolean(t.isLead),
          consentAuthorized: t.consentAuthorized,
          consentUpdatedAt: t.consentUpdatedAt,
          locationRestrictedReason: !tourActive
            ? 'tour_finalizado'
            : !t.consentAuthorized
              ? 'sin_consentimiento'
              : null,
          lastMessage: t.lastMessage || null,
          lastMessageAt: t.lastMessageAt || null,
          lastLocation: canShareLocation ? enrichLocation(t.lastLocation, nowMs) : null
        };
      });

    return {
      role: 'technician',
      serverTime,
      pickupPoint: PICKUP_POINT,
      points: TOUR_POINTS,
      agencyOffice: AGENCY_OFFICE,
      availableTours: Object.values(store.tours).map((t) => ({
        id: t.id,
        name: t.name,
        tourName: t.tourName,
        groupLabel: t.groupLabel,
        status: t.status
      })),
      tour: {
        ...selectedTour,
        currentPointName: getPointName(selectedTour.currentPointId)
      },
      tourists,
      sosAlerts: store.sosAlerts
        .filter((a) => a.tourId === selectedTour.id)
        .map((a) => ({
          ...a,
          lat: tourActive ? a.lat : null,
          lng: tourActive ? a.lng : null,
          accuracy: tourActive ? a.accuracy : null
        })),
      messages: (store.messages || [])
        .filter((m) => m.tourId === selectedTour.id)
        .slice()
        .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')))
        .map((m) => mapMessage(m, tourActive)),
      incidents: store.incidents.filter((inc) => inc.tourId === selectedTour.id)
    };
  }

  if (role === 'reservas') {
    const selectedTour = getTour(store, tourId);
    if (!selectedTour) return null;
    const tourActive = selectedTour.status !== 'finalizado';
    const allowCoords = tourActive && Boolean(selectedTour.exceptionalAccess?.active);

    const reservationsById = new Map((store.reservations || []).map((r) => [r.id, r]));
    const reservations = (store.reservations || [])
      .filter((r) => r.tourId === selectedTour.id)
      .slice()
      .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));

    const tourists = store.tourists
      .filter((t) => t.tourId === selectedTour.id)
      .map((t) => {
        const resObj = t.reservationId ? reservationsById.get(t.reservationId) || null : null;
        const base = {
          id: t.id,
          tourId: t.tourId,
          reservationId: t.reservationId || null,
          name: t.name,
          passportNumber: t.passportNumber || null,
          phone: t.phone || null,
          isLead: Boolean(t.isLead),
          tourType: resObj ? resObj.tourType : null,
          schedule: resObj ? resObj.schedule : null,
          shift: resObj ? resObj.shift : null,
          hotel: resObj ? resObj.hotel : null,
          meetingPoint: resObj ? resObj.meetingPoint : null,
          consentAuthorized: t.consentAuthorized,
          lastMessage: t.lastMessage || null,
          lastMessageAt: t.lastMessageAt || null
        };
        if (allowCoords && t.consentAuthorized) {
          return {
            ...base,
            lastLocation: enrichLocation(t.lastLocation, nowMs)
          };
        }
        return base;
      });

    return {
      role: 'reservas',
      serverTime,
      pickupPoint: PICKUP_POINT,
      points: TOUR_POINTS,
      agencyOffice: AGENCY_OFFICE,
      availableTours: Object.values(store.tours).map((t) => ({
        id: t.id,
        name: t.name,
        tourName: t.tourName,
        groupLabel: t.groupLabel,
        status: t.status,
        currentPointId: t.currentPointId,
        currentPointName: getPointName(t.currentPointId),
        startedAt: t.startedAt,
        finishedAt: t.finishedAt,
        exceptionalAccess: t.exceptionalAccess
      })),
      tour: {
        ...selectedTour,
        currentPointName: getPointName(selectedTour.currentPointId)
      },
      locationsAccessible: allowCoords,
      reservations,
      tourists,
      incidents: store.incidents.filter((inc) => inc.tourId === selectedTour.id),
      sosAlerts: store.sosAlerts
        .filter((a) => a.tourId === selectedTour.id)
        .map((a) => ({
          id: a.id,
          tourId: a.tourId,
          touristId: a.touristId,
          touristName: a.touristName,
          status: a.status,
          message: a.message,
          capturedAt: a.capturedAt,
          receivedAt: a.receivedAt,
          attendedAt: a.attendedAt,
          wasOfflineCaptured: a.wasOfflineCaptured,
          ...(allowCoords ? { lat: a.lat, lng: a.lng, accuracy: a.accuracy } : {})
        })),
      messages: (store.messages || [])
        .filter((m) => m.tourId === selectedTour.id)
        .slice()
        .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')))
        .map((m) => mapMessage(m, allowCoords))
    };
  }

  return null;
}

function maskPassportNumber(value) {
  if (!value) return null;
  const passport = String(value);
  return passport.length <= 4 ? '••••' : `••••${passport.slice(-4)}`;
}

function createReservation(store, body, createdBy, getNow, persistState) {
  const tour = getTour(store, body.tourId);
  if (!tour) return { statusCode: 404, payload: { error: 'Tour no encontrado.' } };
  const tourType = typeof body.tourType === 'string' ? body.tourType.trim() : '';
  if (!tourType || tourType.length > 120) return { statusCode: 400, payload: { error: 'Tipo de tour inválido (1 a 120 caracteres).' } };
  const schedule = typeof body.schedule === 'string' ? body.schedule.trim() : '';
  if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(schedule)) return { statusCode: 400, payload: { error: 'Horario inválido. Use formato HH:mm (00:00-23:59).' } };
  const shift = typeof body.shift === 'string' ? body.shift.trim() : '';
  if (shift !== 'M' && shift !== 'T') return { statusCode: 400, payload: { error: 'Turno inválido. Use M (Mañana) o T (Tarde).' } };
  const hotel = typeof body.hotel === 'string' ? body.hotel.trim() : '';
  if (!hotel || hotel.length > 160) return { statusCode: 400, payload: { error: 'Hotel o alojamiento requerido (máximo 160 caracteres).' } };
  const rawMeetingPoint = typeof body.meetingPoint === 'string' ? body.meetingPoint.trim() : '';
  if (!rawMeetingPoint || rawMeetingPoint.length > 160) return { statusCode: 400, payload: { error: 'Punto de encuentro requerido (máximo 160 caracteres).' } };
  let notes = null;
  if (body.notes !== undefined && body.notes !== null) {
    if (typeof body.notes !== 'string') return { statusCode: 400, payload: { error: 'Observaciones inválidas (máximo 500 caracteres).' } };
    const trimmedNotes = body.notes.trim();
    if (trimmedNotes.length > 500) return { statusCode: 400, payload: { error: 'Observaciones inválidas (máximo 500 caracteres).' } };
    notes = trimmedNotes || null;
  }
  const validatedResult = validateReservationTourists(body.tourists);
  if (validatedResult.error) return { statusCode: 400, payload: { error: validatedResult.error } };

  const nowIso = getNow().toISOString();
  const reservation = {
    id: generateUniqueId('RES-', store.reservations), tourId: tour.id, tourType, schedule, shift, hotel,
    meetingPoint: rawMeetingPoint, notes, status: 'activa', createdBy, createdAt: nowIso, updatedAt: nowIso
  };
  const createdTourists = [];
  for (let i = 0; i < validatedResult.tourists.length; i++) {
    const vt = validatedResult.tourists[i];
    createdTourists.push({
      id: generateUniqueId('T-', [...store.tourists, ...createdTourists]),
      tourId: tour.id, reservationId: reservation.id, name: vt.name, passportNumber: vt.passportNumber, phone: vt.phone,
      isLead: i === 0, consentAuthorized: false, consentUpdatedAt: null, lastLocation: null, lastMessage: null,
      lastMessageAt: null, locationHistory: []
    });
  }
  store.reservations.unshift(reservation);
  store.tourists.push(...createdTourists);
  persistState(store);
  return { statusCode: 201, payload: { ok: true, reservation, tourists: createdTourists } };
}

const publicReservationWindows = new Map();
function checkPublicReservationRateLimit(req, nowMs) {
  const forwarded = req.headers['x-forwarded-for'];
  const client = typeof forwarded === 'string' && forwarded.trim()
    ? forwarded.split(',')[0].trim()
    : String(req.socket?.remoteAddress || 'unknown');
  const cutoffHour = nowMs - 60 * 60_000;
  for (const [key, times] of publicReservationWindows) {
    const recent = times.filter((time) => time > cutoffHour);
    if (recent.length) publicReservationWindows.set(key, recent);
    else publicReservationWindows.delete(key);
  }
  const times = publicReservationWindows.get(client) || [];
  const minuteCount = times.filter((time) => time > nowMs - 60_000).length;
  if (minuteCount >= 5 || times.length >= 30) {
    const windowStart = minuteCount >= 5 ? times.filter((time) => time > nowMs - 60_000)[0] : times[0];
    return Math.max(1, Math.ceil((windowStart + (minuteCount >= 5 ? 60_000 : 60 * 60_000) - nowMs) / 1000));
  }
  times.push(nowMs);
  publicReservationWindows.set(client, times);
  return 0;
}

export function createAppServer(options = {}) {
  const dataFile =
    options.dataFile ||
    process.env.CUSCOSAFE_DATA_FILE ||
    path.join(__dirname, 'data', 'cuscosafe-state.json');
  const dbPath = resolveDbPath({
    dbFile: options.dbFile,
    dataFile: options.dataFile,
    baseDir: __dirname
  });
  const db = openCuscoSafeDb(dbPath);
  const getNow = typeof options.now === 'function' ? options.now : () => new Date();

  function persistState(store) {
    persistStateToDb(db, store);
  }

  function loadState() {
    const fromDb = loadStateFromDb(db);
    if (fromDb) {
      return normalizeStore(fromDb);
    }

    // Migración automática desde JSON legado si la DB está vacía
    try {
      if (fs.existsSync(dataFile)) {
        const raw = fs.readFileSync(dataFile, 'utf-8');
        const parsed = JSON.parse(raw);
        if (parsed && parsed.tours && Array.isArray(parsed.tourists)) {
          const normalized = normalizeStore(parsed);
          persistStateToDb(db, normalized);
          return normalized;
        }
      }
    } catch (err) {
      console.warn('No se pudo migrar estado JSON legado, regenerando estado inicial:', err.message);
    }

    const initial = buildDefaultState(getNow());
    persistStateToDb(db, initial);
    return initial;
  }

  let store = loadState();

  function requireOperatorAuth(req, res, allowedRoles) {
    const token = extractBearerToken(req);
    if (!token) {
      sendJson(res, 401, { error: 'Autenticación requerida.' });
      return null;
    }
    const session = getOperatorSession(db, token, getNow().toISOString());
    if (!session) {
      sendJson(res, 401, { error: 'Sesión inválida o expirada.' });
      return null;
    }
    if (Array.isArray(allowedRoles) && !allowedRoles.includes(session.role)) {
      sendJson(res, 403, { error: 'Permisos insuficientes para este rol.' });
      return null;
    }
    return session;
  }

  async function handleApi(req, res, urlObj) {
    const pathname = urlObj.pathname;
    const method = req.method || 'GET';

    if (method === 'POST' && pathname === '/api/auth/login') {
      const body = await parseJsonBody(req);
      const username = String(body.username || '').trim();
      const password = String(body.password || '');
      const { ip, userAgent } = getClientMeta(req);
      const now = getNow();
      const createdAt = now.toISOString();

      let role = null;
      let assignedTourId = null;
      if (username === TECH_USER && password === TECH_PASS) {
        role = 'technician';
      } else if (username === TECH_A_USER && password === TECH_A_PASS) {
        role = 'technician';
        assignedTourId = 'grupo-a';
      } else if (username === TECH_B_USER && password === TECH_B_PASS) {
        role = 'technician';
        assignedTourId = 'grupo-b';
      } else if (username === RESERVAS_USER && password === RESERVAS_PASS) {
        role = 'reservas';
      }

      if (!role) {
        insertAuthAuditLog(db, {
          username: username || 'vacio',
          role: null,
          action: 'login_failed',
          ip,
          userAgent,
          createdAt
        });
        return sendJson(res, 401, { error: 'Usuario o contraseña incorrectos.' });
      }
      const token = crypto.randomBytes(24).toString('hex');
      const expiresAt = new Date(now.getTime() + 12 * 60 * 60 * 1000).toISOString();
      createOperatorSession(db, { token, username, role, tourId: assignedTourId, createdAt, expiresAt });
      insertAuthAuditLog(db, {
        username,
        role,
        action: 'login_success',
        ip,
        userAgent,
        createdAt
      });
      return sendJson(res, 200, { ok: true, token, role, username, tourId: assignedTourId });
    }

    if (method === 'POST' && pathname === '/api/auth/logout') {
      const token = extractBearerToken(req);
      if (token) {
        const session = getOperatorSession(db, token, getNow().toISOString());
        if (session) {
          const { ip, userAgent } = getClientMeta(req);
          insertAuthAuditLog(db, {
            username: session.username,
            role: session.role,
            action: 'logout',
            ip,
            userAgent,
            createdAt: getNow().toISOString()
          });
        }
        deleteOperatorSession(db, token);
      }
      return sendJson(res, 200, { ok: true });
    }

    if (method === 'GET' && pathname === '/api/auth/me') {
      const session = requireOperatorAuth(req, res, null);
      if (!session) return;
      return sendJson(res, 200, { ok: true, username: session.username, role: session.role, tourId: session.tourId || null });
    }

    if (method === 'GET' && pathname === '/api/auth/logs') {
      const session = requireOperatorAuth(req, res, ['technician', 'reservas']);
      if (!session) return;
      const limit = Number(urlObj.searchParams.get('limit') || 30);
      return sendJson(res, 200, { logs: getAuthAuditLogs(db, limit) });
    }

    if (method === 'GET' && pathname === '/api/state') {
      const role = urlObj.searchParams.get('role') || 'tourist';
      if (!['tourist', 'technician', 'reservas'].includes(role)) {
        return sendJson(res, 400, { error: 'Rol inválido. Use tourist, technician o reservas.' });
      }
      let operatorSession = null;
      if (role === 'technician' || role === 'reservas') {
        operatorSession = requireOperatorAuth(req, res, [role]);
        if (!operatorSession) return;
      }
      const hasTourId = urlObj.searchParams.has('tourId') && urlObj.searchParams.get('tourId') !== '';
      const tourId = hasTourId ? urlObj.searchParams.get('tourId') : (operatorSession?.tourId || 'grupo-a');
      const touristId = urlObj.searchParams.get('touristId') || 'T-A1';
      if ((role === 'technician' || role === 'reservas') && !getTour(store, tourId)) {
        return sendJson(res, 404, { error: 'Tour no encontrado.' });
      }
      if (operatorSession?.tourId && operatorSession.tourId !== tourId) {
        return sendJson(res, 403, { error: 'Acceso denegado: el operador pertenece a otro grupo asignado.' });
      }
      const payload = buildRoleState(store, { role, tourId, touristId, nowDate: getNow() });
      if (!payload) {
        return sendJson(res, 404, { error: 'Recurso no encontrado.' });
      }
      if (operatorSession) {
        payload.authLogs = getAuthAuditLogs(db, 15);
        payload.operator = {
          username: operatorSession.username,
          role: operatorSession.role,
          assignedTourId: operatorSession.tourId || null
        };
        if (operatorSession.tourId && Array.isArray(payload.availableTours)) {
          payload.availableTours = payload.availableTours.filter((t) => t.id === operatorSession.tourId);
        }
      }
      return sendJson(res, 200, payload);
    }

    if (method === 'GET' && pathname === '/api/metrics') {
      const role = urlObj.searchParams.get('role') || 'technician';
      if (!['tourist', 'technician', 'reservas'].includes(role)) {
        return sendJson(res, 400, { error: 'Rol inválido. Use tourist, technician o reservas.' });
      }
      let operatorSession = null;
      if (role === 'technician' || role === 'reservas') {
        operatorSession = requireOperatorAuth(req, res, [role]);
        if (!operatorSession) return;
      }
      const hasTourId = urlObj.searchParams.has('tourId') && urlObj.searchParams.get('tourId') !== '';
      const tourId = hasTourId ? urlObj.searchParams.get('tourId') : (operatorSession?.tourId || 'grupo-a');
      if (!getTour(store, tourId)) {
        return sendJson(res, 404, { error: 'Tour no encontrado.' });
      }
      if (operatorSession?.tourId && operatorSession.tourId !== tourId) {
        return sendJson(res, 403, { error: 'Acceso denegado: el operador pertenece a otro grupo asignado.' });
      }
      const metrics = getMetricsFromDb(db, { tourId, role });
      const baselineAvgMinutes = 17.7;
      const baselineAvgSeconds = 1062;
      const avgSec = metrics.sos?.avgResponseSeconds;
      const hasAvg = typeof avgSec === 'number';
      metrics.sos = {
        ...metrics.sos,
        baselineAvgMinutes,
        timeSavedMinutes: hasAvg ? Number(((baselineAvgSeconds - avgSec) / 60).toFixed(2)) : null,
        reductionPercent: hasAvg ? Number((((baselineAvgSeconds - avgSec) / baselineAvgSeconds) * 100).toFixed(1)) : null,
      };
      return sendJson(res, 200, metrics);
    }

    if (method === 'POST' && pathname === '/api/tourist/consent') {
      const body = await parseJsonBody(req);
      const tourist = store.tourists.find((t) => t.id === body.touristId);
      if (!tourist) return sendJson(res, 404, { error: 'Turista no encontrado.' });
      const tour = getTour(store, tourist.tourId);
      if (!tour) return sendJson(res, 404, { error: 'Tour no encontrado.' });
      if (body.authorized && tour.status === 'finalizado') {
        return sendJson(res, 403, { error: 'El tour ha finalizado; no se puede iniciar seguimiento.' });
      }
      const nowIso = getNow().toISOString();
      tourist.consentAuthorized = Boolean(body.authorized);
      tourist.consentUpdatedAt = nowIso;
      if (!tourist.consentAuthorized) {
        tourist.lastLocation = null;
        tourist.locationHistory = [];
      }
      persistState(store);
      return sendJson(res, 200, {
        ok: true,
        touristId: tourist.id,
        consentAuthorized: tourist.consentAuthorized,
        consentUpdatedAt: tourist.consentUpdatedAt
      });
    }

    if (method === 'POST' && pathname === '/api/tourist/location') {
      const body = await parseJsonBody(req);
      const tourist = store.tourists.find((t) => t.id === body.touristId);
      if (!tourist) return sendJson(res, 404, { error: 'Turista no encontrado.' });
      const tour = getTour(store, tourist.tourId);
      if (!tour) return sendJson(res, 404, { error: 'Tour no encontrado.' });
      if (!tourist.consentAuthorized) {
        return sendJson(res, 403, { error: 'Ubicación no autorizada por el turista.' });
      }
      if (tour.status === 'finalizado') {
        return sendJson(res, 403, { error: 'El tour ha finalizado; seguimiento detenido.' });
      }

      const rawPoints = Array.isArray(body.points)
        ? body.points
        : [{ lat: body.lat, lng: body.lng, accuracy: body.accuracy, capturedAt: body.capturedAt, message: body.message }];

      if (rawPoints.length === 0 || rawPoints.length > 100) {
        return sendJson(res, 400, { error: 'El lote debe contener entre 1 y 100 puntos de ubicación.' });
      }

      const serverNow = getNow();
      const receivedAt = serverNow.toISOString();
      const accepted = [];
      const topMessage = typeof body.message === 'string' && body.message.trim()
        ? body.message.trim().slice(0, 240)
        : null;

      for (const pt of rawPoints) {
        if (!pt || typeof pt !== 'object' || Array.isArray(pt)) {
          return sendJson(res, 400, { error: 'Formato de punto de ubicación inválido.' });
        }
        const lat = Number(pt.lat);
        const lng = Number(pt.lng);
        const accuracy = pt.accuracy !== undefined && pt.accuracy !== null ? Math.round(Number(pt.accuracy)) : 10;
        if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
          return sendJson(res, 400, { error: 'Coordenadas lat/lng inválidas.' });
        }
        const capturedAt = sanitizeTimeInput(pt.capturedAt, serverNow);
        if (!capturedAt) {
          return sendJson(res, 400, { error: 'capturedAt inválido.' });
        }
        const ptMsg = typeof pt.message === 'string' && pt.message.trim()
          ? pt.message.trim().slice(0, 240)
          : topMessage;
        accepted.push({
          lat,
          lng,
          accuracy: Number.isFinite(accuracy) ? accuracy : 10,
          capturedAt,
          receivedAt,
          ...(ptMsg ? { message: ptMsg } : {})
        });
      }

      accepted.sort((a, b) => Date.parse(a.capturedAt) - Date.parse(b.capturedAt));
      const latest = accepted[accepted.length - 1];
      tourist.lastLocation = latest;
      if (latest.message) {
        tourist.lastMessage = latest.message;
        tourist.lastMessageAt = receivedAt;
      }
      tourist.locationHistory = [...accepted, ...(tourist.locationHistory || [])].slice(0, 50);
      persistState(store);

      return sendJson(res, 200, {
        ok: true,
        acceptedCount: accepted.length,
        receivedAt,
        lastMessage: tourist.lastMessage || null,
        lastMessageAt: tourist.lastMessageAt || null,
        lastLocation: enrichLocation(latest, serverNow.getTime())
      });
    }

    if (method === 'POST' && pathname === '/api/tourist/message') {
      const body = await parseJsonBody(req);
      const tourist = store.tourists.find((t) => t.id === body.touristId);
      if (!tourist) return sendJson(res, 404, { error: 'Turista no encontrado.' });
      const tour = getTour(store, tourist.tourId);
      if (!tour) return sendJson(res, 404, { error: 'Tour no encontrado.' });
      if (tour.status === 'finalizado') {
        return sendJson(res, 403, { error: 'El tour ha finalizado.' });
      }
      const message = typeof body.message === 'string' ? body.message.trim().slice(0, 240) : '';
      if (!message) {
        return sendJson(res, 400, { error: 'Debe ingresar un mensaje para la agencia/guía.' });
      }
      const serverNow = getNow();
      const receivedAt = serverNow.toISOString();
      const nowIso = receivedAt;
      const eventCreatedAt = sanitizeTimeInput(body.capturedAt, serverNow) || receivedAt;
      tourist.lastMessage = message;
      tourist.lastMessageAt = receivedAt;

      const messageEvent = {
        id: 'MSG-' + crypto.randomBytes(3).toString('hex').toUpperCase(),
        tourId: tourist.tourId,
        touristId: tourist.id,
        touristName: tourist.name,
        message,
        status: 'pendiente',
        createdAt: eventCreatedAt,
        receivedAt: nowIso,
        attendedAt: null,
        attendedBy: null,
        lat: tourist.consentAuthorized && body.lat !== null && body.lat !== undefined && Number.isFinite(Number(body.lat)) ? Number(body.lat) : null,
        lng: tourist.consentAuthorized && body.lng !== null && body.lng !== undefined && Number.isFinite(Number(body.lng)) ? Number(body.lng) : null,
        accuracy: tourist.consentAuthorized && body.accuracy !== null && body.accuracy !== undefined && Number.isFinite(Number(body.accuracy)) ? Math.round(Number(body.accuracy)) : null,
        wasOfflineCaptured: Boolean(body.offlineCaptured) || (Date.parse(nowIso) - Date.parse(eventCreatedAt) > 15000),
        extra_json: null
      };
      store.messages = store.messages || [];
      store.messages.unshift(messageEvent);

      if (tourist.consentAuthorized && Number.isFinite(Number(body.lat)) && Number.isFinite(Number(body.lng))) {
        const capturedAt = sanitizeTimeInput(body.capturedAt, serverNow) || receivedAt;
        const point = {
          lat: Number(body.lat),
          lng: Number(body.lng),
          accuracy: Number.isFinite(Number(body.accuracy)) ? Math.round(Number(body.accuracy)) : 12,
          capturedAt,
          receivedAt,
          message
        };
        tourist.lastLocation = point;
        tourist.locationHistory = [point, ...(tourist.locationHistory || [])].slice(0, 50);
      }

      persistState(store);
      return sendJson(res, 200, {
        ok: true,
        touristId: tourist.id,
        lastMessage: tourist.lastMessage,
        lastMessageAt: tourist.lastMessageAt,
        lastLocation: tourist.consentAuthorized ? enrichLocation(tourist.lastLocation, serverNow.getTime()) : null,
        messageEvent
      });
    }

    if (method === 'POST' && pathname === '/api/sos') {
      const body = await parseJsonBody(req);
      const tourist = store.tourists.find((t) => t.id === body.touristId);
      if (!tourist) return sendJson(res, 404, { error: 'Turista no encontrado.' });
      const requestedTourId = body.tourId !== undefined ? body.tourId : tourist.tourId;
      const tour = getTour(store, requestedTourId);
      if (!tour) return sendJson(res, 404, { error: 'Tour no encontrado.' });
      if (tour.status === 'finalizado') {
        return sendJson(res, 409, { error: 'El tour ya finalizó.' });
      }

      const serverNow = getNow();
      const receivedAt = serverNow.toISOString();
      const capturedAt = sanitizeTimeInput(body.capturedAt, serverNow);
      if (!capturedAt) return sendJson(res, 400, { error: 'capturedAt inválido.' });

      const lat = body.lat !== null && body.lat !== undefined && Number.isFinite(Number(body.lat))
        ? Number(body.lat)
        : (tourist.consentAuthorized ? tourist.lastLocation?.lat ?? null : null);
      const lng = body.lng !== null && body.lng !== undefined && Number.isFinite(Number(body.lng))
        ? Number(body.lng)
        : (tourist.consentAuthorized ? tourist.lastLocation?.lng ?? null : null);
      const accuracy = body.accuracy !== null && body.accuracy !== undefined && Number.isFinite(Number(body.accuracy))
        ? Math.round(Number(body.accuracy))
        : (tourist.consentAuthorized ? tourist.lastLocation?.accuracy ?? null : null);

      const delayMs = Date.parse(receivedAt) - Date.parse(capturedAt);
      const msg = typeof body.message === 'string' && body.message.trim()
        ? body.message.trim().slice(0, 240)
        : 'Solicitud de asistencia SOS';
      const alert = {
        id: 'SOS-' + crypto.randomBytes(3).toString('hex').toUpperCase(),
        tourId: tour.id,
        touristId: tourist.id,
        touristName: tourist.name,
        status: 'enviada_recibida',
        message: msg,
        lat,
        lng,
        accuracy,
        capturedAt,
        receivedAt,
        wasOfflineCaptured: Boolean(body.offlineCaptured) || delayMs > 15_000,
        attendedAt: null,
        attendedBy: null
      };

      store.sosAlerts.unshift(alert);
      persistState(store);
      return sendJson(res, 201, { ok: true, alert });
    }

    const sosAttendMatch = pathname.match(/^\/api\/sos\/([^/]+)\/attend$/);
    if (method === 'POST' && sosAttendMatch) {
      const session = requireOperatorAuth(req, res, ['technician', 'reservas']);
      if (!session) return;
      const alertId = decodeURIComponent(sosAttendMatch[1]);
      const alert = store.sosAlerts.find((a) => a.id === alertId);
      if (!alert) return sendJson(res, 404, { error: 'Alerta SOS no encontrada.' });
      const body = await parseJsonBody(req);
      const tour = getTour(store, alert.tourId);
      alert.status = 'atendida';
      alert.attendedAt = getNow().toISOString();
      alert.attendedBy = body.operatorName || body.technicianName || session.username || tour?.technicianName || 'Operador';
      persistState(store);
      return sendJson(res, 200, { ok: true, alert });
    }

    const messageAttendMatch = pathname.match(/^\/api\/tourist\/messages\/([^/]+)\/attend$/);
    if (method === 'POST' && messageAttendMatch) {
      const session = requireOperatorAuth(req, res, ['technician', 'reservas']);
      if (!session) return;
      const messageId = decodeURIComponent(messageAttendMatch[1]);
      const message = (store.messages || []).find((item) => item.id === messageId);
      if (!message) return sendJson(res, 404, { error: 'Mensaje no encontrado.' });
      const body = await parseJsonBody(req);
      message.status = 'atendida';
      message.attendedAt = getNow().toISOString();
      message.attendedBy = body.operatorName || body.technicianName || session.username;
      persistState(store);
      return sendJson(res, 200, { ok: true, message });
    }

    if (method === 'POST' && pathname === '/api/incidents') {
      const session = requireOperatorAuth(req, res, ['technician']);
      if (!session) return;
      const body = await parseJsonBody(req);
      const tour = getTour(store, body.tourId);
      if (!tour) return sendJson(res, 404, { error: 'Tour no encontrado.' });
      const tourist = store.tourists.find((t) => t.id === body.touristId && t.tourId === tour.id);
      if (!tourist) return sendJson(res, 404, { error: 'Turista no pertenece al tour indicado.' });

      const nowIso = getNow().toISOString();
      const note = typeof body.note === 'string' ? body.note.trim().slice(0, 300) : '';
      const incident = {
        id: 'INC-' + crypto.randomBytes(3).toString('hex').toUpperCase(),
        tourId: tour.id,
        touristId: tourist.id,
        touristName: tourist.name,
        status: 'abierta',
        currentStep: 'detectada',
        guideWithGroup: true,
        notes: note,
        createdAt: nowIso,
        updatedAt: nowIso,
        reincorporatedAt: null,
        steps: [
          {
            step: 'detectada',
            label: INCIDENT_STEPS.detectada,
            at: nowIso,
            note
          }
        ]
      };
      store.incidents.unshift(incident);
      persistState(store);
      return sendJson(res, 201, { ok: true, incident });
    }

    const incStepMatch = pathname.match(/^\/api\/incidents\/([^/]+)\/step$/);
    if (method === 'POST' && incStepMatch) {
      const incId = decodeURIComponent(incStepMatch[1]);
      const incident = store.incidents.find((i) => i.id === incId);
      if (!incident) return sendJson(res, 404, { error: 'Incidencia no encontrada.' });
      const body = await parseJsonBody(req);
      const step = body.step;
      if (typeof step !== 'string' || !Object.hasOwn(INCIDENT_STEPS, step) || step === 'detectada') {
        return sendJson(res, 400, { error: 'Paso de incidencia inválido.' });
      }

      const nowIso = getNow().toISOString();
      const note = typeof body.note === 'string' ? body.note.trim().slice(0, 300) : '';
      incident.currentStep = step;
      incident.updatedAt = nowIso;
      if (step === 'escalada_reservas') {
        incident.status = 'escalada_reservas';
      } else if (step === 'reincorporado') {
        incident.status = 'reincorporado';
        incident.reincorporatedAt = nowIso;
      }
      incident.steps.push({
        step,
        label: INCIDENT_STEPS[step],
        at: nowIso,
        note
      });
      persistState(store);
      return sendJson(res, 200, { ok: true, incident });
    }

    if (method === 'POST' && pathname === '/api/reservas/schedule') {
      const session = requireOperatorAuth(req, res, ['reservas']);
      if (!session) return;
      const body = await parseJsonBody(req);
      const tour = getTour(store, body.tourId);
      if (!tour) return sendJson(res, 404, { error: 'Tour no encontrado.' });
      const timestamp = sanitizeTimeInput(body.time, getNow());
      if (!timestamp) return sendJson(res, 400, { error: 'Hora de registro inválida.' });

      const action = body.action;
      if (action === 'start') {
        tour.status = 'activo';
        tour.startedAt = timestamp;
        tour.finishedAt = null;
      } else if (action === 'arrival' || action === 'departure') {
        if (typeof body.pointId !== 'string' || !Object.hasOwn(tour.checkpoints, body.pointId)) {
          return sendJson(res, 400, { error: 'Complejo del itinerario inválido.' });
        }
        if (action === 'arrival') {
          tour.checkpoints[body.pointId].arrivalAt = timestamp;
          tour.currentPointId = body.pointId;
        } else {
          tour.checkpoints[body.pointId].departureAt = timestamp;
        }
      } else if (action === 'finish') {
        tour.status = 'finalizado';
        tour.finishedAt = timestamp;
        if (tour.exceptionalAccess?.active) {
          tour.exceptionalAccess.active = false;
          tour.exceptionalAccess.endedAt = timestamp;
        }
      } else {
        return sendJson(res, 400, { error: 'Acción de horario inválida.' });
      }

      persistState(store);
      return sendJson(res, 200, { ok: true, tour });
    }

    if (method === 'GET' && pathname === '/api/reservas/registros') {
      const session = requireOperatorAuth(req, res, ['reservas']);
      if (!session) return;
      const tourId = urlObj.searchParams.get('tourId');
      if (tourId && !getTour(store, tourId)) {
        return sendJson(res, 404, { error: 'Tour no encontrado.' });
      }
      const reservations = (store.reservations || [])
        .filter((r) => !tourId || r.tourId === tourId)
        .slice()
        .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')))
        .map((r) => ({
          ...r,
          tourists: store.tourists.filter((t) => t.reservationId === r.id)
        }));
      const incidents = (store.incidents || []).filter((inc) => !tourId || inc.tourId === tourId);
      return sendJson(res, 200, { ok: true, reservations, incidents });
    }

    if (method === 'POST' && pathname === '/api/public/reservas/registros') {
      const retryAfter = checkPublicReservationRateLimit(req, getNow().getTime());
      if (retryAfter) {
        res.writeHead(429, { 'Content-Type': 'application/json; charset=UTF-8', 'Cache-Control': 'no-store', 'Retry-After': String(retryAfter) });
        return res.end(JSON.stringify({ error: 'Límite de solicitudes excedido. Intente nuevamente más tarde.' }));
      }
      const body = await parseJsonBody(req);
      const result = createReservation(store, body, 'autoregistro', getNow, persistState);
      return sendJson(res, result.statusCode, result.payload);
    }

    if (method === 'POST' && pathname === '/api/reservas/registros') {
      const session = requireOperatorAuth(req, res, ['reservas']);
      if (!session) return;
      const body = await parseJsonBody(req);
      const result = createReservation(store, body, session.username, getNow, persistState);
      return sendJson(res, result.statusCode, result.payload);
    }
    const addRegTouristsMatch = pathname.match(/^\/api\/reservas\/registros\/([^/]+)\/tourists$/);
    if (method === 'POST' && addRegTouristsMatch) {
      const session = requireOperatorAuth(req, res, ['reservas']);
      if (!session) return;
      const resId = decodeURIComponent(addRegTouristsMatch[1]);
      const reservation = (store.reservations || []).find((r) => r.id === resId);
      if (!reservation) {
        return sendJson(res, 404, { error: 'Reserva no encontrada.' });
      }
      const body = await parseJsonBody(req);
      const existingInRes = store.tourists.filter((t) => t.reservationId === reservation.id);
      const validatedResult = validateReservationTourists(body.tourists, existingInRes);
      if (validatedResult.error) {
        return sendJson(res, 400, { error: validatedResult.error });
      }

      const createdTourists = [];
      for (let i = 0; i < validatedResult.tourists.length; i++) {
        const vt = validatedResult.tourists[i];
        const touristObj = {
          id: generateUniqueId('T-', [...store.tourists, ...createdTourists]),
          tourId: reservation.tourId,
          reservationId: reservation.id,
          name: vt.name,
          passportNumber: vt.passportNumber,
          phone: vt.phone,
          isLead: existingInRes.length === 0 && i === 0,
          consentAuthorized: false,
          consentUpdatedAt: null,
          lastLocation: null,
          lastMessage: null,
          lastMessageAt: null,
          locationHistory: []
        };
        createdTourists.push(touristObj);
      }

      reservation.updatedAt = getNow().toISOString();
      store.tourists.push(...createdTourists);
      persistState(store);
      return sendJson(res, 201, { ok: true, reservation, tourists: createdTourists });
    }

    if (method === 'POST' && pathname === '/api/reservas/exceptional-access') {
      const session = requireOperatorAuth(req, res, ['reservas']);
      if (!session) return;
      const body = await parseJsonBody(req);
      const tour = getTour(store, body.tourId);
      if (!tour) return sendJson(res, 404, { error: 'Tour no encontrado.' });
      const nowIso = getNow().toISOString();

      if (body.action === 'enable') {
        if (tour.status === 'finalizado') {
          return sendJson(res, 409, { error: 'El tour está finalizado; no procede acceso excepcional.' });
        }
        const reason = typeof body.reason === 'string' ? body.reason.trim().slice(0, 300) : '';
        const inc = typeof body.incidentId === 'string' && body.incidentId
          ? store.incidents.find((i) => i.id === body.incidentId && i.tourId === tour.id)
          : null;
        const effectiveReason = reason || (inc ? `Incidencia ${inc.id}: ${inc.touristName}` : '');
        if (!effectiveReason) {
          return sendJson(res, 400, { error: 'Debe indicar el motivo o incidencia escalada para habilitar el acceso excepcional.' });
        }
        const authorizedBy = typeof body.authorizedBy === 'string' && body.authorizedBy.trim()
          ? body.authorizedBy.trim().slice(0, 120)
          : 'Área de Reservas';
        tour.exceptionalAccess = {
          active: true,
          reason: effectiveReason,
          incidentId: inc ? inc.id : null,
          enabledAt: nowIso,
          enabledBy: authorizedBy,
          endedAt: null
        };
      } else if (body.action === 'disable') {
        tour.exceptionalAccess = {
          ...tour.exceptionalAccess,
          active: false,
          endedAt: nowIso
        };
      } else {
        return sendJson(res, 400, { error: 'Acción de acceso excepcional inválida.' });
      }

      persistState(store);
      return sendJson(res, 200, { ok: true, tour });
    }

    if (method === 'POST' && pathname === '/api/demo/reset') {
      store = buildDefaultState(getNow());
      persistState(store);
      return sendJson(res, 200, { ok: true });
    }

    return sendJson(res, 404, { error: 'Endpoint no encontrado.' });
  }

  const PUBLIC_STATIC_FILES = new Set([
    'index.html',
    'app.js',
    'pwa.js',
    'style.css',
    'manifest.json',
    'sw.js',
    'favicon.ico'
  ]);
  const ALLOWED_ICON_EXTS = new Set(['.png', '.jpg', '.jpeg', '.svg', '.ico']);

  function serveStatic(req, res, rawPath) {
    let decodedPath;
    try {
      decodedPath = decodeURIComponent(rawPath);
    } catch {
      res.writeHead(400, { 'Content-Type': 'text/plain; charset=UTF-8' });
      res.end('Bad Request');
      return;
    }

    const urlPath = decodedPath === '' || decodedPath === '/' ? 'index.html' : decodedPath.replace(/^[/\\]+/, '');
    const filePath = path.resolve(__dirname, urlPath);
    const rel = path.relative(__dirname, filePath);

    if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=UTF-8' });
      res.end('Not Found');
      return;
    }

    const lowerRel = rel.replace(/\\/g, '/').toLowerCase();
    const segments = lowerRel.split('/');
    const hasHiddenSegment = segments.some((seg) => seg.startsWith('.'));
    const blockedFiles = new Set(['server.js', 'package.json', 'caddyfile']);
    const isBlockedPrefix =
      blockedFiles.has(lowerRel) ||
      segments[0] === 'data' ||
      segments[0] === 'test';

    const ext = path.extname(lowerRel);
    const isAllowedIcon =
      segments.length === 2 &&
      segments[0] === 'icons' &&
      ALLOWED_ICON_EXTS.has(ext);
    const isAllowedPublic = PUBLIC_STATIC_FILES.has(lowerRel) || isAllowedIcon;

    if (hasHiddenSegment || isBlockedPrefix || !isAllowedPublic) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=UTF-8' });
      res.end('Not Found');
      return;
    }

    fs.readFile(filePath, (err, data) => {
      if (err) {
        if (err.code === 'ENOENT') {
          res.writeHead(404, { 'Content-Type': 'text/plain; charset=UTF-8' });
          res.end('Not Found');
        } else {
          res.writeHead(500, { 'Content-Type': 'text/plain; charset=UTF-8' });
          res.end('Server Error');
        }
        return;
      }

      res.writeHead(200, {
        'Content-Type': MIME_TYPES[ext] || 'application/octet-stream',
        'Cache-Control': 'no-cache',
        'Service-Worker-Allowed': '/'
      });
      res.end(data);
    });
  }

  const server = http.createServer(async (req, res) => {
    try {
      const urlObj = new URL(req.url, 'http://127.0.0.1');
      if (urlObj.pathname === '/cuscosafe') {
        res.writeHead(308, { Location: `/cuscosafe/${urlObj.search}` });
        res.end();
        return;
      }
      if (urlObj.pathname.startsWith('/cuscosafe/')) {
        urlObj.pathname = urlObj.pathname.slice('/cuscosafe'.length) || '/';
      }

      if (urlObj.pathname.startsWith('/api/')) {
        await handleApi(req, res, urlObj);
        return;
      }

      serveStatic(req, res, urlObj.pathname);
    } catch (err) {
      const status = err.statusCode || 500;
      sendJson(res, status, { error: err.message || 'Error interno del servidor' });
    }
  });

  server.on('close', () => {
    try {
      db.close();
    } catch {
      // ignore close errors
    }
  });

  return server;
}

const isEntrypoint =
  process.env.CUSCOSAFE_NO_AUTOSTART !== '1' &&
  ((process.argv[1] && path.resolve(process.argv[1]) === path.resolve(__filename)) ||
    (process.env.pm_exec_path && path.resolve(process.env.pm_exec_path) === path.resolve(__filename)));

if (isEntrypoint) {
  const server = createAppServer();
  server.listen(PORT, '127.0.0.1', () => {
    console.log(`CuscoSafe Web PWA escuchando en http://127.0.0.1:${PORT}`);
  });
}
