# Diagramas y Procesos de CuscoSafe

Este documento resume visualmente la arquitectura, el modelo de datos y los flujos operativos principales de CuscoSafe.

---

## 1. Arquitectura General y Despliegue

```mermaid
flowchart TD
    subgraph Clientes
        App["App Flutter Android (Turista)"]
        PWA["Web / PWA cuscosafe-v13 (Turista / Técnico / Reservas)"]
    end

    subgraph Edge["Proxy Inverso"]
        Caddy["Caddy HTTPS (franduxs-bot.xyz/cuscosafe/)"]
    end

    subgraph Backend["Servidor Node.js"]
        Node["cuscosafe-web (PM2 + Express/HTTP)"]
        DB["SQLite (cuscosafe.db en modo WAL)"]
    end

    subgraph CI["Integración Continua"]
        GHA["GitHub Actions CI (node --check / node --test)"]
    end

    App <-->|"HTTPS / JSON"| Caddy
    PWA <-->|"HTTPS / JSON"| Caddy
    Caddy <-->|"Proxy local"| Node
    Node <-->|"node:sqlite (WAL)"| DB
    GHA -->|"Valida commits y PRs"| Node
```

---

## 2. Modelo Entidad-Relación SQLite (`cuscosafe.db`)

```mermaid
erDiagram
    TOURS ||--o{ RESERVATIONS : "organiza"
    RESERVATIONS ||--o{ TOURISTS : "registra"
    TOURS ||--o{ TOURISTS : "agrupa"
    TOURS ||--o{ INCIDENTS : "registra"
    TOURISTS ||--o{ INCIDENTS : "reporta"
    TOURISTS ||--o{ LOCATIONS_HISTORY : "registra"
    TOURISTS ||--o{ SOS_EVENTS : "emite"
    TOURS ||--o{ SCHEDULES : "programa"
    TOURS ||--o{ EXCEPTIONAL_ACCESS_LOGS : "audita"

    TOURS {
        string id PK
        string name
        string tour_name
        string group_label
        string guide_name
        string started_at
        string finished_at
        string current_point_id
        string checkpoints_json
        string status
    }

    TOURISTS {
        string id PK
        string tour_id FK
        string reservation_id FK
        string name
        string passport_number
        string phone
        boolean is_lead
        boolean consent_authorized
    }

    RESERVATIONS {
        string id PK
        string tour_id FK
        string tour_type
        string schedule
        string shift
        string hotel
        string meeting_point
        string status
        string created_by
        string created_at
        string updated_at
    }

    INCIDENTS {
        string id PK
        string tour_id FK
        string tourist_id FK
        string tourist_name
        string status
        string current_step
        boolean guide_with_group
        string notes
        string created_at
        string updated_at
        string reincorporated_at
        string steps_json
    }

    LOCATIONS_HISTORY {
        int id PK
        int tourist_id FK
        float lat
        float lng
        float accuracy
        string recorded_at
        string synced_at
    }

    SOS_EVENTS {
        int id PK
        int tourist_id FK
        string status
        float lat
        float lng
        string triggered_at
        string received_at
        string attended_at
    }

    SCHEDULES {
        int id PK
        int tour_id FK
        string activity_name
        string scheduled_time
        string notes
    }

    EXCEPTIONAL_ACCESS_LOGS {
        int id PK
        int tour_id FK
        string actor_role
        string actor_name
        string reason
        string accessed_at
    }
```

---

## 3. Proceso Turista (Consentimiento, Rastreo GPS, Store & Forward y Cierre)

```mermaid
sequenceDiagram
    actor T as Turista
    participant App as App / PWA
    participant Local as SQLite Local (Offline Queue)
    participant API as Backend cuscosafe-web

    T->>App: Inicia sesión en tour y otorga consentimiento
    App->>API: POST /consent (estado: otorgado)
    API-->>App: Confirmación de consentimiento

    loop Cada intervalo GPS
        App->>App: Captura lat, lng, accuracy, timestamp
        alt Modo Online
            App->>API: POST /locations (punto GPS)
            API-->>App: 200 OK
        else Modo Offline
            App->>Local: Guarda punto en cola local (Store & Forward)
            Local-->>App: Almacenado localmente
        end
    end

    Note over App,API: Al recuperar conectividad
    App->>Local: Lee puntos pendientes
    App->>API: POST /locations/batch (sincronización)
    API-->>App: 200 OK (puntos confirmados)
    App->>Local: Marca o limpia cola sincronizada

    T->>App: Finaliza tour / Cierre de rastreo
    App->>API: POST /tracking/close
    API-->>App: Rastreo cerrado
```

---

## 4. Proceso SOS (3 Estados y Métricas)

```mermaid
stateDiagram-v2
    [*] --> pendiente_envio : Turista presiona botón SOS
    pendiente_envio --> enviada_recibida : Transmisión exitosa al servidor (registra received_at)
    enviada_recibida --> atendida : Técnico confirma atención (registra attended_at)
    atendida --> [*]
```

Flujo operativo con el Técnico:

1. **Disparo (`pendiente_envio`)**: El turista activa la alerta SOS; si no hay red, queda en cola local.
2. **Recepción (`enviada_recibida`)**: El backend registra el evento en `sos_events` con `received_at` y lo expone en el tablero del Técnico.
3. **Atención (`atendida`)**: El Técnico visualiza la última ubicación, coordina la respuesta y marca la alerta como atendida (`attended_at`), permitiendo calcular tiempos de envío y atención.

---

## 5. Proceso Técnico (Monitoreo en Vivo y Separación Proc. D)

```mermaid
flowchart LR
    T["Técnico"] -->|"Accede a vista operativa"| Panel["Panel Técnico (cuscosafe-v13)"]
    Panel -->|"GET /monitoring/live"| API["Backend cuscosafe-web"]
    API -->|"Lee últimas ubicaciones y SOS"| DB[("SQLite cuscosafe.db")]
    DB -->|"Coordenadas en vivo + alertas SOS"| API
    API -->|"Datos operativos"| Panel
    Panel -->|"Atiende SOS"| API
    API -->|"Actualiza sos_events (atendida)"| DB

    subgraph ProcD["Separación Proc. D"]
        Rule["El Técnico ve ubicación y SOS operativos, sin gestionar reservas ni datos comerciales"]
    end
```

---

## 6. Proceso Reservas (Aislamiento por Defecto y Acceso Excepcional Proc. G)

```mermaid
sequenceDiagram
    actor R as Reservas
    participant UI as Panel Reservas
    participant API as Backend cuscosafe-web
    participant DB as SQLite (exceptional_access_logs)

    R->>UI: Consulta estado de tour / turistas
    UI->>API: GET /reservations/tours
    API-->>UI: Lista de tours y estado general (coordenadas ocultas por defecto)

    Note over R,API: Aislamiento por defecto: Reservas no ve ubicación GPS

    R->>UI: Solicita Acceso Excepcional (Proc. G) con motivo
    UI->>API: POST /reservations/exceptional-access (reason)
    API->>DB: Inserta registro en exceptional_access_logs
    DB-->>API: Registro auditado
    API-->>UI: Habilita vista excepcional temporal de ubicación
```

### Registro de una reserva con varias personas

```mermaid
sequenceDiagram
    actor R as Reservas
    participant UI as PWA · Registros
    participant API as POST /api/reservas/registros
    participant DB as SQLite

    R->>UI: Elige grupo A/B, tour, horario, turno, hotel, punto de encuentro y observaciones opcionales
    UI->>API: Envía reserva y lista de 1 a 20 turistas
    API->>API: Valida campos y pasaportes únicos en el grupo
    API->>DB: Guarda reserva y turistas en una transacción
    Note over API,DB: El primer turista queda marcado como titular (is_lead)
    DB-->>API: Confirmación persistida
    API-->>UI: Reserva y turistas creados
    UI->>API: GET /api/state para refrescar la vista
```

### Registro público de reserva desde Reservas

El formulario aparece en un panel inline de Reservas; la vista Turista ya no presenta el formulario.

```mermaid
sequenceDiagram
    actor R as Reservas
    participant UI as Panel inline en Reservas
    participant API as POST /api/public/reservas/registros
    participant DB as SQLite
    R->>UI: Completa reserva, punto de encuentro y observaciones opcionales
    UI->>API: Env?a reserva y 1 a 20 turistas
    API->>API: Valida horario, punto requerido (máximo 160), notas opcionales (máximo 500) y pasaportes únicos
    API->>API: Limita 5 solicitudes/minuto y 30/hora por cliente
    API->>DB: Guarda reserva (created_by=autoregistro) y turistas
    DB-->>API: Confirma transacci?n
    API-->>UI: Devuelve reserva y turistas creados (201)
    Note over API: Al exceder l?mites responde 429 con Retry-After
```

`shift` (`M`/`T`) representa mañana/tarde y es independiente de `tour_id` (`grupo-a`/`grupo-b`). Las tablas de registros presentan reservas, turistas e incidencias del tour seleccionado; el rol Reservas conserva el aislamiento de coordenadas.

## Flujo de mensaje normal

`mermaid
flowchart LR
    T[Turista envía mensaje] --> A[POST /api/tourist/message]
    A --> P[Evento pendiente en tourist_messages]
    P --> O[Visible para Técnico y Reservas]
    O --> R[POST /api/tourist/messages/:id/attend]
    R --> F[Atendida con hora y operador]
`
