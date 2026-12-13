# CuscoSafe — Arquitectura y Operación

Documentación técnica del sistema **CuscoSafe** (monitoreo turístico, alertas SOS, gestión de horarios de complejos arqueológicos y acceso excepcional).

> Ver también: [Diagramas y Procesos (Mermaid)](./DIAGRAMAS_Y_PROCESOS.md)

---

## 1. Arquitectura General

CuscoSafe opera con una arquitectura híbrida **offline-first** compuesta por:

1. **Backend Web/API (Node.js ESM + SQLite):**
   - Servidor HTTP/REST y archivos estáticos en `web/server.js`.
   - Persistencia transaccional en SQLite (`node:sqlite` / `DatabaseSync`) en `web/db.js`, con cero dependencias npm externas.
   - Desplegado en **Oracle Cloud VM** bajo proceso `pm2` (`cuscosafe-web`).

2. **Web / PWA (`web/public/`):**
   - Interfaz web ligera con soporte PWA para operación desde navegador móvil o escritorio.
   - Consume la misma API REST (`/api/*`) que la app móvil.

3. **App Móvil Flutter (`lib/`):**
   - Cliente multiplataforma (Android) con persistencia local y cola de sincronización offline (`SyncDispatcher`).
   - Comunicación con Oracle mediante `CuscoSafeApiClient` (`lib/core/network/cuscosafe_api_client.dart`).
   - Indicador visual de estado y métricas en `OracleSyncBanner` (`lib/core/widgets/oracle_sync_banner.dart`).

4. **Roles del Sistema (3 roles oficiales):**
   - **Turista:** Envío de ubicación GPS, estado de batería/consentimiento y botón de auxilio SOS.
   - **Técnico:** Monitoreo en mapa en tiempo real, atención de alertas SOS y gestión de incidentes.
   - **Reservas:** Control de horarios en los **8 complejos oficiales**, habilitación de acceso excepcional y aislamiento estricto de datos de monitoreo técnico.

5. **8 Complejos Oficiales de CuscoSafe:**
   - Sacsayhuamán, Qenqo, Puka Pukara, Tambomachay, Ollantaytambo, Pisac, Chinchero y Moray.

---

## 2. Esquema Completo de SQLite (`web/db.js`)

La base de datos se inicializa con `PRAGMA journal_mode = WAL;` y `PRAGMA foreign_keys = ON;` para concurrencia segura y rendimiento de lectura/escritura.

### Tablas Principales

| Tabla | Propósito | Campos Clave |
| :--- | :--- | :--- |
| `tours` | Catálogo, grupo operativo y estado de tours | `id`, `name`, `tour_name`, `group_label`, `guide_name`, `technician_name`, `started_at`, `finished_at`, `current_point_id`, `checkpoints_json`, `status` |
| `reservations` | Reservas comerciales con turno aparte del grupo operativo | `id`, `tour_id`, `tour_type`, `schedule`, `shift`, `hotel`, `meeting_point` (obligatorio, 1-160), `notes` (opcional, hasta 500), `status`, `created_by`, `created_at`, `updated_at` |
| `tourists` | Turistas asociados a un tour y opcionalmente a una reserva | `id`, `tour_id`, `reservation_id`, `name`, `passport_number`, `phone`, `is_lead`, `consent_authorized`, `last_location_json` |
| `incidents` | Seguimiento de separación y reincorporación de turistas | `id`, `tour_id`, `tourist_id`, `status`, `current_step`, `guide_with_group`, `notes`, `steps_json`, fechas |
| `locations_history` | Historial de coordenadas GPS reportadas | `id`, `tour_id`, `tourist_id`, `lat`, `lng`, `accuracy`, `captured_at`, `received_at` |
| `sos_events` | Eventos de emergencia SOS y su atención | `id`, `tour_id`, `user_id`, `lat`, `lng`, `status`, `attended_by`, `created_at` |
| `schedules` | Horarios de ingreso/salida en los 8 complejos | `id`, `tour_id`, `complex_name`, `scheduled_time`, `status`, `updated_at` |
| `exceptional_access_logs` | Auditoría de habilitación de acceso excepcional | `id`, `tour_id`, `enabled`, `reason`, `authorized_by`, `created_at` |

### Migración desde JSON
- Al arrancar `web/db.js`, si la base SQLite está vacía y existe un archivo de estado JSON heredado, se ejecuta una migración idempotente hacia las tablas SQLite dentro de una transacción, preservando tours, turistas, ubicaciones, SOS y horarios previos.

---

## 3. Endpoints de la API y Reglas de Aislamiento

### Endpoints Principales (`web/server.js`)

- `GET /api/state?role=<rol>&tourId=<id>`:
  - Retorna el estado consolidado del tour solicitado según el rol.
- `GET /api/metrics?role=<rol>&tourId=<id>`:
  - Retorna métricas operativas (`activeTours`, `touristsCount`, `locationsCount`, `activeSos`, `openIncidents`).
- `POST /api/locations`:
  - Registra un punto GPS de un turista (`tourId`, `userId`, `lat`, `lng`, `accuracyMeters`, `batteryLevel`).
- `POST /api/sos`:
  - Dispara o actualiza una alerta SOS.
- `POST /api/schedules`:
  - Registra o actualiza horarios de los 8 complejos oficiales.
- `POST /api/exceptional-access`:
  - Habilita o deshabilita el acceso excepcional para un tour.
- `POST /api/reservas/registros`:
  - Registra una reserva para el grupo operativo elegido y de 1 a 20 turistas; el primero queda como titular (`is_lead`). Valida pasaportes únicos por reserva, horario `HH:mm` y turno `M` o `T`.
- `POST /api/public/reservas/registros`:
  - Permite el autoregistro de turistas sin autenticación con las mismas validaciones y respuesta `201`; `created_by` se fija a `autoregistro`. Limita por cliente a 5 solicitudes por minuto y 30 por hora en memoria, responde `429` con `Retry-After` y elimina ventanas expiradas.
- `POST /api/reservas/registros/:id/tourists` y `GET /api/reservas/registros?tourId=<id>`:
  - Agrega acompañantes y consulta las reservas, turistas anidados e incidencias del grupo. Los turnos de mañana/tarde son independientes de los grupos `grupo-a`/`grupo-b`.

### Reglas de Aislamiento de `Reservas`
- El rol **Reservas** tiene acceso a horarios de complejos, incidentes de reserva y control de acceso excepcional.
- No expone telemetría granular ni acciones operativas exclusivas del rol **Técnico** (como atención directa de alertas SOS en mapa de campo).
- La vista de registros incluye datos de reserva y turistas, junto con incidencias; las coordenadas siguen ocultas salvo el acceso excepcional existente.
- El estado público del rol Turista ofrece solo el catálogo básico de tours y la ficha activa; el pasaporte aparece enmascarado (`••••` o `••••` más los últimos cuatro caracteres), sin exponer colecciones de reservas ni incidencias.
- El formulario de registro se muestra en un panel inline dentro de Reservas; Turista ya no muestra el formulario.

---

## 4. App Flutter (`lib/`)

- **`CuscoSafeApiClient` (`lib/core/network/cuscosafe_api_client.dart`):**
  - Cliente HTTP centralizado para `/api/state`, `/api/metrics`, `/api/locations`, `/api/sos`, `/api/schedules` y `/api/exceptional-access`.
- **`SyncDispatcher`:**
  - Cola local de eventos generados sin conexión que se reintentan automáticamente al recuperar conectividad con Oracle.
- **`OracleSyncBanner` (`lib/core/widgets/oracle_sync_banner.dart`):**
  - Banner sobrio que muestra estado de conexión (`Conectado a Oracle` / `Modo offline local`), conteo de pendientes, botón de sincronización manual y chips de métricas (`/api/metrics`).

---

## 5. Pruebas Automatizadas y Despliegue en Oracle

### Pruebas
- **Backend Node.js:**
  ```bash
  node --check web/server.js web/db.js
  node --test
  ```
- **Pruebas E2E Android / API:**
  ```bash
  python android_e2e_test.py
  ```
- **App Flutter:**
  ```bash
  flutter analyze
  flutter test
  ```

### Despliegue en Oracle Cloud VM
1. Sincronizar cambios en el repositorio dentro de la VM.
2. Verificar sintaxis y pruebas (`node --test`).
3. Reiniciar el servicio con PM2:
   ```bash
   pm2 restart cuscosafe-web
   ```

## Mensajes de pasajeros y permisos

La tabla `tourist_messages` conserva mensajes normales, estado, tiempos de envío/recepción/atención y operador. POST /api/tourist/message crea el evento pendiente; POST /api/tourist/messages/:id/attend y POST /api/sos/:id/attend permiten a Técnico y Reservas registrar la atención. Reservas recibe coordenadas únicamente con acceso excepcional activo; por defecto se mantienen restringidas.
