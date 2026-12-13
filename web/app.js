// ============================================================
// CuscoSafe PWA - Alineación Literal con Tesis (Cap. I - VI)
// EPG YUYARIY S.A.C. · SENATI
// ============================================================

const API_BASE = window.location.pathname.startsWith('/cuscosafe') ? '/cuscosafe/api' : '/api';
const STALE_SECONDS = 120;

const STORAGE_KEYS = {
  pendingPoints: 'cuscosafe_pending_points_v9',
  pendingSos: 'cuscosafe_pending_sos_v9',
  lastReceived: 'cuscosafe_last_received_v9'
};

const DEFAULT_PICKUP_POINT = {
  id: 'plaza_regocijo',
  order: 0,
  name: 'Plaza Regocijo (Recojo)',
  lat: -13.5169,
  lng: -71.9799
};

const DEFAULT_POINTS = [
  { id: 'qenqo', order: 1, name: "Q'enqo", lat: -13.5091, lng: -71.9708 },
  { id: 'tambomachay', order: 2, name: 'Tambomachay', lat: -13.4803, lng: -71.9672 },
  { id: 'pucapucara', order: 3, name: 'Puca Pucara', lat: -13.4832, lng: -71.9616 },
  { id: 'sacsayhuaman', order: 4, name: 'Sacsayhuamán', lat: -13.5080, lng: -71.9816 },
  { id: 'sancristobal', order: 5, name: 'San Cristóbal', lat: -13.5133, lng: -71.9806 },
  { id: 'plaza_armas', order: 6, name: 'Plaza de Armas', lat: -13.5160, lng: -71.9788 },
  { id: 'pampa_castillo', order: 7, name: 'Pampa del Castillo', lat: -13.5191, lng: -71.9767 },
  { id: 'qoricancha', order: 8, name: 'Qoricancha', lat: -13.5204, lng: -71.9754 }
];

const DEFAULT_OFFICE = {
  name: 'EPG YUYARIY S.A.C.',
  address: 'Av. El Sol 627-A int. 201, Cusco',
  lat: -13.5186,
  lng: -71.9772
};

const appState = {
  role: 'tourist',
  touristId: 'T-A1',
  techTourId: 'grupo-a',
  resTourId: 'grupo-a',
  simulatedOffline: false,
  serverReachable: true,
  serverState: null,
  serverClockOffsetMs: 0,
  geoWatchId: null,
  lastCapturedLoc: null,
  lastConfirmedReceivedAt: localStorage.getItem(STORAGE_KEYS.lastReceived) || null,
  pendingPoints: loadJsonArray(STORAGE_KEYS.pendingPoints),
  pendingSos: loadJsonArray(STORAGE_KEYS.pendingSos),
  activeModalTrigger: null,
  maps: {
    tourist: null,
    technician: null,
    reservas: null
  },
  mapLayers: {
    touristDynamic: null,
    technicianDynamic: null,
    reservasDynamic: null
  }
};

// ============================================================
// Utilidades
// ============================================================
function loadJsonArray(key) {
  try {
    const parsed = JSON.parse(localStorage.getItem(key) || '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function saveJsonArray(key, arr) {
  localStorage.setItem(key, JSON.stringify(arr));
}

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function isEffectivelyOnline() {
  return navigator.onLine && !appState.simulatedOffline;
}

function formatTime(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleTimeString('es-PE', {
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hour12: false
  });
}

function renderTouristMessages(containerId, messages, { mapRole, coordinatesRestricted }) {
  const container = document.getElementById(containerId);
  if (!container) return;
  if (!Array.isArray(messages) || !messages.length) {
    container.innerHTML = '<p class="muted-small">Sin mensajes de pasajeros.</p>';
    return;
  }
  container.innerHTML = messages.map((message) => {
    const attended = message.status === 'atendida';
    const hasCoords = message.lat !== null && message.lat !== undefined && message.lng !== null && message.lng !== undefined && Number.isFinite(Number(message.lat)) && Number.isFinite(Number(message.lng));
    return `<div class="item-card ${attended ? '' : 'message-pending'}">
      <div class="item-card-top"><strong>${escapeHtml(message.touristName || message.name || 'Pasajero')}</strong><span class="status-pill ${attended ? 'status-active' : 'status-warning'}">${attended ? 'Atendida' : 'Pendiente'}</span></div>
      <div class="meta-lines"><span><strong>${escapeHtml(message.id)}</strong> · ${escapeHtml(message.message)}</span>
        <span>Envío: <strong>${escapeHtml(formatTime(message.createdAt))}</strong> · Recepción: <strong>${escapeHtml(formatTime(message.receivedAt))}</strong></span>
        ${hasCoords ? `<span>Coordenadas: ${message.lat.toFixed(5)}, ${message.lng.toFixed(5)}</span>` : ''}
        ${attended ? `<span>Atendida a las ${escapeHtml(formatTime(message.attendedAt))} por ${escapeHtml(message.attendedBy || 'Operador')}</span>` : ''}
      </div>
      ${coordinatesRestricted ? '<p class="protected-coordinates-note">Coordenadas protegidas (requiere acceso excepcional)</p>' : ''}
      ${hasCoords ? `<button type="button" class="btn btn-outline btn-sm" data-focus-role="${escapeHtml(mapRole)}" data-focus-lat="${message.lat}" data-focus-lng="${message.lng}">Ver en mapa</button>` : ''}
      ${!attended ? `<button type="button" class="btn btn-safe btn-sm" data-attend-message="${escapeHtml(message.id)}">Marcar como atendida</button>` : ''}
    </div>`;
  }).join('');
}

function renderSosAlerts(containerId, alerts, { mapRole, canFocus }) {
  const container = document.getElementById(containerId);
  if (!container) return;
  if (!Array.isArray(alerts) || !alerts.length) {
    container.innerHTML = '<p class="muted-small">No hay solicitudes SOS recibidas en este grupo.</p>';
    return;
  }
  container.innerHTML = alerts.map((alert) => {
    const attended = alert.status === 'atendida';
    const hasCoords = alert.lat !== null && alert.lat !== undefined && alert.lng !== null && alert.lng !== undefined && Number.isFinite(Number(alert.lat)) && Number.isFinite(Number(alert.lng));
    return `<div class="item-card ${attended ? '' : 'is-sos-active'}">
      <div class="item-card-top"><strong>SOS: ${escapeHtml(alert.touristName || 'Pasajero')} (${escapeHtml(alert.id)})</strong><span class="status-pill ${attended ? 'status-active' : 'status-warning'}">${attended ? 'Atendida' : 'Pendiente'}</span></div>
      <div class="meta-lines"><span>${escapeHtml(alert.message || 'Solicitud de asistencia')}</span>
        <span>Envío: <strong>${escapeHtml(formatTime(alert.createdAt || alert.capturedAt))}</strong> · Recepción: <strong>${escapeHtml(formatTime(alert.receivedAt))}</strong></span>
        ${hasCoords ? `<span>Coordenadas: ${alert.lat.toFixed(5)}, ${alert.lng.toFixed(5)}</span>` : ''}
        ${attended ? `<span>Atendida a las ${escapeHtml(formatTime(alert.attendedAt))} por ${escapeHtml(alert.attendedBy || 'Operador')}</span>` : ''}
      </div>
      ${alert.wasOfflineCaptured ? '<div class="offline-context-badge">Capturada sin conexión y sincronizada después: verificar si sigue vigente antes de asumir emergencia nueva.</div>' : ''}
      ${hasCoords && canFocus ? `<button type="button" class="btn btn-outline btn-sm" data-focus-role="${escapeHtml(mapRole)}" data-focus-lat="${alert.lat}" data-focus-lng="${alert.lng}">Ver en mapa</button>` : ''}
      ${!attended ? `<button type="button" class="btn btn-safe btn-sm" data-attend-sos="${escapeHtml(alert.id)}">Marcar como atendida</button>` : ''}
    </div>`;
  }).join('');
}

function formatAgeSeconds(seconds) {
  if (seconds === null || seconds === undefined || Number.isNaN(seconds)) return '—';
  const s = Math.max(0, Math.round(seconds));
  if (s < 60) return `hace ${s} s`;
  const mins = Math.floor(s / 60);
  const rem = s % 60;
  return `hace ${mins} min ${rem} s`;
}

function computeElapsedSeconds(iso) {
  if (!iso) return null;
  const ms = Date.parse(iso);
  if (Number.isNaN(ms)) return null;
  const approxServerNow = Date.now() + appState.serverClockOffsetMs;
  return Math.max(0, Math.round((approxServerNow - ms) / 1000));
}

function showBanner(msg) {
  const banner = document.getElementById('alert-banner');
  const text = document.getElementById('alert-message');
  if (!banner || !text) return;
  text.textContent = msg;
  banner.classList.remove('alert-hidden');
  clearTimeout(showBanner._timer);
  showBanner._timer = setTimeout(() => {
    banner.classList.add('alert-hidden');
  }, 5000);
}

const OPERATOR_AUTH_KEY = 'cuscosafe_operator_auth';

function getOperatorAuth() {
  try {
    const raw = localStorage.getItem(OPERATOR_AUTH_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

function setOperatorAuth(auth) {
  try {
    localStorage.setItem(OPERATOR_AUTH_KEY, JSON.stringify(auth));
  } catch {
    // ignore storage errors
  }
}

function clearOperatorAuth() {
  try {
    localStorage.removeItem(OPERATOR_AUTH_KEY);
  } catch {
    // ignore storage errors
  }
}

function applyOperatorAuthUI() {
  const auth = getOperatorAuth();
  const techBtn = document.querySelector('.nav-btn[data-role="technician"]');
  const resBtn = document.querySelector('.nav-btn[data-role="reservas"]');
  const loginOpenBtn = document.getElementById('btn-operator-login-open');
  const logoutBtn = document.getElementById('btn-operator-logout');

  if (techBtn) techBtn.classList.add('hidden');
  if (resBtn) resBtn.classList.add('hidden');

  if (auth && auth.token && (auth.role === 'technician' || auth.role === 'reservas')) {
    const activeBtn = auth.role === 'technician' ? techBtn : resBtn;
    if (activeBtn) activeBtn.classList.remove('hidden');
    if (loginOpenBtn) loginOpenBtn.classList.add('hidden');
    if (logoutBtn) logoutBtn.classList.remove('hidden');
  } else {
    if (loginOpenBtn) loginOpenBtn.classList.remove('hidden');
    if (logoutBtn) logoutBtn.classList.add('hidden');
  }
}

async function apiRequest(path, options = {}) {
  if (!isEffectivelyOnline()) {
    throw new Error('SIN_CONEXION');
  }
  const auth = getOperatorAuth();
  const authHeaders = auth && auth.token ? { Authorization: `Bearer ${auth.token}` } : {};
  const resp = await fetch(`${API_BASE}${path}`, {
    headers: { 'Content-Type': 'application/json', ...authHeaders, ...(options.headers || {}) },
    ...options
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    const err = new Error(data.error || `Error HTTP ${resp.status}`);
    err.status = resp.status;
    throw err;
  }
  return data;
}

// ============================================================
// Mapas Leaflet 2D
// ============================================================
function createBaseLeafletMap(containerId, points = DEFAULT_POINTS, office = DEFAULT_OFFICE, pickup = DEFAULT_PICKUP_POINT) {
  if (typeof L === 'undefined') return null;
  const map = L.map(containerId, { zoomControl: true, attributionControl: false });
  map.createPane('touristsPane');
  map.getPane('touristsPane').style.zIndex = 650;
  L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 19 }).addTo(map);

  const latLngs = points.map((p) => [p.lat, p.lng]);
  L.polyline(latLngs, { color: '#A64B42', weight: 2.5, dashArray: '5, 5', opacity: 0.8 }).addTo(map);

  if (pickup && Number.isFinite(pickup.lat) && Number.isFinite(pickup.lng)) {
    const pickupPin = L.divIcon({
      className: 'cusco-pickup-pin',
      html: `<div style="background:#A43820;color:#FFFFFF;border:2px solid #FFFFFF;border-radius:50%;width:22px;height:22px;display:flex;align-items:center;justify-content:center;font-size:10px;font-weight:700;">R</div>`,
      iconSize: [22, 22],
      iconAnchor: [11, 11]
    });
    L.marker([pickup.lat, pickup.lng], { icon: pickupPin, zIndexOffset: 150 })
      .bindPopup(`<strong>${escapeHtml(pickup.name)}</strong><br><small>${pickup.lat.toFixed(4)}, ${pickup.lng.toFixed(4)}</small>`)
      .addTo(map);
  }

  points.forEach((pt) => {
    const pin = L.divIcon({
      className: 'cusco-point-pin',
      html: `<div style="background:#1F2933;color:#FBF6EA;border:2px solid #C89B3C;border-radius:50%;width:22px;height:22px;display:flex;align-items:center;justify-content:center;font-size:11px;font-weight:700;">${pt.order}</div>`,
      iconSize: [22, 22],
      iconAnchor: [11, 11]
    });
    L.marker([pt.lat, pt.lng], { icon: pin, zIndexOffset: 100 })
      .bindPopup(`<strong>${pt.order}. ${escapeHtml(pt.name)}</strong><br><small>${pt.lat.toFixed(4)}, ${pt.lng.toFixed(4)}</small>`)
      .addTo(map);
  });

  const officePin = L.divIcon({
    className: 'cusco-office-pin',
    html: `<div style="background:#C89B3C;color:#1F2933;border:1.5px solid #1F2933;border-radius:4px;width:18px;height:18px;display:flex;align-items:center;justify-content:center;font-size:10px;font-weight:800;" title="Sede EPG YUYARIY">Y</div>`,
    iconSize: [18, 18],
    iconAnchor: [22, 9]
  });
  L.marker([office.lat, office.lng], { icon: officePin, zIndexOffset: -200 })
    .bindPopup(`<strong>${escapeHtml(office.name)}</strong><br><small>${escapeHtml(office.address)}</small>`)
    .addTo(map);

  map.fitBounds(L.latLngBounds(latLngs), { padding: [24, 24] });
  return map;
}

function createTouristMapMarker(lat, lng, color, popupHtml) {
  const icon = L.divIcon({
    className: 'cusco-tourist-pin',
    html: `<div style="width:16px;height:16px;border-radius:50%;background:${color};border:2.5px solid #FFFFFF;"></div>`,
    iconSize: [16, 16],
    iconAnchor: [8, 8]
  });
  return L.marker([lat, lng], { icon, pane: 'touristsPane', zIndexOffset: 500 }).bindPopup(popupHtml);
}

function centerMapOnRoute(roleKey) {
  const map = appState.maps[roleKey];
  if (!map) return;
  const pts = (appState.serverState?.points || DEFAULT_POINTS).map((p) => [p.lat, p.lng]);
  map.fitBounds(L.latLngBounds(pts), { padding: [24, 24] });
}

function ensureMap(roleKey, containerId) {
  if (!appState.maps[roleKey]) {
    const pts = appState.serverState?.points || DEFAULT_POINTS;
    const office = appState.serverState?.agencyOffice || DEFAULT_OFFICE;
    const pickup = appState.serverState?.pickupPoint || DEFAULT_PICKUP_POINT;
    const map = createBaseLeafletMap(containerId, pts, office, pickup);
    if (map) {
      appState.maps[roleKey] = map;
      appState.mapLayers[`${roleKey}Dynamic`] = L.layerGroup().addTo(map);
    }
  } else {
    setTimeout(() => appState.maps[roleKey]?.invalidateSize(), 60);
  }
  return appState.maps[roleKey];
}

function destroyMap(roleKey) {
  if (appState.maps[roleKey]) {
    appState.maps[roleKey].remove();
    appState.maps[roleKey] = null;
    appState.mapLayers[`${roleKey}Dynamic`] = null;
  }
}

// ============================================================
// Conectividad y Store & Forward (localStorage)
// ============================================================
function updateNetworkUI() {
  const online = isEffectivelyOnline();
  const connected = online && appState.serverReachable;
  const badge = document.getElementById('network-badge');
  const label = document.getElementById('network-status-text');
  const tConn = document.getElementById('t-connection-label');

  if (badge) {
    badge.className = `badge ${connected ? 'badge-online' : 'badge-offline'}`;
  }
  if (label) {
    label.textContent = appState.simulatedOffline
      ? 'Sin conexión (Simulado)'
      : !online
        ? 'Sin conexión'
        : !appState.serverReachable
          ? 'Sin respuesta del servidor'
          : 'En línea';
  }
  if (tConn) {
    tConn.textContent = appState.simulatedOffline
      ? 'Sin conexión (Simulado)'
      : !online
        ? 'Sin conexión'
        : !appState.serverReachable
          ? 'Servidor no disponible'
          : 'En línea';
  }

  document.querySelectorAll('.map-offline-note').forEach((el) => {
    el.classList.toggle('hidden', online);
  });

  const pendingForTourist = appState.pendingPoints.filter((p) => p.touristId === appState.touristId).length;
  const bufEl = document.getElementById('t-buffer-count');
  if (bufEl) {
    bufEl.textContent = `${pendingForTourist} punto${pendingForTourist === 1 ? '' : 's'} pendiente${pendingForTourist === 1 ? '' : 's'}`;
  }

  const connBrowser = document.getElementById('conn-browser-online');
  const connEff = document.getElementById('conn-effective-state');
  const connPts = document.getElementById('conn-pending-points');
  const connSos = document.getElementById('conn-pending-sos');
  const connSync = document.getElementById('conn-last-sync');
  const toggleBtn = document.getElementById('btn-toggle-sim-offline');

  if (connBrowser) connBrowser.textContent = navigator.onLine ? 'En línea' : 'Sin conexión';
  if (connEff) {
    connEff.textContent = connected
      ? 'En línea'
      : !online
        ? 'Sin conexión'
        : 'Sin respuesta del servidor';
  }
  if (connPts) connPts.textContent = String(appState.pendingPoints.length);
  if (connSos) connSos.textContent = String(appState.pendingSos.length);
  if (connSync) connSync.textContent = `Última recepción confirmada: ${formatTime(appState.lastConfirmedReceivedAt)}`;
  if (toggleBtn) {
    toggleBtn.textContent = appState.simulatedOffline
      ? 'Restaurar conexión'
      : 'Simular sin conexión (prueba)';
  }
}

async function flushPendingQueues(silent = false) {
  if (!isEffectivelyOnline()) return;

  // 1. Store & Forward de puntos de ubicación
  if (appState.pendingPoints.length > 0) {
    const grouped = {};
    for (const pt of appState.pendingPoints) {
      if (!grouped[pt.touristId]) grouped[pt.touristId] = [];
      grouped[pt.touristId].push(pt);
    }

    const remaining = [];
    let syncedPoints = 0;

    for (const [tid, pts] of Object.entries(grouped)) {
      try {
        const res = await apiRequest('/tourist/location', {
          method: 'POST',
          body: JSON.stringify({
            touristId: tid,
            points: pts.map((p) => ({
              lat: p.lat,
              lng: p.lng,
              accuracy: p.accuracy,
              capturedAt: p.capturedAt,
              ...(p.message ? { message: p.message } : {})
            }))
          })
        });
        syncedPoints += res.acceptedCount || pts.length;
        appState.lastConfirmedReceivedAt = res.receivedAt;
        localStorage.setItem(STORAGE_KEYS.lastReceived, res.receivedAt);
      } catch (err) {
        if (err.status === 403 || err.status === 404) {
          // Consentimiento revocado o tour finalizado: descartar puntos no autorizados
          if (!silent) showBanner(`Aviso: ${err.message}`);
        } else {
          remaining.push(...pts);
        }
      }
    }

    appState.pendingPoints = remaining;
    saveJsonArray(STORAGE_KEYS.pendingPoints, remaining);
    if (syncedPoints > 0 && !silent) {
      showBanner(`Store & Forward: ${syncedPoints} punto(s) sincronizado(s) con el servidor.`);
    }
  }

  // 2. SOS pendientes de envío
  if (appState.pendingSos.length > 0) {
    const remainingSos = [];
    let sentSos = 0;

    for (const item of appState.pendingSos) {
      try {
        await apiRequest('/sos', {
          method: 'POST',
          body: JSON.stringify({
            touristId: item.touristId,
            tourId: item.tourId,
            lat: item.lat,
            lng: item.lng,
            accuracy: item.accuracy,
            capturedAt: item.capturedAt,
            message: item.message,
            offlineCaptured: true
          })
        });
        sentSos++;
      } catch (err) {
        if (err.status === 409 || err.status === 404) {
          if (!silent) showBanner(`SOS pendiente no enviado: ${err.message}`);
        } else {
          remainingSos.push(item);
        }
      }
    }

    appState.pendingSos = remainingSos;
    saveJsonArray(STORAGE_KEYS.pendingSos, remainingSos);
    if (sentSos > 0 && !silent) {
      showBanner(`${sentSos} solicitud(es) SOS pendiente(s) transmitida(s) al servidor.`);
    }
  }

  updateNetworkUI();
}

// ============================================================
// Captura GPS autorizada (solo con consentimiento y tour activo)
// ============================================================
function stopGeoWatch() {
  if (appState.geoWatchId !== null && 'geolocation' in navigator) {
    navigator.geolocation.clearWatch(appState.geoWatchId);
    appState.geoWatchId = null;
  }
}

function syncGeoWatchFromState() {
  const data = appState.serverState;
  const bgEl = document.getElementById('t-bg-tracking-status');
  if (
    appState.role !== 'tourist' ||
    !data ||
    data.role !== 'tourist' ||
    !data.tourist.consentAuthorized ||
    data.tour.status === 'finalizado'
  ) {
    stopGeoWatch();
    if (bgEl) {
      bgEl.textContent = data?.tour?.status === 'finalizado'
        ? 'Seguimiento continuo / segundo plano: detenido (tour finalizado).'
        : 'Seguimiento continuo / segundo plano: en espera de autorización.';
    }
    return;
  }

  if (bgEl) {
    bgEl.textContent = 'Seguimiento continuo / segundo plano: activo (actualización automática y reanudación al volver).';
  }

  if (appState.geoWatchId === null && 'geolocation' in navigator) {
    appState.geoWatchId = navigator.geolocation.watchPosition(
      (pos) => {
        // Verificar nuevamente consentimiento y estado antes de capturar
        const cur = appState.serverState;
        if (!cur || cur.role !== 'tourist' || !cur.tourist.consentAuthorized || cur.tour.status === 'finalizado') {
          stopGeoWatch();
          return;
        }
        recordTouristPoint(
          pos.coords.latitude,
          pos.coords.longitude,
          Math.round(pos.coords.accuracy || 10)
        );
      },
      () => {
        // Sin permisos de hardware o entorno escritorio: el usuario puede registrar punto manual de prueba
      },
      { enableHighAccuracy: true, maximumAge: 5000, timeout: 10000 }
    );
  }
}

async function recordTouristPoint(lat, lng, accuracy = 8, isSimulated = false, message = null) {
  const data = appState.serverState;
  if (!data || data.role !== 'tourist' || !data.tourist.consentAuthorized || data.tour.status === 'finalizado') {
    showBanner('No autorizado o tour finalizado: no se capturan coordenadas.');
    return;
  }

  const capturedAt = new Date().toISOString();
  appState.lastCapturedLoc = { lat, lng, accuracy, capturedAt, isSimulated, ...(message ? { message } : {}) };
  renderTouristTelemetry();

  const pointRecord = {
    touristId: data.tourist.id,
    lat,
    lng,
    accuracy,
    capturedAt,
    ...(message ? { message } : {})
  };

  if (!isEffectivelyOnline()) {
    appState.pendingPoints.push(pointRecord);
    saveJsonArray(STORAGE_KEYS.pendingPoints, appState.pendingPoints);
    updateNetworkUI();
    showBanner('Sin conexión: coordenada guardada en búfer local (pendiente de envío).');
    return;
  }

  try {
    const res = await apiRequest('/tourist/location', {
      method: 'POST',
      body: JSON.stringify(pointRecord)
    });
    appState.lastConfirmedReceivedAt = res.receivedAt;
    localStorage.setItem(STORAGE_KEYS.lastReceived, res.receivedAt);
    await refreshState(true);
  } catch (err) {
    if (err.status === 403) {
      showBanner(`Aviso: ${err.message}`);
      await refreshState(true);
    } else {
      appState.pendingPoints.push(pointRecord);
      saveJsonArray(STORAGE_KEYS.pendingPoints, appState.pendingPoints);
      updateNetworkUI();
    }
  }
}

function captureReferencePointManual() {
  const data = appState.serverState;
  if (!data || data.role !== 'tourist' || !data.tourist.consentAuthorized || data.tour.status === 'finalizado') {
    return;
  }

  if ('geolocation' in navigator) {
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        recordTouristPoint(pos.coords.latitude, pos.coords.longitude, Math.round(pos.coords.accuracy || 10));
      },
      () => {
        const refPoint =
          (data.points || DEFAULT_POINTS).find((p) => p.id === data.tour.currentPointId) ||
          (data.points || DEFAULT_POINTS)[3];
        const jitterLat = (Math.random() - 0.5) * 0.0005;
        const jitterLng = (Math.random() - 0.5) * 0.0005;
        showBanner('GPS no disponible: se registró punto de referencia simulado (solo prueba).');
        recordTouristPoint(
          Number((refPoint.lat + jitterLat).toFixed(6)),
          Number((refPoint.lng + jitterLng).toFixed(6)),
          9,
          true
        );
      },
      { enableHighAccuracy: true, timeout: 3500 }
    );
  } else {
    const refPoint =
      (data.points || DEFAULT_POINTS).find((p) => p.id === data.tour.currentPointId) ||
      (data.points || DEFAULT_POINTS)[3];
    showBanner('Navegador sin geolocalización: se registró punto de referencia simulado (solo prueba).');
    recordTouristPoint(refPoint.lat, refPoint.lng, 10, true);
  }
}

// ============================================================
// Carga y Renderizado por Rol
// ============================================================
async function refreshState(silent = false) {
  if (!isEffectivelyOnline()) {
    updateNetworkUI();
    renderOfflineFallback();
    return;
  }

  try {
    await flushPendingQueues(true);
    const params = new URLSearchParams({ role: appState.role });
    if (appState.role === 'tourist') {
      params.set('touristId', appState.touristId);
    } else if (appState.role === 'technician') {
      params.set('tourId', appState.techTourId);
    } else if (appState.role === 'reservas') {
      params.set('tourId', appState.resTourId);
    }

    const data = await apiRequest(`/state?${params.toString()}`);
    appState.serverReachable = true;
    appState.serverState = data;
    if (data.serverTime) {
      appState.serverClockOffsetMs = Date.parse(data.serverTime) - Date.now();
    }
    refreshMetrics();

    renderActiveRole();
    syncGeoWatchFromState();
  } catch (err) {
    if (err.message !== 'SIN_CONEXION' && (!err.status || err.status >= 500)) {
      appState.serverReachable = false;
    }
    if (!silent && err.message !== 'SIN_CONEXION') {
      showBanner(`No se pudo actualizar estado: ${err.message}`);
    }
    renderOfflineFallback();
  } finally {
    updateNetworkUI();
  }
}

function renderOfflineFallback() {
  if (appState.role === 'tourist') {
    renderTouristTelemetry();
    renderTouristSosStatus();
  }
}

function renderActiveRole() {
  if (!appState.serverState) return;
  if (appState.role === 'tourist' && appState.serverState.role === 'tourist') {
    renderTouristView(appState.serverState);
  } else if (appState.role === 'technician' && appState.serverState.role === 'technician') {
    renderTechnicianView(appState.serverState);
  } else if (appState.role === 'reservas' && appState.serverState.role === 'reservas') {
    renderReservasView(appState.serverState);
  }
}

// --- ROL 1: TURISTA ---
function renderTouristTelemetry() {
  const data = appState.serverState;
  const gpsBadge = document.getElementById('gps-accuracy');
  const precEl = document.getElementById('t-precision');
  const capEl = document.getElementById('t-captured-at');
  const recEl = document.getElementById('t-received-at');

  const isAuthorized = data?.role === 'tourist' && data.tourist.consentAuthorized;
  const isFinished = data?.role === 'tourist' && data.tour.status === 'finalizado';

  if (isFinished) {
    if (gpsBadge) gpsBadge.textContent = 'Tour finalizado';
    if (precEl) precEl.textContent = '—';
    if (capEl) capEl.textContent = 'Detenido';
    if (recEl) recEl.textContent = formatTime(appState.lastConfirmedReceivedAt);
    return;
  }

  if (!isAuthorized) {
    if (gpsBadge) gpsBadge.textContent = 'Sin permiso';
    if (precEl) precEl.textContent = '—';
    if (capEl) capEl.textContent = 'Sin autorización';
    if (recEl) recEl.textContent = '—';
    return;
  }

  const serverLoc = data?.tourist?.lastLocation;
  const displayLoc = appState.lastCapturedLoc || serverLoc;
  const receivedAt = serverLoc?.receivedAt || appState.lastConfirmedReceivedAt;

  if (gpsBadge) gpsBadge.textContent = displayLoc ? `±${displayLoc.accuracy}m` : 'Autorizado';
  if (precEl) {
    precEl.textContent = displayLoc
      ? `±${displayLoc.accuracy} m${displayLoc.isSimulated ? ' (ref.)' : ''}`
      : 'Esperando punto';
  }
  if (capEl) capEl.textContent = displayLoc ? formatTime(displayLoc.capturedAt) : '—';
  if (recEl) recEl.textContent = receivedAt ? formatTime(receivedAt) : 'Sin confirmar';
}

function renderTouristSosStatus() {
  const stepPending = document.getElementById('sos-step-pending');
  const stepReceived = document.getElementById('sos-step-received');
  const stepAttended = document.getElementById('sos-step-attended');
  const detailEl = document.getElementById('t-sos-status-detail');

  [stepPending, stepReceived, stepAttended].forEach((el) => {
    if (el) el.className = 'sos-step';
  });

  const pendingLocal = appState.pendingSos.find((s) => s.touristId === appState.touristId);
  if (pendingLocal) {
    if (stepPending) stepPending.classList.add('is-pending');
    if (detailEl) {
      detailEl.innerHTML =
        `<strong>Estado: Pendiente de envío</strong> (capturada ${escapeHtml(formatTime(pendingLocal.capturedAt))}). ` +
        `Sin confirmación del servidor: utilice llamada, WhatsApp o aviso presencial.`;
    }
    return;
  }

  const alerts = appState.serverState?.role === 'tourist' ? appState.serverState.sosAlerts || [] : [];
  const latest = alerts[0];
  if (!latest) {
    if (detailEl) detailEl.textContent = 'No hay solicitudes SOS activas en este turno.';
    return;
  }

  if (latest.status === 'atendida') {
    if (stepAttended) stepAttended.classList.add('is-attended');
    if (detailEl) {
      detailEl.innerHTML =
        `<strong>Estado: Atendida</strong> (${escapeHtml(latest.id)}). Atendida por ${escapeHtml(latest.attendedBy || 'Técnico')} a las ${escapeHtml(formatTime(latest.attendedAt))}.`;
    }
  } else {
    if (stepReceived) stepReceived.classList.add('is-received');
    if (detailEl) {
      detailEl.innerHTML =
        `<strong>Estado: Enviada / Recibida</strong> (${escapeHtml(latest.id)}). Confirmada por el servidor a las ${escapeHtml(formatTime(latest.receivedAt))}.`;
    }
  }
}

function renderTouristView(data) {
  populateRegistrationTours(data.availableTours);
  const select = document.getElementById('t-tourist-select');
  if (select && Array.isArray(data.selectableTourists)) {
    const prev = select.value;
    select.innerHTML = data.selectableTourists
      .map((t) => `<option value="${escapeHtml(t.id)}">${escapeHtml(t.name)} (${escapeHtml(t.id)})${t.isLead ? ' (Titular)' : ''}</option>`)
      .join('');
    select.value = data.tourist.id || prev;
  }

  document.getElementById('t-tour-name').textContent = `${data.tour.tourName} (${data.tour.groupLabel})`;
  document.getElementById('t-technician-name').textContent = `${data.tour.groupLabel} · ${data.tour.technicianName}`;
  document.getElementById('t-current-point').textContent = data.tour.currentPointName;

  const setText = (id, value) => {
    const el = document.getElementById(id);
    if (el) el.textContent = value;
  };
  const t = data.tourist || {};
  setText('t-reservation', t.reservationId ? `${t.reservationId}${t.isLead ? ' (Titular)' : ''}` : 'Sin reserva');
  setText('t-passport', t.passportNumber || '—');
  setText('t-tour-type', t.tourType || data.tour.tourName || '—');
  setText('t-schedule', t.schedule || '—');
  setText('t-shift', t.shift === 'M' ? 'Mañana (M)' : t.shift === 'T' ? 'Tarde (T)' : '—');
  setText('t-hotel', t.hotel || '—');
  setText('t-meeting-point', t.meetingPoint || '—');

  const isFinished = data.tour.status === 'finalizado';
  const statusBadge = document.getElementById('t-tour-status-badge');
  statusBadge.textContent = isFinished ? 'Finalizado' : 'Activo';
  statusBadge.className = `status-pill ${isFinished ? 'status-finished' : 'status-active'}`;

  const consentBadge = document.getElementById('t-consent-badge');
  const consentBtn = document.getElementById('btn-consent-toggle');
  const captureBtn = document.getElementById('btn-capture-now');
  const sendTestPtBtn = document.getElementById('btn-send-test-point');
  const sosBtn = document.getElementById('btn-open-sos');

  const testPtSelect = document.getElementById('t-test-point-select');
  if (testPtSelect) {
    const prevPt = testPtSelect.value;
    const pickup = data.pickupPoint || DEFAULT_PICKUP_POINT;
    const allRefPoints = [pickup, ...(data.points || DEFAULT_POINTS)];
    testPtSelect.innerHTML = allRefPoints
      .map((p) => `<option value="${escapeHtml(p.id)}">${p.order === 0 ? 'Recojo' : p.order}. ${escapeHtml(p.name)}</option>`)
      .join('');
    if (prevPt && allRefPoints.some((p) => p.id === prevPt)) {
      testPtSelect.value = prevPt;
    }
  }

  const lastMsgEl = document.getElementById('t-last-message-preview');
  if (lastMsgEl) {
    lastMsgEl.textContent = data.tourist.lastMessage
      ? `Último mensaje enviado (${formatTime(data.tourist.lastMessageAt)}): "${data.tourist.lastMessage}"`
      : 'Último mensaje enviado: Ninguno';
  }

  if (isFinished) {
    consentBadge.textContent = 'Detenido (tour finalizado)';
    consentBadge.className = 'status-pill status-finished';
    consentBtn.textContent = 'Seguimiento cerrado';
    consentBtn.className = 'btn btn-outline';
    consentBtn.disabled = true;
    captureBtn.disabled = true;
    if (sendTestPtBtn) sendTestPtBtn.disabled = true;
    sosBtn.disabled = true;
  } else if (data.tourist.consentAuthorized) {
    consentBadge.textContent = 'Autorizado';
    consentBadge.className = 'status-pill status-active';
    consentBtn.textContent = 'Revocar / Detener';
    consentBtn.className = 'btn btn-danger';
    consentBtn.disabled = false;
    captureBtn.disabled = false;
    if (sendTestPtBtn) sendTestPtBtn.disabled = false;
    sosBtn.disabled = false;
  } else {
    consentBadge.textContent = 'No autorizado';
    consentBadge.className = 'status-pill status-muted';
    consentBtn.textContent = 'Autorizar ubicación';
    consentBtn.className = 'btn btn-safe';
    consentBtn.disabled = false;
    captureBtn.disabled = true;
    if (sendTestPtBtn) sendTestPtBtn.disabled = true;
    sosBtn.disabled = false;
  }

  renderTouristTelemetry();
  renderTouristSosStatus();

  const map = ensureMap('tourist', 'tourist-map');
  const dyn = appState.mapLayers.touristDynamic;
  if (map && dyn) {
    dyn.clearLayers();
    const loc = !isFinished && data.tourist.consentAuthorized
      ? (appState.lastCapturedLoc || data.tourist.lastLocation)
      : null;
    if (loc && Number.isFinite(loc.lat) && Number.isFinite(loc.lng)) {
      createTouristMapMarker(
        loc.lat,
        loc.lng,
        '#1E7E6C',
        `<strong>Tu posición autorizada</strong><br>Precisión: ±${loc.accuracy}m`
      ).addTo(dyn);
    }
  }
}

// --- ROL 2: TÉCNICO ACOMPAÑANTE ---
function renderTechnicianView(data) {
  renderTouristMessages('tech-messages-list', data.messages || [], { mapRole: 'technician', coordinatesRestricted: false });
  renderSosAlerts('tech-sos-list', data.sosAlerts || [], { mapRole: 'technician', canFocus: true });
  const groupSelect = document.getElementById('tech-group-select');
  if (groupSelect && Array.isArray(data.availableTours)) {
    groupSelect.innerHTML = data.availableTours
      .map((t) => `<option value="${escapeHtml(t.id)}">${escapeHtml(t.groupLabel)} — ${escapeHtml(t.tourName || t.name || 'City Tour')} (${t.status === 'finalizado' ? 'Finalizado' : 'Activo'})</option>`)
      .join('');
    groupSelect.value = data.tour.id;
  }

  const isFinished = data.tour.status === 'finalizado';
  const badge = document.getElementById('tech-tour-status-badge');
  badge.textContent = isFinished ? 'Finalizado' : 'Activo';
  badge.className = `status-pill ${isFinished ? 'status-finished' : 'status-active'}`;

  document.getElementById('tech-staff-info').textContent = `${data.tour.technicianName} / Guía: ${data.tour.guideName}`;
  document.getElementById('tech-current-point').textContent = data.tour.currentPointName;

  // Mapa Leaflet del grupo
  const map = ensureMap('technician', 'technician-map');
  const dyn = appState.mapLayers.technicianDynamic;
  if (map && dyn) {
    dyn.clearLayers();
    if (!isFinished) {
      data.tourists.forEach((t) => {
        if (!t.consentAuthorized || !t.lastLocation) return;
        const stale = (computeElapsedSeconds(t.lastLocation.capturedAt) ?? t.lastLocation.ageSeconds ?? 0) > STALE_SECONDS;
        const color = stale ? '#B4690E' : '#1E7E6C';
        createTouristMapMarker(
          t.lastLocation.lat,
          t.lastLocation.lng,
          color,
          `<strong>${escapeHtml(t.name)}</strong><br>` +
          `Captura: ${escapeHtml(formatTime(t.lastLocation.capturedAt))}<br>` +
          `Recepción: ${escapeHtml(formatTime(t.lastLocation.receivedAt))}<br>` +
          `Precisión: ±${t.lastLocation.accuracy}m` +
          (stale ? '<br><strong>Ubicación antigua (&gt;2 min)</strong>' : '')
        ).addTo(dyn);
      });
    }
  }

  // Lista de turistas con regla de frescura
  const listEl = document.getElementById('tech-tourists-list');
  listEl.innerHTML = data.tourists
    .map((t) => {
      if (isFinished) {
        return `
          <div class="item-card">
            <div class="item-card-top">
              <strong>${escapeHtml(t.name)}</strong>
              <span class="status-pill status-finished">Tour finalizado</span>
            </div>
            <p class="muted-small">Seguimiento detenido al cierre del tour. Coordenadas cerradas.</p>
          </div>`;
      }
      if (!t.consentAuthorized) {
        return `
          <div class="item-card">
            <div class="item-card-top">
              <strong>${escapeHtml(t.name)}</strong>
              <span class="status-pill status-muted">Sin autorización</span>
            </div>
            <p class="muted-small">El turista no autorizó compartir ubicación (coordenadas protegidas).</p>
          </div>`;
      }
      const loc = t.lastLocation;
      if (!loc) {
        return `
          <div class="item-card">
            <div class="item-card-top">
              <strong>${escapeHtml(t.name)}</strong>
              <span class="status-pill status-active">Autorizado</span>
            </div>
            <p class="muted-small">Autorizado, sin punto recibido todavía.</p>
          </div>`;
      }

      const ageSec = computeElapsedSeconds(loc.capturedAt) ?? loc.ageSeconds ?? 0;
      const isStale = ageSec > STALE_SECONDS;

      return `
        <div class="item-card ${isStale ? 'is-stale' : ''}" data-live-age-iso="${escapeHtml(loc.capturedAt)}">
          <div class="item-card-top">
            <strong>${escapeHtml(t.name)}</strong>
            <span class="status-pill ${isStale ? 'status-warning' : 'status-active'}">${isStale ? 'Referencia (>2 min)' : 'Reciente'}</span>
          </div>
          <div class="meta-lines">
            <span>Coordenadas: ${loc.lat.toFixed(5)}, ${loc.lng.toFixed(5)} · Precisión: <strong>±${loc.accuracy} m</strong></span>
            <span>Hora de captura: <strong>${escapeHtml(formatTime(loc.capturedAt))}</strong></span>
            <span>Hora de recepción: <strong>${escapeHtml(formatTime(loc.receivedAt))}</strong></span>
            <span>Antigüedad: <strong class="live-age-val">${escapeHtml(formatAgeSeconds(ageSec))}</strong></span>
          </div>
          ${t.lastMessage ? `<div class="tourist-msg-badge"><strong>Mensaje del pasajero (${escapeHtml(formatTime(t.lastMessageAt))}):</strong> ${escapeHtml(t.lastMessage)}</div>` : ''}
          ${isStale ? `<div class="stale-warning-badge">Ubicación antigua — usar solo como referencia, no como posición actual</div>` : ''}
        </div>`;
    })
    .join('');

  // Selector e incidencias de separación (Procedimiento D)
  const incSelect = document.getElementById('tech-incident-tourist');
  if (incSelect) {
    const prev = incSelect.value;
    incSelect.innerHTML = data.tourists
      .map((t) => `<option value="${escapeHtml(t.id)}">${escapeHtml(t.name)}</option>`)
      .join('');
    if (prev && data.tourists.some((t) => t.id === prev)) {
      incSelect.value = prev;
    }
  }

  const incListEl = document.getElementById('tech-incidents-list');
  if (!data.incidents.length) {
    incListEl.innerHTML = `<p class="muted-small">No hay incidencias de separación registradas en este grupo.</p>`;
  } else {
    incListEl.innerHTML = data.incidents
      .map((inc) => {
        const closed = inc.status === 'reincorporado';
        const statusLabel =
          inc.status === 'reincorporado'
            ? 'Reincorporado'
            : inc.status === 'escalada_reservas'
              ? 'Escalada a Reservas'
              : 'Abierta';
        const pillClass =
          inc.status === 'reincorporado'
            ? 'status-active'
            : inc.status === 'escalada_reservas'
              ? 'status-danger'
              : 'status-warning';

        const stepsHtml = (inc.steps || [])
          .map((s) => `<li><strong>${escapeHtml(formatTime(s.at))}</strong> — ${escapeHtml(s.label)}${s.note ? ` (${escapeHtml(s.note)})` : ''}</li>`)
          .join('');

        return `
          <div class="item-card">
            <div class="item-card-top">
              <strong>${escapeHtml(inc.touristName)} · ${escapeHtml(inc.id)}</strong>
              <span class="status-pill ${pillClass}">${statusLabel}</span>
            </div>
            <p class="muted-small">Guía permanece con el grupo: ${inc.guideWithGroup ? 'Sí' : 'No'}</p>
            <ul class="step-history">${stepsHtml}</ul>
            ${
              closed
                ? ''
                : `<div class="step-buttons-row">
                    <button type="button" class="btn-xs" data-inc-id="${escapeHtml(inc.id)}" data-inc-step="contacto_intentado">1. Llamada / WhatsApp</button>
                    <button type="button" class="btn-xs" data-inc-id="${escapeHtml(inc.id)}" data-inc-step="busqueda_presencial">2. Búsqueda presencial</button>
                    <button type="button" class="btn-xs" data-inc-id="${escapeHtml(inc.id)}" data-inc-step="escalada_reservas">3. Escalar a Reservas</button>
                    <button type="button" class="btn-xs" style="background:#D1FAE5;border-color:#10B981;color:#065F46;" data-inc-id="${escapeHtml(inc.id)}" data-inc-step="reincorporado">4. Marcar reincorporación</button>
                  </div>`
            }
          </div>`;
      })
      .join('');
  }
  renderAuthAuditLogs('tech-auth-logs-list', data.authLogs || []);
}

function renderAuthAuditLogs(containerId, logs) {
  const el = document.getElementById(containerId);
  if (!el) return;
  if (!Array.isArray(logs) || logs.length === 0) {
    el.innerHTML = `<p class="muted-small">No hay inicios de sesión registrados todavía.</p>`;
    return;
  }
  el.innerHTML = logs
    .map((log) => {
      const actionLabel =
        log.action === 'login_success'
          ? 'Inicio de sesión'
          : log.action === 'logout'
            ? 'Cierre de sesión'
            : 'Intento fallido';
      const pillCls =
        log.action === 'login_success'
          ? 'status-active'
          : log.action === 'logout'
            ? 'status-muted'
            : 'status-danger';
      return `
        <div class="auth-log-row">
          <div>
            <strong>${escapeHtml(log.username)}</strong> (${escapeHtml(log.role)}) · ${escapeHtml(actionLabel)}
          </div>
          <span class="status-pill ${pillCls} tabular-nums">${escapeHtml(formatTime(log.createdAt))}</span>
        </div>`;
    })
    .join('');
}

// --- ROL 3: ÁREA DE RESERVAS ---
function renderReservasView(data) {
  renderTouristMessages('res-tourist-messages-list', data.messages || [], { mapRole: 'reservas', coordinatesRestricted: !data.locationsAccessible });
  renderSosAlerts('res-sos-list', data.sosAlerts || [], { mapRole: 'reservas', canFocus: Boolean(data.locationsAccessible) });
  const select = document.getElementById('res-tour-select');
  if (select && Array.isArray(data.availableTours)) {
    select.innerHTML = data.availableTours
      .map((t) => `<option value="${escapeHtml(t.id)}">${escapeHtml(t.name)} (${t.status === 'finalizado' ? 'Finalizado' : 'Activo'})</option>`)
      .join('');
    select.value = data.tour.id;
  }

  const isFinished = data.tour.status === 'finalizado';
  const badge = document.getElementById('res-tour-status-badge');
  badge.textContent = isFinished ? 'Finalizado' : 'Activo';
  badge.className = `status-pill ${isFinished ? 'status-finished' : 'status-active'}`;

  document.getElementById('res-tour-times').textContent =
    `Inicio: ${formatTime(data.tour.startedAt)} · Cierre: ${formatTime(data.tour.finishedAt)} · Punto actual: ${data.tour.currentPointName}`;

  document.getElementById('btn-res-finish').disabled = isFinished;

  // Tabla de 8 complejos oficiales
  const tbody = document.getElementById('res-schedule-tbody');
  const checkpoints = data.tour.checkpoints || {};
  tbody.innerHTML = (data.points || DEFAULT_POINTS)
    .map((pt) => {
      const cp = checkpoints[pt.id] || {};
      return `
        <tr>
          <td><strong>${pt.order}</strong></td>
          <td><strong>${escapeHtml(pt.name)}</strong></td>
          <td>${escapeHtml(formatTime(cp.arrivalAt))}</td>
          <td>${escapeHtml(formatTime(cp.departureAt))}</td>
          <td>
            <div class="sched-actions-group">
              <button type="button" class="btn-xs" data-sched-point="${escapeHtml(pt.id)}" data-sched-action="arrival" ${isFinished ? 'disabled' : ''}>Llegada</button>
              <button type="button" class="btn-xs" data-sched-point="${escapeHtml(pt.id)}" data-sched-action="departure" ${isFinished ? 'disabled' : ''}>Salida</button>
            </div>
          </td>
        </tr>`;
    })
    .join('');

  // Resumen de incidencias y selector para acceso excepcional
  const incSummary = document.getElementById('res-incidents-summary');
  const incSelect = document.getElementById('res-incident-select');
  if (!data.incidents.length) {
    incSummary.innerHTML = `<p class="muted-small">No hay incidencias reportadas en este tour.</p>`;
  } else {
    incSummary.innerHTML = data.incidents
      .map(
        (inc) => `
          <div class="item-card">
            <div class="item-card-top">
              <strong>${escapeHtml(inc.id)} · ${escapeHtml(inc.touristName)}</strong>
              <span class="status-pill ${inc.status === 'escalada_reservas' ? 'status-danger' : inc.status === 'reincorporado' ? 'status-active' : 'status-warning'}">${escapeHtml(inc.status)}</span>
            </div>
            <p class="muted-small">Último paso: ${escapeHtml(inc.steps?.[inc.steps.length - 1]?.label || '—')}</p>
          </div>`
      )
      .join('');
  }

  if (incSelect) {
    const prev = incSelect.value;
    incSelect.innerHTML =
      `<option value="">— Vincular incidencia (opcional) —</option>` +
      data.incidents
        .filter((i) => i.status !== 'reincorporado')
        .map((i) => `<option value="${escapeHtml(i.id)}">${escapeHtml(i.id)} — ${escapeHtml(i.touristName)} (${escapeHtml(i.status)})</option>`)
        .join('');
    incSelect.value = prev;
  }

  renderAuthAuditLogs('res-auth-logs-list', data.authLogs || []);

  // Control estricto de Acceso Excepcional
  const accessBadge = document.getElementById('res-access-badge');
  const guardBox = document.getElementById('res-privacy-guard');
  const activePanel = document.getElementById('res-exceptional-panel');

  if (data.locationsAccessible && data.tour.exceptionalAccess?.active && !isFinished) {
    accessBadge.textContent = 'Excepcional activo';
    accessBadge.className = 'status-pill status-warning';
    guardBox.classList.add('hidden');
    activePanel.classList.remove('hidden');

    document.getElementById('res-exceptional-meta').textContent =
      `Motivo: ${data.tour.exceptionalAccess.reason} · Habilitado: ${formatTime(data.tour.exceptionalAccess.enabledAt)}`;

    const map = ensureMap('reservas', 'reservas-map');
    const dyn = appState.mapLayers.reservasDynamic;
    if (map && dyn) {
      dyn.clearLayers();
      data.tourists.forEach((t) => {
        if (!t.consentAuthorized || !t.lastLocation) return;
        const ageSec = computeElapsedSeconds(t.lastLocation.capturedAt) ?? t.lastLocation.ageSeconds ?? 0;
        const stale = ageSec > STALE_SECONDS;
        createTouristMapMarker(
          t.lastLocation.lat,
          t.lastLocation.lng,
          stale ? '#B4690E' : '#1E7E6C',
          `<strong>${escapeHtml(t.name)}</strong><br>Captura: ${escapeHtml(formatTime(t.lastLocation.capturedAt))}`
        ).addTo(dyn);
      });
    }

    const locList = document.getElementById('res-locations-list');
    locList.innerHTML = data.tourists
      .map((t) => {
        if (!t.consentAuthorized || !t.lastLocation) {
          return `<div class="item-card"><strong>${escapeHtml(t.name)}</strong><p class="muted-small">Sin ubicación autorizada o sin punto registrado.</p></div>`;
        }
        const ageSec = computeElapsedSeconds(t.lastLocation.capturedAt) ?? t.lastLocation.ageSeconds ?? 0;
        const stale = ageSec > STALE_SECONDS;
        return `
          <div class="item-card ${stale ? 'is-stale' : ''}" data-live-age-iso="${escapeHtml(t.lastLocation.capturedAt)}">
            <div class="item-card-top">
              <strong>${escapeHtml(t.name)}</strong>
              <span class="status-pill ${stale ? 'status-warning' : 'status-active'}">${stale ? 'Antigua (>2 min)' : 'Reciente'}</span>
            </div>
            <div class="meta-lines">
              <span>Coordenadas: ${t.lastLocation.lat.toFixed(5)}, ${t.lastLocation.lng.toFixed(5)} (±${t.lastLocation.accuracy} m)</span>
              <span>Captura: <strong>${escapeHtml(formatTime(t.lastLocation.capturedAt))}</strong> · Recepción: <strong>${escapeHtml(formatTime(t.lastLocation.receivedAt))}</strong></span>
              <span>Antigüedad: <strong class="live-age-val">${escapeHtml(formatAgeSeconds(ageSec))}</strong></span>
            </div>
            ${t.lastMessage ? `<div class="tourist-msg-badge"><strong>Mensaje (${escapeHtml(formatTime(t.lastMessageAt))}):</strong> ${escapeHtml(t.lastMessage)}</div>` : ''}
            ${stale ? `<div class="stale-warning-badge">Ubicación antigua — usar solo como referencia, no como posición actual</div>` : ''}
          </div>`;
      })
      .join('');
  } else {
    accessBadge.textContent = isFinished ? 'Cerrado (tour fin)' : 'Restringido';
    accessBadge.className = 'status-pill status-muted';
    guardBox.classList.remove('hidden');
    activePanel.classList.add('hidden');
    document.getElementById('btn-enable-exceptional').disabled = isFinished;
    destroyMap('reservas');
  }

  renderRegistrosView(data);
}

function updateRegTouristLabels() {
  const list = document.getElementById('reg-tourists-list');
  if (!list) return;
  const rows = list.querySelectorAll('.reg-tourist-row');
  rows.forEach((row, index) => {
    const label = row.querySelector('.reg-tourist-index');
    if (label) {
      label.textContent = index === 0 ? 'Titular' : `Turista ${index + 1}`;
    }
    const removeBtn = row.querySelector('[data-remove-reg-tourist]');
    if (removeBtn) {
      removeBtn.disabled = rows.length <= 1;
    }
  });
}

function addRegTouristRow(data = {}) {
  const list = document.getElementById('reg-tourists-list');
  if (!list) return;
  const currentRows = list.querySelectorAll('.reg-tourist-row').length;
  if (currentRows >= 20) {
    showBanner('Máximo 20 turistas por reserva.');
    return;
  }

  const row = document.createElement('div');
  row.className = 'reg-tourist-row';
  row.innerHTML = `
    <span class="reg-tourist-index">Titular</span>
    <input type="text" class="form-input reg-t-name" placeholder="Nombre completo" maxlength="120" value="${escapeHtml(data.name || '')}">
    <input type="text" class="form-input reg-t-passport" placeholder="Nro. pasaporte" maxlength="40" value="${escapeHtml(data.passportNumber || '')}">
    <input type="text" class="form-input reg-t-phone" placeholder="Teléfono (opcional)" maxlength="40" value="${escapeHtml(data.phone || '')}">
    <button type="button" class="btn-xs" data-remove-reg-tourist>Quitar</button>
  `;
  list.appendChild(row);
  updateRegTouristLabels();
}

function resetRegistrationForm() {
  const tourTypeEl = document.getElementById('reg-tour-type');
  const scheduleEl = document.getElementById('reg-schedule');
  const shiftEl = document.getElementById('reg-shift');
  const hotelEl = document.getElementById('reg-hotel');
  const meetingEl = document.getElementById('reg-meeting-point');
  const notesEl = document.getElementById('reg-notes');
  const list = document.getElementById('reg-tourists-list');

  if (tourTypeEl) tourTypeEl.value = '';
  if (scheduleEl) scheduleEl.value = '';
  if (shiftEl) shiftEl.value = 'M';
  if (hotelEl) hotelEl.value = '';
  if (meetingEl) meetingEl.value = '';
  if (notesEl) notesEl.value = '';
  if (list) {
    list.innerHTML = '';
    addRegTouristRow();
  }
}

async function saveRegistration() {
  const tourId = document.getElementById('reg-tour-select')?.value || '';
  const tourType = (document.getElementById('reg-tour-type')?.value || '').trim();
  const schedule = (document.getElementById('reg-schedule')?.value || '').trim();
  const shift = document.getElementById('reg-shift')?.value || '';
  const hotel = (document.getElementById('reg-hotel')?.value || '').trim();
  const meetingPoint = (document.getElementById('reg-meeting-point')?.value || '').trim();
  const notes = (document.getElementById('reg-notes')?.value || '').trim();

  if (!tourId) {
    showBanner('Seleccione un grupo operativo.');
    return;
  }
  if (!tourType || tourType.length > 120) {
    showBanner('Ingrese un tipo de tour válido (máximo 120 caracteres).');
    return;
  }
  if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(schedule)) {
    showBanner('Ingrese un horario válido en formato HH:mm.');
    return;
  }
  if (shift !== 'M' && shift !== 'T') {
    showBanner('Seleccione un turno válido (M o T).');
    return;
  }
  if (!hotel || hotel.length > 160) {
    showBanner('Ingrese el hotel o alojamiento (máximo 160 caracteres).');
    return;
  }
  if (!meetingPoint || meetingPoint.length > 160) {
    showBanner('Ingrese un punto de encuentro (m?ximo 160 caracteres).');
    return;
  }

  if (notes.length > 500) {
    showBanner('Las observaciones no deben superar 500 caracteres.');
    return;
  }

  const rows = Array.from(document.querySelectorAll('#reg-tourists-list .reg-tourist-row'));
  if (!rows.length) {
    showBanner('Agregue al menos un turista a la reserva.');
    return;
  }

  const tourists = [];
  const seenPassports = new Set();
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const name = (row.querySelector('.reg-t-name')?.value || '').trim();
    const passportNumber = (row.querySelector('.reg-t-passport')?.value || '').trim();
    const phone = (row.querySelector('.reg-t-phone')?.value || '').trim();

    if (!name || name.length > 120) {
      showBanner(`Complete el nombre del ${i === 0 ? 'titular' : `turista ${i + 1}`}.`);
      return;
    }
    if (!passportNumber || passportNumber.length > 40) {
      showBanner(`Complete el pasaporte del ${i === 0 ? 'titular' : `turista ${i + 1}`}.`);
      return;
    }
    if (phone.length > 40) {
      showBanner(`Teléfono inválido para ${name}.`);
      return;
    }
    const key = passportNumber.toUpperCase();
    if (seenPassports.has(key)) {
      showBanner(`Pasaporte duplicado en la reserva: ${passportNumber}.`);
      return;
    }
    seenPassports.add(key);
    tourists.push({ name, passportNumber, ...(phone ? { phone } : {}) });
  }

  try {
    const operatorAuth = getOperatorAuth();
    const endpoint = operatorAuth?.token ? '/reservas/registros' : '/public/reservas/registros';
    const res = await apiRequest(endpoint, {
      method: 'POST',
      body: JSON.stringify({
        tourId,
        tourType,
        schedule,
        shift,
        hotel,
        meetingPoint,
        ...(notes ? { notes } : {}),
        tourists
      })
    });
    showBanner(`Reserva ${res.reservation.id} guardada con ${res.tourists.length} turista(s).`);
    resetRegistrationForm();
    setRegistrationPanelOpen(false);
    await refreshState(true);
  } catch (err) {
    showBanner(err.message);
  }
}

function renderRegistrosView(data) {
  populateRegistrationTours(data.availableTours, data.tour?.id);

  const reservations = Array.isArray(data.reservations) ? data.reservations : [];
  const tourists = Array.isArray(data.tourists) ? data.tourists : [];
  const incidents = Array.isArray(data.incidents) ? data.incidents : [];

  const countResEl = document.getElementById('reg-count-reservations');
  const countTouEl = document.getElementById('reg-count-tourists');
  const countIncEl = document.getElementById('reg-count-incidents');
  if (countResEl) countResEl.textContent = String(reservations.length);
  if (countTouEl) countTouEl.textContent = String(tourists.length);
  if (countIncEl) countIncEl.textContent = String(incidents.length);

  const resTbody = document.getElementById('reg-reservations-tbody');
  if (resTbody) {
    if (!reservations.length) {
      resTbody.innerHTML = `<tr><td colspan="10" class="muted-small">No hay reservas registradas para este grupo.</td></tr>`;
    } else {
      resTbody.innerHTML = reservations
        .map((r) => {
          const touristCount = tourists.filter((t) => t.reservationId === r.id).length;
          const shiftLabel = r.shift === 'M' ? 'Mañana (M)' : r.shift === 'T' ? 'Tarde (T)' : (r.shift || '—');
          return `
            <tr>
              <td><strong>${escapeHtml(r.id)}</strong></td>
              <td>${escapeHtml(r.tourType)}</td>
              <td>${escapeHtml(r.schedule || '—')}</td>
              <td>${escapeHtml(shiftLabel)}</td>
              <td>${escapeHtml(r.hotel || '—')}</td>
              <td>${escapeHtml(r.meetingPoint || 'Sin definir')}</td>
              <td>${touristCount}</td>
              <td>${escapeHtml(r.notes || '\u2014')}</td>
              <td>${escapeHtml(r.status || 'activa')}</td>
              <td>${escapeHtml(formatTime(r.createdAt))}</td>
            </tr>`;
        })
        .join('');
    }
  }

  const touTbody = document.getElementById('reg-tourists-tbody');
  if (touTbody) {
    if (!tourists.length) {
      touTbody.innerHTML = `<tr><td colspan="9" class="muted-small">No hay turistas registrados en este grupo.</td></tr>`;
    } else {
      touTbody.innerHTML = tourists
        .map((t) => {
          const shiftLabel = t.shift === 'M' ? 'Mañana (M)' : t.shift === 'T' ? 'Tarde (T)' : '—';
          return `
            <tr>
              <td><strong>${escapeHtml(t.name)}</strong> <span class="muted-small">(${escapeHtml(t.id)})</span></td>
              <td>${escapeHtml(t.passportNumber || '—')}</td>
              <td>${escapeHtml(t.reservationId || 'Sin reserva')}</td>
              <td>${t.isLead ? 'Titular' : 'Acompañante'}</td>
              <td>${escapeHtml(t.phone || '—')}</td>
              <td>${escapeHtml(t.tourType || data.tour?.tourName || '—')}</td>
              <td>${escapeHtml(shiftLabel)}</td>
              <td>${escapeHtml(t.hotel || '—')}</td>
              <td>${escapeHtml(t.meetingPoint || '—')}</td>
            </tr>`;
        })
        .join('');
    }
  }

  const incList = document.getElementById('reg-incidents-list');
  if (incList) {
    if (!incidents.length) {
      incList.innerHTML = `<p class="muted-small">No hay incidencias registradas en este grupo.</p>`;
    } else {
      incList.innerHTML = incidents
        .map((inc) => {
          const stepsHtml = (inc.steps || [])
            .map((s) => `<li><strong>${escapeHtml(formatTime(s.at))}</strong> — ${escapeHtml(s.label)}${s.note ? ` (${escapeHtml(s.note)})` : ''}</li>`)
            .join('');
          return `
            <div class="item-card">
              <div class="item-card-top">
                <strong>${escapeHtml(inc.id)} · ${escapeHtml(inc.touristName)}</strong>
                <span class="status-pill ${inc.status === 'reincorporado' ? 'status-active' : inc.status === 'escalada_reservas' ? 'status-danger' : 'status-warning'}">${escapeHtml(inc.status)}</span>
              </div>
              <div class="meta-lines">
                <span>Paso actual: <strong>${escapeHtml(inc.currentStep || '—')}</strong></span>
                <span>Creada: <strong>${escapeHtml(formatTime(inc.createdAt))}</strong> · Actualizada: <strong>${escapeHtml(formatTime(inc.updatedAt))}</strong>${inc.reincorporatedAt ? ` · Reincorporación: <strong>${escapeHtml(formatTime(inc.reincorporatedAt))}</strong>` : ''}</span>
                ${inc.notes ? `<span>Notas: ${escapeHtml(inc.notes)}</span>` : ''}
              </div>
              ${stepsHtml ? `<ul class="reg-incident-steps">${stepsHtml}</ul>` : ''}
            </div>`;
        })
        .join('');
    }
  }
}

// ============================================================
// Acciones de Usuario
// ============================================================
function switchRole(role) {
  appState.role = role;
  document.querySelectorAll('.nav-btn').forEach((btn) => {
    const isActive = btn.dataset.role === role;
    btn.classList.toggle('nav-active', isActive);
    if (isActive) {
      btn.setAttribute('aria-current', 'page');
    } else {
      btn.removeAttribute('aria-current');
    }
  });
  document.querySelectorAll('.view-section').forEach((sec) => {
    sec.classList.remove('view-active');
  });
  const targetId =
    role === 'tourist' ? 'view-tourist' : role === 'technician' ? 'view-technician' : 'view-reservas';
  document.getElementById(targetId)?.classList.add('view-active');
  refreshState(true);
}

function openModal(modalId) {
  const modal = document.getElementById(modalId);
  if (!modal) return;
  appState.activeModalTrigger = document.activeElement instanceof HTMLElement ? document.activeElement : null;
  modal.classList.remove('modal-hidden');
  const firstFocusable = modal.querySelector('button, [href], input, select, [tabindex]:not([tabindex="-1"])');
  if (firstFocusable instanceof HTMLElement) {
    firstFocusable.focus();
  }
}

function closeModal(modalId) {
  const modal = document.getElementById(modalId);
  if (!modal) return;
  modal.classList.add('modal-hidden');
  if (appState.activeModalTrigger && document.body.contains(appState.activeModalTrigger)) {
    appState.activeModalTrigger.focus();
  }
  appState.activeModalTrigger = null;
}

function setRegistrationPanelOpen(open) {
  const panel = document.getElementById('registration-panel');
  const button = document.getElementById('btn-toggle-registration-reservas');
  if (!panel || !button) return;
  panel.classList.toggle('hidden', !open);
  button.setAttribute('aria-expanded', String(open));
}

function populateRegistrationTours(tours, preferredTourId) {
  const select = document.getElementById('reg-tour-select');
  if (!select || !Array.isArray(tours)) return;
  const previous = select.value;
  select.innerHTML = tours.map((tour) =>
    `<option value="${escapeHtml(tour.id)}">${escapeHtml(tour.groupLabel || tour.name)} — ${escapeHtml(tour.tourName || tour.name)}</option>`
  ).join('');
  if (previous && tours.some((tour) => tour.id === previous)) select.value = previous;
  else if (preferredTourId && tours.some((tour) => tour.id === preferredTourId)) select.value = preferredTourId;

}

function updateReservasTimeModeUI() {
  const input = document.getElementById('res-custom-time');
  const clearBtn = document.getElementById('btn-res-clear-time');
  const hint = document.getElementById('res-time-mode-hint');
  if (!input) return;
  const hasFixed = Boolean(input.value);
  if (clearBtn) clearBtn.classList.toggle('hidden', !hasFixed);
  if (hint) {
    hint.textContent = hasFixed
      ? `Hora fija activa (${input.value}): se aplicará hasta pulsar "Usar actual".`
      : 'Modo actual: se registrará la hora del sistema.';
  }
}

async function toggleConsent() {
  const data = appState.serverState;
  if (!data || data.role !== 'tourist') return;
  const nextAuthorized = !data.tourist.consentAuthorized;

  try {
    await apiRequest('/tourist/consent', {
      method: 'POST',
      body: JSON.stringify({ touristId: data.tourist.id, authorized: nextAuthorized })
    });
    if (!nextAuthorized) {
      appState.lastCapturedLoc = null;
      appState.pendingPoints = appState.pendingPoints.filter((p) => p.touristId !== data.tourist.id);
      saveJsonArray(STORAGE_KEYS.pendingPoints, appState.pendingPoints);
      stopGeoWatch();
      showBanner('Consentimiento revocado: el seguimiento se ha detenido.');
    } else {
      showBanner('Ubicación autorizada solo durante el tour activo.');
    }
    await refreshState(true);
    if (nextAuthorized) {
      captureReferencePointManual();
    }
  } catch (err) {
    showBanner(err.message === 'SIN_CONEXION' ? 'Requiere conexión para registrar consentimiento en el servidor.' : err.message);
  }
}

async function confirmAndSendSos() {
  document.getElementById('sos-confirm-modal').classList.add('modal-hidden');
  const data = appState.serverState;
  const touristId = data?.role === 'tourist' ? data.tourist.id : appState.touristId;
  const tourId = data?.role === 'tourist' ? data.tour.id : 'grupo-a';
  const loc = data?.tourist?.consentAuthorized ? (appState.lastCapturedLoc || data?.tourist?.lastLocation) : null;
  const capturedAt = new Date().toISOString();

  const payload = {
    touristId,
    tourId,
    lat: loc?.lat ?? null,
    lng: loc?.lng ?? null,
    accuracy: loc?.accuracy ?? null,
    capturedAt,
    message: 'Solicitud de asistencia SOS desde CuscoSafe'
  };

  if (!isEffectivelyOnline()) {
    appState.pendingSos.unshift({ ...payload, offlineCaptured: true });
    saveJsonArray(STORAGE_KEYS.pendingSos, appState.pendingSos);
    updateNetworkUI();
    renderTouristSosStatus();
    showBanner('SOS en estado PENDIENTE DE ENVÍO (sin conexión). Use llamada, WhatsApp o aviso presencial.');
    return;
  }

  try {
    await apiRequest('/sos', {
      method: 'POST',
      body: JSON.stringify(payload)
    });
    showBanner('Solicitud SOS confirmada como ENVIADA / RECIBIDA por el servidor.');
    await refreshState(true);
  } catch (err) {
    if (err.status === 409) {
      showBanner(err.message);
      return;
    }
    appState.pendingSos.unshift({ ...payload, offlineCaptured: true });
    saveJsonArray(STORAGE_KEYS.pendingSos, appState.pendingSos);
    updateNetworkUI();
    renderTouristSosStatus();
    showBanner('No hubo confirmación del servidor: SOS guardado como PENDIENTE DE ENVÍO.');
  }
}

function shareLocationWhatsApp() {
  const data = appState.serverState;
  const loc = data?.tourist?.consentAuthorized ? (appState.lastCapturedLoc || data?.tourist?.lastLocation) : null;
  const coordsLine = loc
    ? `Referencia GPS (${formatTime(loc.capturedAt)}): https://maps.google.com/?q=${loc.lat.toFixed(6)},${loc.lng.toFixed(6)}`
    : 'Sin coordenada GPS disponible en este momento.';
  const text = [
    'Solicitud de asistencia - CuscoSafe (EPG YUYARIY S.A.C.)',
    `Tour: ${data?.tour?.name || 'City Tour VR'}`,
    coordsLine,
    'Medio alternativo recomendado ante falla de red o respuesta.'
  ].join('\n');
  window.open(`https://api.whatsapp.com/send?text=${encodeURIComponent(text)}`, '_blank');
}

// ============================================================
// Event Listeners e Inicialización
// ============================================================
function bindEvents() {
  document.querySelectorAll('.nav-btn').forEach((btn) => {
    btn.addEventListener('click', () => switchRole(btn.dataset.role));
  });

  document.getElementById('btn-close-banner')?.addEventListener('click', () => {
    document.getElementById('alert-banner')?.classList.add('alert-hidden');
  });

  // Header Modals
  document.getElementById('btn-agency-info')?.addEventListener('click', () => {
    openModal('agency-info-modal');
  });
  document.getElementById('btn-close-agency')?.addEventListener('click', () => {
    closeModal('agency-info-modal');
  });
  document.getElementById('btn-install-pwa-modal')?.addEventListener('click', () => {
    window.CuscoSafePWA?.promptInstall();
  });

  document.getElementById('network-badge')?.addEventListener('click', () => {
    updateNetworkUI();
    openModal('connectivity-modal');
  });
  document.getElementById('btn-close-conn')?.addEventListener('click', () => {
    closeModal('connectivity-modal');
  });

  document.getElementById('btn-toggle-registration-reservas')?.addEventListener('click', () => setRegistrationPanelOpen(document.getElementById('registration-panel')?.classList.contains('hidden')));
  document.getElementById('btn-close-registration')?.addEventListener('click', () => setRegistrationPanelOpen(false));

  document.querySelectorAll('.modal-backdrop').forEach((backdrop) => {
    backdrop.addEventListener('click', (e) => {
      if (e.target === backdrop) {
        closeModal(backdrop.id);
      }
    });
  });

  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') return;
    document.querySelectorAll('.modal-backdrop:not(.modal-hidden)').forEach((modal) => {
      closeModal(modal.id);
    });
  });

  document.getElementById('btn-toggle-sim-offline')?.addEventListener('click', async () => {
    appState.simulatedOffline = !appState.simulatedOffline;
    updateNetworkUI();
    if (!appState.simulatedOffline) {
      showBanner('Conexión restaurada. Sincronizando registros pendientes...');
      await refreshState(true);
    } else {
      showBanner('Modo sin conexión simulado activado (Store & Forward).');
    }
  });

  document.getElementById('btn-sync-now')?.addEventListener('click', async () => {
    if (!isEffectivelyOnline()) {
      showBanner('Aún sin conexión. Restaure la red antes de sincronizar.');
      return;
    }
    await flushPendingQueues(false);
    await refreshState(true);
  });

  document.getElementById('btn-demo-reset')?.addEventListener('click', async () => {
    try {
      await apiRequest('/demo/reset', { method: 'POST', body: '{}' });
      appState.pendingPoints = [];
      appState.pendingSos = [];
      appState.lastCapturedLoc = null;
      appState.lastConfirmedReceivedAt = null;
      saveJsonArray(STORAGE_KEYS.pendingPoints, []);
      saveJsonArray(STORAGE_KEYS.pendingSos, []);
      localStorage.removeItem(STORAGE_KEYS.lastReceived);
      document.getElementById('agency-info-modal')?.classList.add('modal-hidden');
      showBanner('Datos de demostración restablecidos.');
      await refreshState(true);
    } catch (err) {
      showBanner(err.message);
    }
  });

  // Turista events
  document.getElementById('t-tourist-select')?.addEventListener('change', (e) => {
    appState.touristId = e.target.value;
    appState.lastCapturedLoc = null;
    stopGeoWatch();
    refreshState(true);
  });
  document.getElementById('btn-consent-toggle')?.addEventListener('click', toggleConsent);
  document.getElementById('btn-capture-now')?.addEventListener('click', captureReferencePointManual);
  document.getElementById('btn-send-test-point')?.addEventListener('click', () => {
    const data = appState.serverState;
    if (!data || data.role !== 'tourist') return;
    const ptId = document.getElementById('t-test-point-select')?.value;
    const pickup = data.pickupPoint || DEFAULT_PICKUP_POINT;
    const allPts = [pickup, ...(data.points || DEFAULT_POINTS)];
    const selected = allPts.find((p) => p.id === ptId) || pickup;
    const msg = (document.getElementById('tourist-message-input')?.value || '').trim() || null;
    recordTouristPoint(selected.lat, selected.lng, 8, true, msg);
  });
  document.querySelectorAll('.quick-msg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const input = document.getElementById('tourist-message-input');
      if (input) input.value = btn.dataset.quickMsg || '';
    });
  });
  document.getElementById('btn-send-location-message')?.addEventListener('click', async () => {
    const data = appState.serverState;
    if (!data || data.role !== 'tourist') return;
    const input = document.getElementById('tourist-message-input');
    const msg = (input?.value || '').trim();
    if (!msg) {
      showBanner('Escriba o seleccione un mensaje para enviar.');
      return;
    }
    const ptId = document.getElementById('t-test-point-select')?.value;
    const pickup = data.pickupPoint || DEFAULT_PICKUP_POINT;
    const allPts = [pickup, ...(data.points || DEFAULT_POINTS)];
    const selected = allPts.find((p) => p.id === ptId) || pickup;
    const loc = data.tourist.consentAuthorized ? (appState.lastCapturedLoc || data.tourist.lastLocation || selected) : null;

    if (!isEffectivelyOnline()) {
      if (loc && data.tourist.consentAuthorized) {
        await recordTouristPoint(loc.lat, loc.lng, loc.accuracy || 10, true, msg);
        if (input) input.value = '';
        return;
      }
      showBanner('Sin conexión y sin ubicación autorizada: use llamada, WhatsApp o SOS.');
      return;
    }

    try {
      await apiRequest('/tourist/message', {
        method: 'POST',
        body: JSON.stringify({
          touristId: data.tourist.id,
          message: msg,
          lat: loc?.lat ?? undefined,
          lng: loc?.lng ?? undefined,
          accuracy: loc?.accuracy ?? undefined,
          capturedAt: new Date().toISOString()
        })
      });
      if (input) input.value = '';
      showBanner('Mensaje y ubicación enviados a la agencia/guía.');
      await refreshState(true);
    } catch (err) {
      showBanner(err.message);
    }
  });
  document.getElementById('btn-tourist-center')?.addEventListener('click', () => centerMapOnRoute('tourist'));
  document.getElementById('btn-tech-center')?.addEventListener('click', () => centerMapOnRoute('technician'));
  document.getElementById('btn-res-center')?.addEventListener('click', () => centerMapOnRoute('reservas'));
  document.getElementById('btn-tourist-wa')?.addEventListener('click', shareLocationWhatsApp);

  // SOS Modal events
  document.getElementById('btn-open-sos')?.addEventListener('click', () => {
    const warn = document.getElementById('sos-offline-warning');
    if (warn) warn.classList.toggle('hidden', isEffectivelyOnline());
    openModal('sos-confirm-modal');
  });
  document.getElementById('btn-cancel-sos')?.addEventListener('click', () => {
    closeModal('sos-confirm-modal');
  });
  document.getElementById('btn-confirm-sos')?.addEventListener('click', confirmAndSendSos);

  // Técnico events
  document.getElementById('tech-group-select')?.addEventListener('change', (e) => {
    appState.techTourId = e.target.value;
    refreshState(true);
  });

  document.addEventListener('click', async (e) => {
    const messageBtn = e.target.closest('[data-attend-message]');
    const sosBtn = e.target.closest('[data-attend-sos]');
    const focusBtn = e.target.closest('[data-focus-role]');
    if (messageBtn || sosBtn) {
      const btn = messageBtn || sosBtn;
      const originalText = btn.textContent;
      btn.disabled = true;
      btn.textContent = 'Guardando...';
      try {
        const operatorName = getOperatorAuth()?.username || 'Operador';
        const path = messageBtn
          ? `/tourist/messages/${encodeURIComponent(messageBtn.dataset.attendMessage)}/attend`
          : `/sos/${encodeURIComponent(sosBtn.dataset.attendSos)}/attend`;
        await apiRequest(path, { method: 'POST', body: JSON.stringify({ operatorName }) });
        await refreshState(true);
      } catch (err) {
        showBanner(err.message);
        btn.disabled = false;
        btn.textContent = originalText;
      }
      return;
    }
    if (focusBtn) {
      const role = focusBtn.dataset.focusRole;
      const lat = Number(focusBtn.dataset.focusLat);
      const lng = Number(focusBtn.dataset.focusLng);
      if (!Number.isFinite(lat) || !Number.isFinite(lng)) return;
      if (role === 'reservas' && !appState.serverState?.locationsAccessible) {
        showBanner('El mapa requiere acceso excepcional activo.');
        return;
      }
      const mapIds = { technician: 'technician-map', reservas: 'reservas-map' };
      if (role === 'reservas' && !document.getElementById('res-exceptional-panel')?.classList.contains('hidden')) {
        const map = appState.maps[role];
        if (!map) { showBanner('El mapa excepcional no está disponible en esta vista.'); return; }
        map.setView([lat, lng], 17);
        return;
      }
      const map = appState.maps?.[role] || (mapIds[role] && role !== 'reservas' ? ensureMap(role, mapIds[role]) : null);
      if (!map) {
        showBanner('El mapa no está disponible en esta vista.');
        return;
      }
      map.setView([lat, lng], 17);
    }
  });

  document.getElementById('btn-create-incident')?.addEventListener('click', async () => {
    const touristId = document.getElementById('tech-incident-tourist')?.value;
    const note = document.getElementById('tech-incident-note')?.value || '';
    if (!touristId) return;
    try {
      await apiRequest('/incidents', {
        method: 'POST',
        body: JSON.stringify({ tourId: appState.techTourId, touristId, note })
      });
      document.getElementById('tech-incident-note').value = '';
      showBanner('Incidencia de separación registrada.');
      await refreshState(true);
    } catch (err) {
      showBanner(err.message);
    }
  });

  document.getElementById('tech-incidents-list')?.addEventListener('click', async (e) => {
    const btn = e.target.closest('[data-inc-id]');
    if (!btn) return;
    try {
      await apiRequest(`/incidents/${encodeURIComponent(btn.dataset.incId)}/step`, {
        method: 'POST',
        body: JSON.stringify({ step: btn.dataset.incStep })
      });
      showBanner('Paso de incidencia actualizado.');
      await refreshState(true);
    } catch (err) {
      showBanner(err.message);
    }
  });

  // Reservas events
  document.getElementById('res-tour-select')?.addEventListener('change', (e) => {
    appState.resTourId = e.target.value;
    refreshState(true);
  });
  document.getElementById('res-custom-time')?.addEventListener('input', updateReservasTimeModeUI);
  document.getElementById('btn-res-clear-time')?.addEventListener('click', () => {
    const input = document.getElementById('res-custom-time');
    if (input) input.value = '';
    updateReservasTimeModeUI();
  });

  async function submitSchedule(action, pointId = null) {
    const customTime = document.getElementById('res-custom-time')?.value || null;
    try {
      await apiRequest('/reservas/schedule', {
        method: 'POST',
        body: JSON.stringify({
          tourId: appState.resTourId,
          action,
          pointId,
          time: customTime || undefined
        })
      });
      showBanner(
        action === 'finish'
          ? 'Tour finalizado: seguimiento y consultas en vivo detenidos.'
          : 'Horario verificado registrado.'
      );
      await refreshState(true);
    } catch (err) {
      showBanner(err.message);
    }
  }

  document.getElementById('btn-res-start')?.addEventListener('click', () => submitSchedule('start'));
  document.getElementById('btn-res-finish')?.addEventListener('click', () => submitSchedule('finish'));
  document.getElementById('res-schedule-tbody')?.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-sched-point]');
    if (!btn) return;
    submitSchedule(btn.dataset.schedAction, btn.dataset.schedPoint);
  });

  document.getElementById('btn-enable-exceptional')?.addEventListener('click', async () => {
    const reason = document.getElementById('res-access-reason')?.value || '';
    const incidentId = document.getElementById('res-incident-select')?.value || '';
    try {
      await apiRequest('/reservas/exceptional-access', {
        method: 'POST',
        body: JSON.stringify({
          tourId: appState.resTourId,
          action: 'enable',
          reason,
          incidentId: incidentId || undefined
        })
      });
      document.getElementById('res-access-reason').value = '';
      showBanner('Acceso excepcional habilitado temporalmente.');
      await refreshState(true);
    } catch (err) {
      showBanner(err.message);
    }
  });

  document.getElementById('btn-disable-exceptional')?.addEventListener('click', async () => {
    try {
      await apiRequest('/reservas/exceptional-access', {
        method: 'POST',
        body: JSON.stringify({ tourId: appState.resTourId, action: 'disable' })
      });
      showBanner('Acceso excepcional finalizado.');
      await refreshState(true);
    } catch (err) {
      showBanner(err.message);
    }
  });

  document.getElementById('btn-add-reg-tourist')?.addEventListener('click', () => addRegTouristRow());
  document.getElementById('btn-save-registration')?.addEventListener('click', saveRegistration);
  document.getElementById('btn-reset-registration')?.addEventListener('click', () => resetRegistrationForm());
  document.getElementById('reg-tourists-list')?.addEventListener('click', (e) => {
    const removeBtn = e.target.closest('[data-remove-reg-tourist]');
    if (!removeBtn) return;
    const list = document.getElementById('reg-tourists-list');
    if (!list) return;
    const rows = list.querySelectorAll('.reg-tourist-row');
    if (rows.length <= 1) return;
    removeBtn.closest('.reg-tourist-row')?.remove();
    updateRegTouristLabels();
  });

  window.addEventListener('online', async () => {
    updateNetworkUI();
    await refreshState(true);
  });
  window.addEventListener('offline', () => {
    updateNetworkUI();
  });
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible' && isEffectivelyOnline()) {
      refreshState(true);
      const data = appState.serverState;
      if (appState.role === 'tourist' && data?.role === 'tourist' && data.tourist?.consentAuthorized && data.tour?.status !== 'finalizado') {
        syncGeoWatchFromState();
      }
    }
  });
}

// Live ticker para antigüedad de ubicaciones (>2 min warning) y refresco periódico
function startTickers() {
  setInterval(() => {
    document.querySelectorAll('[data-live-age-iso]').forEach((card) => {
      const iso = card.getAttribute('data-live-age-iso');
      const ageSec = computeElapsedSeconds(iso);
      const valEl = card.querySelector('.live-age-val');
      if (valEl && ageSec !== null) {
        valEl.textContent = formatAgeSeconds(ageSec);
      }
      if (ageSec !== null && ageSec > STALE_SECONDS && !card.classList.contains('is-stale')) {
        card.classList.add('is-stale');
      }
    });
  }, 1000);

  setInterval(() => {
    if (isEffectivelyOnline()) {
      refreshState(true);
    }
  }, 8000);
}

function bindOperatorAuthEvents() {
  const loginOpenBtn = document.getElementById('btn-operator-login-open');
  const logoutBtn = document.getElementById('btn-operator-logout');
  const modal = document.getElementById('operator-login-modal');
  const cancelBtn = document.getElementById('btn-operator-login-cancel');
  const form = document.getElementById('operator-login-form');
  const errorEl = document.getElementById('operator-login-error');
  const userInput = document.getElementById('operator-username');
  const passInput = document.getElementById('operator-password');

  if (loginOpenBtn && modal) {
    loginOpenBtn.addEventListener('click', () => {
      if (errorEl) {
        errorEl.textContent = '';
        errorEl.classList.add('hidden');
      }
      modal.classList.remove('modal-hidden');
      if (userInput) userInput.focus();
    });
  }

  if (cancelBtn && modal) {
    cancelBtn.addEventListener('click', () => {
      modal.classList.add('modal-hidden');
    });
  }

  if (form && modal) {
    form.addEventListener('submit', async (ev) => {
      ev.preventDefault();
      if (errorEl) {
        errorEl.textContent = '';
        errorEl.classList.add('hidden');
      }
      const username = userInput ? userInput.value.trim() : '';
      const password = passInput ? passInput.value : '';
      try {
        const data = await apiRequest('/auth/login', {
          method: 'POST',
          body: JSON.stringify({ username, password })
        });
        setOperatorAuth({ token: data.token, role: data.role, username: data.username });
        if (passInput) passInput.value = '';
        modal.classList.add('modal-hidden');
        applyOperatorAuthUI();
        switchRole(data.role);
      } catch (err) {
        if (errorEl) {
          errorEl.textContent = err.message || 'Credenciales inválidas.';
          errorEl.classList.remove('hidden');
        }
      }
    });
  }

  if (logoutBtn) {
    logoutBtn.addEventListener('click', async () => {
      try {
        await apiRequest('/auth/logout', { method: 'POST' });
      } catch {
        // ignore network errors on logout
      }
      clearOperatorAuth();
      applyOperatorAuthUI();
      switchRole('tourist');
    });
  }
}

window.addEventListener('DOMContentLoaded', async () => {
  bindEvents();
  bindOperatorAuthEvents();
  applyOperatorAuthUI();
  const auth = getOperatorAuth();
  if (auth && auth.token) {
    try {
      await apiRequest('/auth/me');
    } catch {
      clearOperatorAuth();
      applyOperatorAuthUI();
    }
  }
  updateReservasTimeModeUI();
  if (document.getElementById('reg-tourists-list')?.children.length === 0) {
    addRegTouristRow();
  }
  updateNetworkUI();
  refreshState(true);
  startTickers();
});

async function refreshMetrics() {
  const panel = document.getElementById('metrics-panel');
  if (!panel) return;
  if (appState.role === 'tourist') {
    panel.hidden = true;
    return;
  }

  const tourId = appState.role === 'technician' ? appState.techTourId : appState.resTourId;
  try {
    const metrics = await apiRequest(`/metrics?role=${encodeURIComponent(appState.role)}&tourId=${encodeURIComponent(tourId)}`);
    panel.hidden = false;
    const badge = document.getElementById('metrics-tour-badge');
    const locEl = document.getElementById('metric-locations');
    const sosTotalEl = document.getElementById('metric-sos-total');
    const sosSubEl = document.getElementById('metric-sos-breakdown');
    const sosAvgEl = document.getElementById('metric-sos-avg');
    const sosBaselineEl = document.getElementById('metric-sos-baseline');
    const listEl = document.getElementById('metrics-events-list');

    if (badge) badge.textContent = `SQLite · ${metrics.tourId}`;
    if (locEl) locEl.textContent = String(metrics.totalLocations ?? 0);
    if (sosTotalEl) sosTotalEl.textContent = String(metrics.sos?.total ?? 0);
    if (sosSubEl) {
      sosSubEl.textContent = `Pend: ${metrics.sos?.pendiente ?? 0} | Rec: ${metrics.sos?.enviada_recibida ?? 0} | Aten: ${metrics.sos?.atendida ?? 0}`;
    }
    if (sosAvgEl) {
      sosAvgEl.textContent =
        typeof metrics.sos?.avgResponseSeconds === 'number'
          ? `${metrics.sos.avgResponseSeconds} s`
          : '--';
    }
    if (sosBaselineEl) {
      const baseMin = metrics.sos?.baselineAvgMinutes ?? 17.7;
      sosBaselineEl.textContent =
        typeof metrics.sos?.reductionPercent === 'number' && typeof metrics.sos?.timeSavedMinutes === 'number'
          ? `Ref. Cap. VI: ${baseMin} min · -${metrics.sos.timeSavedMinutes} min (${metrics.sos.reductionPercent}%)`
          : `Ref. Cap. VI: ${baseMin} min`;
    }
    if (listEl) {
      listEl.innerHTML = '';
      const events = metrics.recentEvents || [];
      if (events.length === 0) {
        const li = document.createElement('li');
        li.textContent = 'Sin eventos SOS registrados para este tour.';
        listEl.appendChild(li);
      } else {
        for (const ev of events) {
          const li = document.createElement('li');
          const when = ev.createdAt ? new Date(ev.createdAt).toLocaleTimeString() : '';
          li.textContent = `[${ev.status}] ${ev.touristName || ev.touristId} — ${ev.message || 'SOS'} (${when})`;
          listEl.appendChild(li);
        }
      }
    }
  } catch {
    panel.hidden = true;
  }
}

/* Sub-navegación de pestañas en paneles administrativos (Técnico / Reservas) */
document.addEventListener('click', (event) => {
  const btn = event.target.closest('.admin-tab-btn');
  if (!btn) return;
  const tabsWrap = btn.closest('.admin-tabs');
  if (!tabsWrap) return;

  const filter = btn.dataset.adminFilter || 'all';
  const view = tabsWrap.closest('.view-section');
  if (!view) return;

  tabsWrap.querySelectorAll('.admin-tab-btn').forEach((item) => {
    item.classList.toggle('is-active', item === btn);
  });

  if (view.id === 'view-reservas') {
    const metricsPanel = document.getElementById('metrics-panel');
    if (metricsPanel) {
      metricsPanel.hidden = filter !== 'all' && filter !== 'metrics';
    }
  }

  view.querySelectorAll('[data-admin-section]').forEach((card) => {
    const section = card.dataset.adminSection;
    const show = filter === 'all' || section === filter;
    card.classList.toggle('hidden', !show);
  });
});
