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
    TOURS ||--o{ TOURISTS : "agrupa"
    TOURISTS ||--o{ LOCATIONS_HISTORY : "registra"
    TOURISTS ||--o{ SOS_EVENTS : "emite"
    TOURS ||--o{ SCHEDULES : "programa"
    TOURS ||--o{ EXCEPTIONAL_ACCESS_LOGS : "audita"

    TOURS {
        int id PK
        string code
        string name
        string complex_name
        string status
        string created_at
    }

    TOURISTS {
        int id PK
        int tour_id FK
        string full_name
        string document_number
        string consent_status
        string tracking_status
        string updated_at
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
