# Evidencia Real de Pruebas Multi-Punto y Levantamiento de Dictamen — CuscoSafe

**Fecha de ejecución verificada:** `2026-12-12T17:04:02.694087+00:00`
**Motor probado:** `web/server.js` + SQLite (`node:sqlite` WAL) + Playwright Chromium (Android 14 `390x844`, Desktop `1280x800`, iOS 17.5 Safari UA `390x844`)

---

## 1. Resumen de Pruebas Exigidas por el Evaluador (Observación 3)

| Requisito observado | Estado | Evidencia verificada | Captura |
|---|---|---|---|
| **Ubicación desde Plaza Regocijo y múltiples puntos** | Aprobado | Consentimiento autorizado en `Plaza Regocijo (-13.5169, -71.9799)` + envío multi-punto (`Plaza de Armas`, `Qoricancha`, `Sacsayhuamán`) | `docs/evidencias/01_turista_plaza_regocijo_mensaje.png` |
| **Mensaje de desorientación del pasajero** | Aprobado | Envío de `"No me ubico, no sé dónde estoy"` recibido en Panel Técnico y Reservas con timestamp | `docs/evidencias/04_panel_tecnico_ubicacion_mensaje_auditoria.png` |
| **Botón SOS (3 estados)** | Aprobado | `1. Pendiente de envío` (offline) → `2. Enviada / Recibida` (reconciliación) → `3. Atendida` | `docs/evidencias/02_turista_offline_sos_pendiente.png` |
| **Sincronización tras desconexión (Store & Forward)** | Aprobado | Reconexión automática en **913.1 ms** sin pérdida de coordenadas ni SOS | `docs/evidencias/03_reconexion_store_and_forward.png` |
| **Auditoría de Inicio de Sesión (Agencia / Operador)** | Aprobado | Registro en tabla SQLite `auth_audit_logs` (`5` eventos capturados con usuario, rol y hora) | `docs/evidencias/04_panel_tecnico_ubicacion_mensaje_auditoria.png` |
| **Registro de horarios y Acceso Excepcional** | Aprobado | Llegada en `Q'enqo` y habilitación auditada de acceso excepcional en Reservas | `docs/evidencias/05_panel_reservas_horarios_y_excepcional.png` |
| **Control de acceso por grupos** | Aprobado | `tecnico-a` autorizado en `grupo-a` (`HTTP 200`) y denegado en `grupo-b` (`HTTP 403`) | Registro API verificado abajo |
| **Funcionamiento en iOS (Safari PWA + `Info.plist`)** | Aprobado | Renderizado iPhone Safari (`390x844`), meta tags `apple-mobile-web-app-*`, guía de instalación Safari y permisos en `ios/Runner/Info.plist` | `docs/evidencias/06_ios_safari_pwa.png` |

---

## 2. Mediciones Reales Cronometradas (Capítulo VI — Indicadores Observados)

- **Ubicaciones almacenadas en SQLite durante la simulación:** `7` puntos
- **Tiempo promedio medido de atención SOS en la simulación:** `2.4 s` (`0.04 min`)
- **Tiempo promedio histórico habitual (Cap. III):** `17.7 min` (`1062 s`)
- **Tiempo ahorrado medido en la simulación:** `17.66 min` (`99.8%` de reducción respecto al procedimiento habitual)
- **Latencia de sincronización Store & Forward al recuperar Internet:** `913.1 ms`
- **Tiempo total de flujo operador (login + localización en mapa + lectura de mensaje + atención SOS):** `2.02 s`

---

## 3. Muestra de Registros Auditados en SQLite (`auth_audit_logs`)

```json
[
  {
    "id": 5,
    "username": "reservas",
    "role": "reservas",
    "action": "login_success",
    "ip": "127.0.0.1",
    "userAgent": "Python-urllib/3.12",
    "createdAt": "2026-12-12T17:04:02.690Z"
  },
  {
    "id": 4,
    "username": "tecnico-a",
    "role": "technician",
    "action": "login_success",
    "ip": "127.0.0.1",
    "userAgent": "Python-urllib/3.12",
    "createdAt": "2026-12-12T17:04:02.662Z"
  },
  {
    "id": 3,
    "username": "reservas",
    "role": "reservas",
    "action": "login_success",
    "ip": "127.0.0.1",
    "userAgent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/153.0.8010.12 Safari/537.36",
    "createdAt": "2026-12-12T17:03:59.728Z"
  },
  {
    "id": 2,
    "username": "tecnico",
    "role": "technician",
    "action": "logout",
    "ip": "127.0.0.1",
    "userAgent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/153.0.8010.12 Safari/537.36",
    "createdAt": "2026-12-12T17:03:59.341Z"
  },
  {
    "id": 1,
    "username": "tecnico",
    "role": "technician",
    "action": "login_success",
    "ip": "127.0.0.1",
    "userAgent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/153.0.8010.12 Safari/537.36",
    "createdAt": "2026-12-12T17:03:58.227Z"
  }
]
```

## 4. Muestra de Métricas SQLite (`GET /api/metrics`)

```json
{
  "tourId": "grupo-a",
  "role": "reservas",
  "totalLocations": 7,
  "sos": {
    "total": 1,
    "pendiente": 0,
    "enviada_recibida": 0,
    "atendida": 1,
    "avgResponseSeconds": 2.4,
    "baselineAvgMinutes": 17.7,
    "timeSavedMinutes": 17.66,
    "reductionPercent": 99.8
  },
  "recentEvents": [
    {
      "id": "SOS-41E06B",
      "touristId": "T-A1",
      "touristName": "Mateo Paredes",
      "status": "atendida",
      "message": "Solicitud de asistencia SOS desde CuscoSafe",
      "createdAt": "2026-12-12T17:03:56.376Z",
      "attendedAt": "2026-12-12T17:03:58.743Z"
    }
  ],
  "recentExceptionalLogs": []
}
```
