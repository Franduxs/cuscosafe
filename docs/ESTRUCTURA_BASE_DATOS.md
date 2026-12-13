# Estructura de la base de datos — CuscoSafe

- **Motor:** SQLite 3.45.1
- **Archivo:** `/home/ubuntu/cuscosafe-web/data/cuscosafe.db` (servidor Oracle)
- **Modo:** WAL (`journal_mode=wal`), `synchronous=NORMAL`, `foreign_keys=ON`
- **Origen:** esquema real leído con `sqlite3 .schema` y `PRAGMA table_info` el 2026-12-12, contrastado con `web/db.js`.
- **Convenciones:** fechas y horas en texto ISO-8601 UTC; booleanos como `INTEGER` 0/1; coordenadas como `REAL`; estructuras variables guardadas como JSON en columnas `TEXT` (sufijo `_json`).
- **Integridad:** no hay claves foráneas declaradas (`PRAGMA foreign_key_list` vacío). Las relaciones se validan en la aplicación mediante los campos `*_id`.

## Diagrama de relaciones

```mermaid
erDiagram
  tours ||--o{ tourists : "tour_id"
  tours ||--o{ reservations : "tour_id"
  reservations ||--o{ tourists : "reservation_id"
  tours ||--o{ incidents : "tour_id"
  tourists ||--o{ incidents : "tourist_id"
  tourists ||--o{ locations_history : "tourist_id"
  tours ||--o{ locations_history : "tour_id"
  tourists ||--o{ sos_events : "tourist_id"
  tours ||--o{ sos_events : "tour_id"
  tourists ||--o{ tourist_messages : "tourist_id"
  tours ||--o{ tourist_messages : "tour_id"
  tours ||--o{ schedules : "tour_id"
  tours ||--o{ exceptional_access_logs : "tour_id"
  tours ||--o{ operator_sessions : "tour_id (lógico)"
```

## Resumen de tablas

El esquema contiene **11 tablas de aplicación + `sqlite_sequence`**.

| Tabla | Filas actuales | Función |
|---|---:|---|
| `tours` | — | Grupos operativos y estado del tour |
| `tourists` | — | Turistas, consentimiento y pertenencia a reserva |
| `reservations` | — | Reservas multi-turista (punto de encuentro y observaciones) |
| `incidents` | — | Separaciones y reincorporaciones |
| `locations_history` | — | Historial de ubicaciones autorizadas |
| `sos_events` | — | Solicitudes SOS y su atención |
| `tourist_messages` | — | Mensajes normales de pasajeros y su atención |
| `schedules` | — | Horarios por complejo (tabla heredada, sin uso en los flujos actuales) |
| `exceptional_access_logs` | — | Auditoría del acceso excepcional de Reservas |
| `operator_sessions` | — | Sesiones y tokens de operadores |
| `auth_audit_logs` | — | Auditoría de inicio y cierre de sesión |
| `sqlite_sequence` | — | Interna de SQLite para `AUTOINCREMENT` |

Conteos de filas no actualizados en esta revisión; se muestran como —

## Detalle de columnas

### `tours`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | TEXT | No | — | PK. Identificador del grupo (`grupo-a`, `grupo-b`). |
| `name` | TEXT | No | — | Nombre operativo del tour. |
| `tour_name` | TEXT | Sí | — | Nombre comercial del tour (migración). |
| `group_label` | TEXT | Sí | — | Etiqueta del grupo (migración). |
| `technician_name` | TEXT | No | — | Técnico acompañante. |
| `guide_name` | TEXT | Sí | — | Guía (migración). |
| `status` | TEXT | No | — | `activo` o `finalizado`. |
| `started_at` | TEXT | Sí | — | Inicio del tour (migración). |
| `finished_at` | TEXT | Sí | — | Fin del tour (migración). |
| `current_point_id` | TEXT | Sí | — | Complejo actual (migración). |
| `checkpoints_json` | TEXT | Sí | — | JSON `{puntoId: {arrivalAt, departureAt}}` (migración). |
| `exceptional_access_json` | TEXT | No | — | JSON del acceso excepcional de Reservas. |
| `created_at` | TEXT | Sí | — | Creación. |
| `updated_at` | TEXT | Sí | — | Última actualización. |

### `tourists`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | TEXT | No | — | PK (`T-XXXXXX`). |
| `tour_id` | TEXT | No | — | Grupo al que pertenece (`tours.id`). |
| `reservation_id` | TEXT | Sí | — | Reserva asociada (`reservations.id`); nulo si es turista base. |
| `name` | TEXT | No | — | Nombre completo. |
| `passport_number` | TEXT | Sí | — | Pasaporte; en la vista Turista se devuelve enmascarado. |
| `phone` | TEXT | Sí | — | Teléfono opcional. |
| `is_lead` | INTEGER | No | 0 | 1 = titular de la reserva; 0 = acompañante. |
| `consent_authorized` | INTEGER | No | 0 | 1 = autorizó compartir ubicación. |
| `consent_updated_at` | TEXT | Sí | — | Último cambio de consentimiento. |
| `last_location_json` | TEXT | Sí | — | Última ubicación autorizada en JSON. |
| `last_message` | TEXT | Sí | — | Último mensaje de desorientación. |
| `last_message_at` | TEXT | Sí | — | Fecha del último mensaje. |

### `reservations`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | TEXT | No | — | PK (`RES-XXXXXX`). |
| `tour_id` | TEXT | No | — | Grupo operativo (`tours.id`). |
| `tour_type` | TEXT | No | — | Tipo de tour (1–120 caracteres). |
| `schedule` | TEXT | Sí | — | Horario `HH:mm` (00:00–23:59). |
| `shift` | TEXT | No | — | Turno: `M` (mañana) o `T` (tarde). |
| `hotel` | TEXT | Sí | — | Hotel o alojamiento. |
| `meeting_point` | TEXT | Sí | — | Punto de encuentro; la API lo exige (1–160) aunque la columna admita nulo por compatibilidad. |
| `notes` | TEXT | Sí | — | Observaciones opcionales por reserva (máx. 500). |
| `status` | TEXT | No | `activa` | Estado de la reserva. |
| `created_by` | TEXT | Sí | — | Usuario operador o `autoregistro`. |
| `created_at` | TEXT | No | — | Creación. |
| `updated_at` | TEXT | Sí | — | Última actualización. |

### `incidents`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | TEXT | No | — | PK (`INC-XXXXXX`). |
| `tour_id` | TEXT | No | — | Grupo (`tours.id`). |
| `tourist_id` | TEXT | No | — | Turista separado (`tourists.id`). |
| `tourist_name` | TEXT | Sí | — | Nombre desnormalizado para listados. |
| `status` | TEXT | No | — | `abierta`, `escalada_reservas` o `reincorporado`. |
| `current_step` | TEXT | Sí | — | Paso actual; inicia en `detectada`. |
| `guide_with_group` | INTEGER | No | 1 | 1 = guía con el grupo; 0 = no. |
| `notes` | TEXT | Sí | — | Notas del incidente. |
| `created_at` | TEXT | No | — | Apertura. |
| `updated_at` | TEXT | Sí | — | Última actualización. |
| `reincorporated_at` | TEXT | Sí | — | Reincorporación al grupo. |
| `steps_json` | TEXT | Sí | — | JSON con la secuencia de pasos y notas. |

### `locations_history`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | INTEGER | No | AUTOINCREMENT | PK. |
| `tourist_id` | TEXT | No | — | Turista (`tourists.id`). |
| `tour_id` | TEXT | No | — | Grupo (`tours.id`). |
| `lat` | REAL | No | — | Latitud. |
| `lng` | REAL | No | — | Longitud. |
| `accuracy` | REAL | Sí | — | Precisión en metros. |
| `captured_at` | TEXT | No | — | Hora del dispositivo. |
| `received_at` | TEXT | No | — | Hora del servidor. |
| `source` | TEXT | Sí | — | Origen de la captura (GPS, red, etc.). |
| `message` | TEXT | Sí | — | Mensaje asociado a la captura. |

### `sos_events`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | TEXT | No | — | PK (`SOS-XXXXXX`). |
| `tour_id` | TEXT | No | — | Grupo (`tours.id`). |
| `tourist_id` | TEXT | No | — | Turista (`tourists.id`). |
| `tourist_name` | TEXT | Sí | — | Nombre desnormalizado. |
| `message` | TEXT | Sí | — | Texto de la solicitud. |
| `status` | TEXT | No | — | `pendiente_envio`, `enviada_recibida` o `atendida`. |
| `created_at` | TEXT | No | — | Creación. |
| `received_at` | TEXT | Sí | — | Recepción en el servidor. |
| `attended_at` | TEXT | Sí | — | Atención. |
| `attended_by` | TEXT | Sí | — | Operador que atendió. |
| `lat` | REAL | Sí | — | Latitud al solicitar. |
| `lng` | REAL | Sí | — | Longitud al solicitar. |
| `extra_json` | TEXT | Sí | — | Datos adicionales (por ejemplo, offline). |

### `tourist_messages`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | TEXT | No | — | PK (`MSG-XXXXXX`). |
| `tour_id` | TEXT | No | — | Grupo operativo. |
| `tourist_id` | TEXT | No | — | Turista emisor. |
| `tourist_name` | TEXT | Sí | — | Nombre desnormalizado para listados. |
| `message` | TEXT | No | — | Texto del mensaje. |
| `status` | TEXT | No | `pendiente` | Estado pendiente o atendida. |
| `created_at` | TEXT | No | — | Hora de envío/captura. |
| `received_at` | TEXT | No | — | Recepción en servidor. |
| `attended_at` | TEXT | Sí | — | Hora de atención. |
| `attended_by` | TEXT | Sí | — | Operador que atendió. |
| `lat`, `lng` | REAL | Sí | — | Coordenadas solo cuando hay consentimiento. |
| `accuracy` | REAL | Sí | — | Precisión autorizada. |
| `was_offline_captured` | INTEGER | No | 0 | Indicador de captura offline. |
| `extra_json` | TEXT | Sí | — | Datos adicionales. |
### `schedules`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | TEXT | No | — | PK. |
| `tour_id` | TEXT | No | — | Grupo (`tours.id`). |
| `title` | TEXT | No | — | Título del horario. |
| `complex_name` | TEXT | Sí | — | Complejo asociado. |
| `scheduled_at` | TEXT | No | — | Fecha y hora programada. |
| `status` | TEXT | No | — | Estado del horario. |
| `created_by` | TEXT | Sí | — | Operador que lo creó. |
| `updated_at` | TEXT | Sí | — | Última actualización. |

> Tabla heredada de una versión anterior; los flujos actuales guardan los horarios por complejo en `tours.checkpoints_json`. Se conserva por compatibilidad.

### `exceptional_access_logs`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | INTEGER | No | AUTOINCREMENT | PK. |
| `tour_id` | TEXT | No | — | Grupo (`tours.id`). |
| `action` | TEXT | No | — | Acción registrada (habilitar/finalizar acceso). |
| `actor` | TEXT | Sí | — | Operador que la ejecutó. |
| `reason` | TEXT | Sí | — | Motivo o incidencia vinculada. |
| `created_at` | TEXT | No | — | Fecha de la acción. |
| `extra_json` | TEXT | Sí | — | Datos adicionales. |

### `operator_sessions`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `token` | TEXT | No | — | PK; token de sesión. |
| `username` | TEXT | No | — | Usuario operador. |
| `role` | TEXT | No | — | Rol (`technician` o `reservas`). |
| `tour_id` | TEXT | Sí | — | Grupo asignado (relación lógica con `tours.id`). |
| `created_at` | TEXT | No | — | Inicio de sesión. |
| `expires_at` | TEXT | No | — | Caducidad. |

### `auth_audit_logs`

| Columna | Tipo | Nulo | Defecto | Descripción |
|---|---|---|---|---|
| `id` | INTEGER | No | AUTOINCREMENT | PK. |
| `username` | TEXT | Sí | — | Usuario. |
| `role` | TEXT | Sí | — | Rol. |
| `action` | TEXT | No | — | Acción (`login_success`, `login_failure`, `logout`, etc.). |
| `ip` | TEXT | Sí | — | IP del cliente. |
| `user_agent` | TEXT | Sí | — | Agente de usuario. |
| `created_at` | TEXT | No | — | Fecha. |

### `sqlite_sequence`

Tabla interna de SQLite para llevar el último valor de las columnas `INTEGER PRIMARY KEY AUTOINCREMENT`. No se manipula manualmente.

## Índices

| Índice | Tabla | Columnas |
|---|---|---|
| `idx_reservations_tour_id` | `reservations` | `tour_id` |
| `idx_incidents_tour_id` | `incidents` | `tour_id` |
| `idx_incidents_tourist_id` | `incidents` | `tourist_id` |
| `idx_locations_tour_id` | `locations_history` | `tour_id` |
| `idx_locations_tourist_id` | `locations_history` | `tourist_id` |
| `idx_sos_tour_id` | `sos_events` | `tour_id` |
| `idx_auth_audit_created` | `auth_audit_logs` | `id DESC` |

## Consultas útiles (solo lectura)

```powershell
# Reservas con observaciones y punto de encuentro
ssh -i C:\Users\User\.ssh\oracle_key.key ubuntu@129.153.230.64 "sqlite3 -readonly /home/ubuntu/cuscosafe-web/data/cuscosafe.db 'SELECT id, tour_type, schedule, shift, hotel, meeting_point, notes, created_at FROM reservations ORDER BY created_at DESC LIMIT 20;'"

# Reservas con sus turistas
ssh -i C:\Users\User\.ssh\oracle_key.key ubuntu@129.153.230.64 "sqlite3 -readonly /home/ubuntu/cuscosafe-web/data/cuscosafe.db 'SELECT r.id, r.meeting_point, r.notes, t.name, t.passport_number, t.is_lead FROM reservations r JOIN tourists t ON t.reservation_id = r.id ORDER BY r.created_at DESC LIMIT 20;'"

# Esquema completo
ssh -i C:\Users\User\.ssh\oracle_key.key ubuntu@129.153.230.64 "sqlite3 -readonly /home/ubuntu/cuscosafe-web/data/cuscosafe.db '.schema'"
```

Para abrir una sesión interactiva de solo lectura:

```bash
ssh -i C:\Users\User\.ssh\oracle_key.key ubuntu@129.153.230.64
sqlite3 -readonly /home/ubuntu/cuscosafe-web/data/cuscosafe.db
```

## Notas de mantenimiento

- La base usa WAL: existen `cuscosafe.db-wal` y `cuscosafe.db-shm`. Un respaldo completo debe incluir los tres archivos o hacerse con la base cerrada.
- Respaldo previo al despliegue v19: `/home/ubuntu/cuscosafe-backups/20261212-v19` (archivos, base, WAL y SHM).
- El esquema evoluciona con `ensureColumn(...)` en `web/db.js`, que añade columnas faltantes con `ALTER TABLE`; por eso el orden físico puede mostrar columnas nuevas al final.
- No se deben escribir credenciales ni tokens en documentos; los tokens de `operator_sessions` son datos vivos y no se copian aquí.
