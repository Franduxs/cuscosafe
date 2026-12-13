import { describe, it, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createAppServer, TOUR_POINTS } from '../server.js';

async function startTestServer() {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'cuscosafe-test-'));
  const dataFile = path.join(tmpDir, 'state.json');
  const server = createAppServer({ dataFile });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;
  return { server, tmpDir, dataFile, baseUrl };
}

async function stopTestServer(ctx) {
  if (!ctx) return;
  await new Promise((resolve) => ctx.server.close(resolve));
  fs.rmSync(ctx.tmpDir, { recursive: true, force: true });
}

async function requestJson(url, options = {}) {
  const resp = await fetch(url, {
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    ...options
  });
  const body = await resp.json();
  return { status: resp.status, body };
}

async function loginAs(baseUrl, username, password) {
  const res = await requestJson(`${baseUrl}/api/auth/login`, {
    method: 'POST',
    body: JSON.stringify({ username, password })
  });
  assert.equal(res.status, 200);
  assert.ok(res.body.token);
  return res.body.token;
}

function authHeaders(token) {
  return { Authorization: `Bearer ${token}` };
}

describe('CuscoSafe REST API y reglas de la tesis', () => {
  let ctx;

  beforeEach(async () => {
    ctx = await startTestServer();
    ctx.techToken = await loginAs(ctx.baseUrl, 'tecnico', 'CuscoTech2026!');
    ctx.resToken = await loginAs(ctx.baseUrl, 'reservas', 'CuscoRes2026!');
  });

  afterEach(async () => {
    await stopTestServer(ctx);
  });

  it('1. Aislamiento por rol: reservas sin acceso excepcional no recibe coordenadas; technician solo ve su grupo y turistas autorizados', async () => {
    // Verificar también prefijo /cuscosafe/api
    const resReservas = await requestJson(`${ctx.baseUrl}/cuscosafe/api/state?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(resReservas.status, 200);
    assert.equal(resReservas.body.locationsAccessible, false);
    assert.equal(resReservas.body.points.length, 8);
    assert.deepEqual(
      resReservas.body.points.map((p) => p.name),
      TOUR_POINTS.map((p) => p.name)
    );
    for (const t of resReservas.body.tourists) {
      assert.equal(t.lastLocation, undefined);
      assert.equal('lat' in t, false);
      assert.equal('lng' in t, false);
    }

    const resTechA = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, { headers: authHeaders(ctx.techToken) });
    assert.equal(resTechA.status, 200);
    assert.equal(resTechA.body.tour.id, 'grupo-a');
    assert.ok(resTechA.body.tourists.every((t) => t.tourId === 'grupo-a'));
    // T-A1 y T-A4 no tienen consentimiento -> no deben exponer coordenadas
    const tA1 = resTechA.body.tourists.find((t) => t.id === 'T-A1');
    const tA2 = resTechA.body.tourists.find((t) => t.id === 'T-A2');
    assert.equal(tA1.lastLocation, null);
    assert.ok(tA2.lastLocation !== null);
    assert.equal(typeof tA2.lastLocation.lat, 'number');
  });

  it('2. Consentimiento y cierre: rechazo 403 sin consentimiento o tras finalizar tour', async () => {
    // T-A1 inicia sin consentimiento
    const noConsent = await requestJson(`${ctx.baseUrl}/api/tourist/location`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', lat: -13.508, lng: -71.9816, accuracy: 8 })
    });
    assert.equal(noConsent.status, 403);

    // Autorizar consentimiento
    const authRes = await requestJson(`${ctx.baseUrl}/api/tourist/consent`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', authorized: true })
    });
    assert.equal(authRes.status, 200);
    assert.equal(authRes.body.consentAuthorized, true);

    // Ahora sí permite enviar ubicación
    const okLoc = await requestJson(`${ctx.baseUrl}/api/tourist/location`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', lat: -13.5081, lng: -71.9815, accuracy: 7 })
    });
    assert.equal(okLoc.status, 200);

    // Reservas finaliza el tour (Procedimiento I)
    const finishRes = await requestJson(`${ctx.baseUrl}/api/reservas/schedule`, {
      method: 'POST',
      headers: authHeaders(ctx.resToken),
      body: JSON.stringify({ tourId: 'grupo-a', action: 'finish' })
    });
    assert.equal(finishRes.status, 200);
    assert.equal(finishRes.body.tour.status, 'finalizado');

    // Tras finalizar el tour, enviar ubicación debe devolver 403
    const afterFinish = await requestJson(`${ctx.baseUrl}/api/tourist/location`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', lat: -13.5082, lng: -71.9814, accuracy: 7 })
    });
    assert.equal(afterFinish.status, 403);

    // Técnico tampoco debe recibir ubicaciones en vivo tras cierre del tour
    const techAfter = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, { headers: authHeaders(ctx.techToken) });
    assert.equal(techAfter.status, 200);
    assert.ok(techAfter.body.tourists.every((t) => t.lastLocation === null));
  });

  it('3. Store & Forward y frescura: lote con capturedAt pasado conserva capturedAt y agrega receivedAt del servidor', async () => {
    await requestJson(`${ctx.baseUrl}/api/tourist/consent`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', authorized: true })
    });

    const fiveMinAgo = new Date(Date.now() - 5 * 60_000).toISOString();
    const fourMinAgo = new Date(Date.now() - 4 * 60_000).toISOString();

    const batchRes = await requestJson(`${ctx.baseUrl}/api/tourist/location`, {
      method: 'POST',
      body: JSON.stringify({
        touristId: 'T-A1',
        points: [
          { lat: -13.5091, lng: -71.9708, accuracy: 10, capturedAt: fiveMinAgo },
          { lat: -13.5080, lng: -71.9816, accuracy: 9, capturedAt: fourMinAgo }
        ]
      })
    });
    assert.equal(batchRes.status, 200);
    assert.equal(batchRes.body.acceptedCount, 2);
    assert.equal(batchRes.body.lastLocation.capturedAt, fourMinAgo);
    assert.notEqual(batchRes.body.lastLocation.receivedAt, fourMinAgo);
    assert.ok(batchRes.body.lastLocation.ageSeconds > 120);
    assert.equal(batchRes.body.lastLocation.isStale, true);

    const techState = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, { headers: authHeaders(ctx.techToken) });
    const tA1 = techState.body.tourists.find((t) => t.id === 'T-A1');
    assert.equal(tA1.lastLocation.capturedAt, fourMinAgo);
    assert.equal(tA1.lastLocation.isStale, true);
  });

  it('4. Ciclo SOS completo: creación (enviada_recibida) -> atención (atendida)', async () => {
    const oldCapture = new Date(Date.now() - 90_000).toISOString();
    const sosCreate = await requestJson(`${ctx.baseUrl}/api/sos`, {
      method: 'POST',
      body: JSON.stringify({
        touristId: 'T-A2',
        tourId: 'grupo-a',
        lat: -13.5082,
        lng: -71.9814,
        accuracy: 8,
        capturedAt: oldCapture,
        offlineCaptured: true,
        message: 'Necesito asistencia cerca de Sacsayhuamán'
      })
    });
    assert.equal(sosCreate.status, 201);
    assert.equal(sosCreate.body.alert.status, 'enviada_recibida');
    assert.equal(sosCreate.body.alert.capturedAt, oldCapture);
    assert.ok(sosCreate.body.alert.receivedAt);
    assert.equal(sosCreate.body.alert.wasOfflineCaptured, true);

    const sosId = sosCreate.body.alert.id;
    const attendRes = await requestJson(`${ctx.baseUrl}/api/sos/${encodeURIComponent(sosId)}/attend`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken),
      body: JSON.stringify({ technicianName: 'Carlos Quispe' })
    });
    assert.equal(attendRes.status, 200);
    assert.equal(attendRes.body.alert.status, 'atendida');
    assert.ok(attendRes.body.alert.attendedAt);

    const touristState = await requestJson(`${ctx.baseUrl}/api/state?role=tourist&touristId=T-A2`);
    assert.equal(touristState.body.sosAlerts[0].status, 'atendida');
  });

  it('5. Horarios de Reservas + escalamiento de incidencia + habilitar y finalizar acceso excepcional', async () => {
    // Reservas registra llegada a Qoricancha
    const schedRes = await requestJson(`${ctx.baseUrl}/api/reservas/schedule`, {
      method: 'POST',
      headers: authHeaders(ctx.resToken),
      body: JSON.stringify({ tourId: 'grupo-a', action: 'arrival', pointId: 'qoricancha', time: '11:30' })
    });
    assert.equal(schedRes.status, 200);
    assert.equal(schedRes.body.tour.currentPointId, 'qoricancha');
    assert.ok(schedRes.body.tour.checkpoints.qoricancha.arrivalAt);

    // Técnico crea incidencia y escala a Reservas
    const incCreate = await requestJson(`${ctx.baseUrl}/api/incidents`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken),
      body: JSON.stringify({ tourId: 'grupo-a', touristId: 'T-A3', note: 'No respondió en punto de encuentro' })
    });
    assert.equal(incCreate.status, 201);
    const incId = incCreate.body.incident.id;

    await requestJson(`${ctx.baseUrl}/api/incidents/${encodeURIComponent(incId)}/step`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken),
      body: JSON.stringify({ step: 'contacto_intentado' })
    });
    await requestJson(`${ctx.baseUrl}/api/incidents/${encodeURIComponent(incId)}/step`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken),
      body: JSON.stringify({ step: 'busqueda_presencial' })
    });
    const escRes = await requestJson(`${ctx.baseUrl}/api/incidents/${encodeURIComponent(incId)}/step`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken),
      body: JSON.stringify({ step: 'escalada_reservas' })
    });
    assert.equal(escRes.status, 200);
    assert.equal(escRes.body.incident.status, 'escalada_reservas');

    // Reservas habilita acceso excepcional
    const enableAcc = await requestJson(`${ctx.baseUrl}/api/reservas/exceptional-access`, {
      method: 'POST',
      headers: authHeaders(ctx.resToken),
      body: JSON.stringify({
        tourId: 'grupo-a',
        action: 'enable',
        incidentId: incId,
        reason: 'Apoyo por incidencia escalada en Qoricancha'
      })
    });
    assert.equal(enableAcc.status, 200);
    assert.equal(enableAcc.body.tour.exceptionalAccess.active, true);

    // Ahora Reservas sí recibe coordenadas de turistas autorizados
    const resWithAccess = await requestJson(`${ctx.baseUrl}/api/state?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(resWithAccess.status, 200);
    assert.equal(resWithAccess.body.locationsAccessible, true);
    const tA2 = resWithAccess.body.tourists.find((t) => t.id === 'T-A2');
    assert.ok(tA2.lastLocation);
    assert.equal(typeof tA2.lastLocation.lat, 'number');

    // Finalizar acceso excepcional vuelve a ocultar coordenadas
    const disableAcc = await requestJson(`${ctx.baseUrl}/api/reservas/exceptional-access`, {
      method: 'POST',
      headers: authHeaders(ctx.resToken),
      body: JSON.stringify({ tourId: 'grupo-a', action: 'disable' })
    });
    assert.equal(disableAcc.status, 200);
    assert.equal(disableAcc.body.tour.exceptionalAccess.active, false);

    const resAfterDisable = await requestJson(`${ctx.baseUrl}/api/state?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(resAfterDisable.body.locationsAccessible, false);
    const tA2After = resAfterDisable.body.tourists.find((t) => t.id === 'T-A2');
    assert.equal(tA2After.lastLocation, undefined);

    // Reincorporación
    const reinc = await requestJson(`${ctx.baseUrl}/api/incidents/${encodeURIComponent(incId)}/step`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken),
      body: JSON.stringify({ step: 'reincorporado' })
    });
    assert.equal(reinc.status, 200);
    assert.equal(reinc.body.incident.status, 'reincorporado');
  });

  it('6. Regresión seguridad y contratos: estáticos bloqueados, redirect /cuscosafe, availableTours.tourName, payload JSON y prototype lookup', async () => {
    // 6.1 Archivos/directorios bloqueados sin importar mayúsculas/minúsculas
    const blockedServer = await fetch(`${ctx.baseUrl}/cuscosafe/Server.js`);
    assert.equal(blockedServer.status, 404);
    const blockedTest = await fetch(`${ctx.baseUrl}/cuscosafe/Test/server.test.mjs`);
    assert.equal(blockedTest.status, 404);
    const blockedHidden = await fetch(`${ctx.baseUrl}/cuscosafe/.env`);
    assert.equal(blockedHidden.status, 404);

    // 6.2 Redirección estricta /cuscosafe -> /cuscosafe/
    const redirRes = await fetch(`${ctx.baseUrl}/cuscosafe?role=tourist`, { redirect: 'manual' });
    assert.ok(redirRes.status === 308 || redirRes.status === 302);
    assert.equal(redirRes.headers.get('location'), '/cuscosafe/?role=tourist');

    // Estáticos públicos válidos funcionan bajo /cuscosafe/
    const okIndex = await fetch(`${ctx.baseUrl}/cuscosafe/`);
    assert.equal(okIndex.status, 200);
    const okIcon = await fetch(`${ctx.baseUrl}/cuscosafe/icons/icon-192.png`);
    assert.equal(okIcon.status, 200);
    const okPwaJs = await fetch(`${ctx.baseUrl}/cuscosafe/pwa.js`);
    assert.equal(okPwaJs.status, 200);
    const okManifest = await fetch(`${ctx.baseUrl}/cuscosafe/manifest.json`);
    assert.equal(okManifest.status, 200);
    const manifestJson = await okManifest.json();
    assert.equal(manifestJson.id, '/cuscosafe/');
    assert.equal(manifestJson.display, 'standalone');
    assert.ok(manifestJson.icons.some((icon) => icon.purpose === 'any'));
    assert.ok(manifestJson.icons.some((icon) => icon.purpose === 'maskable'));

    // 6.3 availableTours en technician incluye tourName definido (sin undefined)
    const techRes = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, { headers: authHeaders(ctx.techToken) });
    assert.equal(techRes.status, 200);
    assert.ok(techRes.body.availableTours.length >= 2);
    for (const item of techRes.body.availableTours) {
      assert.equal(typeof item.tourName, 'string');
      assert.ok(item.tourName.length > 0);
    }

    // 6.4 Body JSON null/array devuelve 400 (no 500) y tourId=toString devuelve 404
    const nullBody = await requestJson(`${ctx.baseUrl}/api/tourist/consent`, {
      method: 'POST',
      body: 'null'
    });
    assert.equal(nullBody.status, 400);

    const arrayBody = await requestJson(`${ctx.baseUrl}/api/sos`, {
      method: 'POST',
      body: '[]'
    });
    assert.equal(arrayBody.status, 400);

    const protoQuery = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=toString`, { headers: authHeaders(ctx.techToken) });
    assert.equal(protoQuery.status, 404);

    // 6.5 Lote superior a 100 puntos devuelve 400
    await requestJson(`${ctx.baseUrl}/api/tourist/consent`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', authorized: true })
    });
    const tooMany = Array.from({ length: 101 }, () => ({ lat: -13.508, lng: -71.981, accuracy: 5 }));
    const batchTooLarge = await requestJson(`${ctx.baseUrl}/api/tourist/location`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', points: tooMany })
    });
    assert.equal(batchTooLarge.status, 400);
  });

  it('7. Persistencia SQLite y endpoint /api/metrics sin exposición de coordenadas', async () => {
    await requestJson(`${ctx.baseUrl}/api/tourist/consent`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', authorized: true })
    });

    await requestJson(`${ctx.baseUrl}/api/tourist/location`, {
      method: 'POST',
      body: JSON.stringify({
        touristId: 'T-A1',
        points: [
          { lat: -13.5081, lng: -71.9815, accuracy: 8 },
          { lat: -13.5085, lng: -71.9819, accuracy: 6 }
        ]
      })
    });

    const sosRes = await requestJson(`${ctx.baseUrl}/api/sos`, {
      method: 'POST',
      body: JSON.stringify({
        touristId: 'T-A1',
        tourId: 'grupo-a',
        message: 'Prueba métricas SQLite',
        lat: -13.5085,
        lng: -71.9819
      })
    });
    assert.equal(sosRes.status, 201);

    const sosId = sosRes.body.alert.id;
    const attendRes = await requestJson(`${ctx.baseUrl}/api/sos/${encodeURIComponent(sosId)}/attend`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken),
      body: JSON.stringify({
        attendedBy: 'Técnico QA'
      })
    });
    assert.equal(attendRes.status, 200);

    const metricsRes = await requestJson(`${ctx.baseUrl}/api/metrics?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(metricsRes.status, 200);
    assert.equal(metricsRes.body.tourId, 'grupo-a');
    assert.ok(metricsRes.body.totalLocations >= 2);
    assert.equal(metricsRes.body.sos.total, 1);
    assert.equal(metricsRes.body.sos.atendida, 1);
    assert.equal(typeof metricsRes.body.sos.avgResponseSeconds, 'number');
    assert.ok(Array.isArray(metricsRes.body.recentEvents));
    for (const ev of metricsRes.body.recentEvents) {
      assert.equal(ev.lat, undefined);
      assert.equal(ev.lng, undefined);
    }
  });

  it('8. Autenticación de operadores: 401 sin token, 403 rol incorrecto, login/me/logout', async () => {
    const noAuthState = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`);
    assert.equal(noAuthState.status, 401);

    const noAuthMetrics = await requestJson(`${ctx.baseUrl}/api/metrics?role=reservas&tourId=grupo-a`);
    assert.equal(noAuthMetrics.status, 401);

    const wrongRole = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, {
      headers: authHeaders(ctx.resToken)
    });
    assert.equal(wrongRole.status, 403);

    const badLogin = await requestJson(`${ctx.baseUrl}/api/auth/login`, {
      method: 'POST',
      body: JSON.stringify({ username: 'tecnico', password: 'wrong' })
    });
    assert.equal(badLogin.status, 401);

    const meRes = await requestJson(`${ctx.baseUrl}/api/auth/me`, {
      headers: authHeaders(ctx.techToken)
    });
    assert.equal(meRes.status, 200);
    assert.equal(meRes.body.role, 'technician');

    const logoutRes = await requestJson(`${ctx.baseUrl}/api/auth/logout`, {
      method: 'POST',
      headers: authHeaders(ctx.techToken)
    });
    assert.equal(logoutRes.status, 200);

    const meAfterLogout = await requestJson(`${ctx.baseUrl}/api/auth/me`, {
      headers: authHeaders(ctx.techToken)
    });
    assert.equal(meAfterLogout.status, 401);
  });

  it('9. Escenario Plaza Regocijo: auditoría de login, mensaje de pasajero y aislamiento por grupos', async () => {
    // Turista T-A1 en Plaza Regocijo envía mensaje "No me ubico" junto con su ubicación
    await requestJson(`${ctx.baseUrl}/api/tourist/consent`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', authorized: true })
    });
    const msgRes = await requestJson(`${ctx.baseUrl}/api/tourist/message`, {
      method: 'POST',
      body: JSON.stringify({
        touristId: 'T-A1',
        lat: -13.5169,
        lng: -71.9799,
        accuracy: 7,
        message: 'No me ubico, estoy cerca de Plaza Regocijo y no encuentro al grupo'
      })
    });
    assert.equal(msgRes.status, 200);
    assert.equal(msgRes.body.lastMessage, 'No me ubico, estoy cerca de Plaza Regocijo y no encuentro al grupo');

    // Técnico de Grupo A inicia sesión (queda registrado)
    const loginGroupA = await requestJson(`${ctx.baseUrl}/api/auth/login`, {
      method: 'POST',
      body: JSON.stringify({ username: 'tecnico-a', password: 'CuscoTechA2026!' })
    });
    assert.equal(loginGroupA.status, 200);
    assert.equal(loginGroupA.body.tourId, 'grupo-a');
    const techAToken = loginGroupA.body.token;

    // Puede ver Grupo A (incluyendo Plaza Regocijo y el mensaje del pasajero)
    const stateA = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, {
      headers: authHeaders(techAToken)
    });
    assert.equal(stateA.status, 200);
    assert.equal(stateA.body.pickupPoint.id, 'plaza_regocijo');
    const tA1 = stateA.body.tourists.find((t) => t.id === 'T-A1');
    assert.equal(tA1.lastMessage, 'No me ubico, estoy cerca de Plaza Regocijo y no encuentro al grupo');
    assert.equal(tA1.lastLocation.lat, -13.5169);
    assert.ok(Array.isArray(stateA.body.authLogs) && stateA.body.authLogs.length >= 1);

    // No puede acceder a Grupo B (403)
    const deniedB = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-b`, {
      headers: authHeaders(techAToken)
    });
    assert.equal(deniedB.status, 403);

    // Auditoría /api/auth/logs contiene el inicio de sesión de tecnico-a
    const logsRes = await requestJson(`${ctx.baseUrl}/api/auth/logs?limit=10`, {
      headers: authHeaders(ctx.resToken)
    });
    assert.equal(logsRes.status, 200);
    assert.ok(logsRes.body.logs.some((l) => l.username === 'tecnico-a' && l.action === 'login_success'));
  });

  it('Mensajes normales: persistencia, privacidad por rol y atención de Reservas', async () => {
    const created = await requestJson(`${ctx.baseUrl}/api/tourist/message`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A2', message: 'Necesito ayuda con mi reserva', lat: -13.5082, lng: -71.9814, accuracy: 9 })
    });
    assert.equal(created.status, 200);
    const messageId = created.body.messageEvent.id;
    assert.equal(created.body.messageEvent.status, 'pendiente');

    const techState = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, { headers: authHeaders(ctx.techToken) });
    assert.equal(techState.status, 200);
    assert.equal(techState.body.messages[0].id, messageId);
    assert.equal(typeof techState.body.messages[0].lat, 'number');

    const reservasState = await requestJson(`${ctx.baseUrl}/api/state?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(reservasState.status, 200);
    assert.equal(reservasState.body.messages[0].id, messageId);
    assert.equal(reservasState.body.messages[0].lat, null);
    assert.equal(reservasState.body.messages[0].lng, null);

    const attended = await requestJson(`${ctx.baseUrl}/api/tourist/messages/${encodeURIComponent(messageId)}/attend`, {
      method: 'POST', headers: authHeaders(ctx.resToken), body: JSON.stringify({})
    });
    assert.equal(attended.status, 200);
    assert.equal(attended.body.message.status, 'atendida');
    assert.equal(attended.body.message.attendedBy, 'reservas');
    const updatedState = await requestJson(`${ctx.baseUrl}/api/state?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(updatedState.body.messages[0].status, 'atendida');

    const missing = await requestJson(`${ctx.baseUrl}/api/tourist/messages/MSG-INEXISTENTE/attend`, {
      method: 'POST', headers: authHeaders(ctx.resToken), body: JSON.stringify({})
    });
    assert.equal(missing.status, 404);
    const unauthenticated = await requestJson(`${ctx.baseUrl}/api/tourist/messages/${encodeURIComponent(messageId)}/attend`, {
      method: 'POST', body: JSON.stringify({})
    });
    assert.ok([401, 403].includes(unauthenticated.status));
  });

  it('Mensajes sin consentimiento no almacenan coordenadas; Reservas puede atender SOS', async () => {
    const created = await requestJson(`${ctx.baseUrl}/api/tourist/message`, {
      method: 'POST',
      body: JSON.stringify({ touristId: 'T-A1', message: 'Estoy perdido', lat: -13.5169, lng: -71.9799, accuracy: 5 })
    });
    assert.equal(created.status, 200);
    assert.equal(created.body.messageEvent.lat, null);
    assert.equal(created.body.messageEvent.lng, null);
    const techState = await requestJson(`${ctx.baseUrl}/api/state?role=technician&tourId=grupo-a`, { headers: authHeaders(ctx.techToken) });
    const message = techState.body.messages.find((item) => item.id === created.body.messageEvent.id && item.touristId === 'T-A1');
    assert.ok(message);
    assert.equal(message.lat, null);
    assert.equal(message.lng, null);

    const sos = await requestJson(`${ctx.baseUrl}/api/sos`, {
      method: 'POST', body: JSON.stringify({ touristId: 'T-A2', message: 'SOS de prueba', capturedAt: new Date().toISOString() })
    });
    assert.equal(sos.status, 201);
    const attended = await requestJson(`${ctx.baseUrl}/api/sos/${encodeURIComponent(sos.body.alert.id)}/attend`, {
      method: 'POST', headers: authHeaders(ctx.resToken), body: JSON.stringify({})
    });
    assert.equal(attended.status, 200);
    assert.equal(attended.body.alert.status, 'atendida');
    assert.equal(attended.body.alert.attendedBy, 'reservas');
  });

  it('10. Registros de reservas: creación multi turista, validación, aislamiento y consulta', async () => {
    const payload = {
      tourId: 'grupo-a', tourType: 'City Tour VR', schedule: '08:30', shift: 'M', hotel: 'Hotel Cusco', meetingPoint: 'Plaza de Armas', notes: 'Llegar 10 minutos antes',
      tourists: [
        { name: 'Ana Prueba', passportNumber: 'PX1001', phone: '+51999111222' },
        { name: 'Luis Prueba', passportNumber: 'PX1002' }
      ]
    };
    const created = await requestJson(`${ctx.baseUrl}/api/reservas/registros`, {
      method: 'POST', headers: authHeaders(ctx.resToken), body: JSON.stringify(payload)
    });
    assert.equal(created.status, 201);
    assert.match(created.body.reservation.id, /^RES-[0-9A-F]{6}$/);
    assert.equal(created.body.tourists.length, 2);
    assert.ok(created.body.tourists.every((t) => /^T-[0-9A-F]{6}$/.test(t.id)));
    assert.equal(created.body.tourists[0].isLead, true);
    assert.equal(created.body.tourists[1].isLead, false);
    assert.deepEqual(created.body.tourists.map((t) => t.passportNumber), ['PX1001', 'PX1002']);
    assert.equal(created.body.reservation.hotel, 'Hotel Cusco');
    assert.equal(created.body.reservation.notes, 'Llegar 10 minutos antes');

    const state = await requestJson(`${ctx.baseUrl}/api/state?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(state.status, 200);
    assert.equal(state.body.locationsAccessible, false);
    assert.equal(state.body.reservations.find((r) => r.id === created.body.reservation.id).notes, 'Llegar 10 minutos antes');
    const added = state.body.tourists.filter((t) => t.reservationId === created.body.reservation.id);
    assert.equal(added.length, 2);
    assert.ok(added.every((t) => t.lastLocation === undefined));
    assert.ok(added.every((t) => !('lat' in t) && !('lng' in t)));

    const records = await requestJson(`${ctx.baseUrl}/api/reservas/registros?tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(records.status, 200);
    assert.equal(records.body.reservations.find((r) => r.id === created.body.reservation.id).tourists.length, 2);
    assert.equal(records.body.reservations.find((r) => r.id === created.body.reservation.id).notes, 'Llegar 10 minutos antes');

    for (const invalid of [
      { ...payload, tourists: [{ name: 'Sin pasaporte' }] },
      { ...payload, tourists: [] },
      { ...payload, shift: 'X' },
      { ...payload, schedule: '25:70' },
      { ...payload, meetingPoint: undefined },
      { ...payload, meetingPoint: '   ' },
      { ...payload, notes: 'x'.repeat(501) }
    ]) {
      const response = await requestJson(`${ctx.baseUrl}/api/reservas/registros`, {
        method: 'POST', headers: authHeaders(ctx.resToken), body: JSON.stringify(invalid)
      });
      assert.equal(response.status, 400);
    }
    const denied = await requestJson(`${ctx.baseUrl}/api/reservas/registros`, {
      method: 'POST', headers: authHeaders(ctx.techToken), body: JSON.stringify(payload)
    });
    assert.equal(denied.status, 403);
  });

  it('11. Persistencia de reservas, incidencias y campos de tour tras reinicio SQLite', async () => {
    const payload = {
      tourId: 'grupo-a', tourType: 'City Tour VR', schedule: '09:15', shift: 'T', hotel: 'Hostal Prueba', meetingPoint: 'Plaza de Armas',
      tourists: [{ name: 'Reserva Persistente', passportNumber: 'PERSIST1' }, { name: 'Acompañante', passportNumber: 'PERSIST2' }]
    };
    const created = await requestJson(`${ctx.baseUrl}/api/reservas/registros`, {
      method: 'POST', headers: authHeaders(ctx.resToken), body: JSON.stringify(payload)
    });
    assert.equal(created.status, 201);
    const incidentRes = await requestJson(`${ctx.baseUrl}/api/incidents`, {
      method: 'POST', headers: authHeaders(ctx.techToken),
      body: JSON.stringify({ tourId: 'grupo-a', touristId: 'T-A1', note: 'Persistir incidencia' })
    });
    assert.equal(incidentRes.status, 201);

    await new Promise((resolve) => ctx.server.close(resolve));
    const server = createAppServer({ dataFile: ctx.dataFile });
    ctx.server = server;
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    ctx.baseUrl = `http://127.0.0.1:${server.address().port}`;
    ctx.resToken = await loginAs(ctx.baseUrl, 'reservas', 'CuscoRes2026!');

    const records = await requestJson(`${ctx.baseUrl}/api/reservas/registros?tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(records.status, 200);
    assert.ok(records.body.reservations.some((r) => r.id === created.body.reservation.id && r.tourists.length === 2 && r.notes === null));
    assert.ok(records.body.incidents.some((inc) => inc.id === incidentRes.body.incident.id));
    const state = await requestJson(`${ctx.baseUrl}/api/state?role=reservas&tourId=grupo-a`, { headers: authHeaders(ctx.resToken) });
    assert.equal(state.status, 200);
    assert.equal(state.body.tour.tourName, 'City Tour VR');
    assert.equal(state.body.tour.groupLabel, 'Grupo A');
    assert.equal(typeof state.body.tour.checkpoints, 'object');
  });

  it('12. Autoregistro público, límites, validación y pasaporte enmascarado para Turista', async () => {
    const payload = {
      tourId: 'grupo-a', tourType: 'City Tour VR', schedule: '08:30', shift: 'M', hotel: 'Hotel Cusco', meetingPoint: 'Plaza de Armas', notes: 'Reserva public',
      tourists: [{ name: 'Titular Público', passportNumber: 'PUBLIC9876' }, { name: 'Acompañante Público', passportNumber: 'PUBLIC9877' }]
    };
    const created = await requestJson(`${ctx.baseUrl}/api/public/reservas/registros`, { method: 'POST', body: JSON.stringify(payload) });
    assert.equal(created.status, 201);
    assert.equal(created.body.tourists.length, 2);
    assert.equal(created.body.reservation.createdBy, 'autoregistro');
    assert.equal(created.body.reservation.meetingPoint, 'Plaza de Armas');
    assert.equal(created.body.reservation.notes, 'Reserva public');

    const badSchedule = await requestJson(`${ctx.baseUrl}/api/public/reservas/registros`, {
      method: 'POST', body: JSON.stringify({ ...payload, schedule: '25:61' })
    });
    assert.equal(badSchedule.status, 400);
    const duplicatePassport = await requestJson(`${ctx.baseUrl}/api/public/reservas/registros`, {
      method: 'POST', body: JSON.stringify({ ...payload, tourists: [
        { name: 'Uno', passportNumber: 'DUP123' }, { name: 'Dos', passportNumber: 'dup123' }
      ] })
    });
    assert.equal(duplicatePassport.status, 400);

    const noTokenRecords = await requestJson(`${ctx.baseUrl}/api/reservas/registros`);
    assert.equal(noTokenRecords.status, 401);
    const touristState = await requestJson(`${ctx.baseUrl}/api/state?role=tourist&touristId=${encodeURIComponent(created.body.tourists[0].id)}`);
    assert.equal(touristState.status, 200);
    assert.ok(touristState.body.tourist.passportNumber.startsWith('••••'));
    assert.ok(!JSON.stringify(touristState.body).includes('PUBLIC9876'));
    assert.equal('reservations' in touristState.body, false);
    assert.equal('incidents' in touristState.body, false);

    const rateHeaders = { 'x-forwarded-for': '198.51.100.42' };
    const request = () => requestJson(`${ctx.baseUrl}/api/public/reservas/registros`, {
      method: 'POST', headers: rateHeaders, body: JSON.stringify(payload)
    });
    for (let i = 0; i < 5; i++) assert.equal((await request()).status, 201);
    const limited = await fetch(`${ctx.baseUrl}/api/public/reservas/registros`, {
      method: 'POST', headers: { 'Content-Type': 'application/json', ...rateHeaders }, body: JSON.stringify(payload)
    });
    assert.equal(limited.status, 429);
    assert.ok(Number(limited.headers.get('retry-after')) > 0);
  });
});
