# CuscoSafe — Sistema de Apoyo a la Localización y Asistencia Turística (EPG YUYARIY S.A.C.)

Aplicación multiplataforma (**Web/PWA** + **Flutter Android**) alineada con el proyecto de titulación **SENATI** para **EPG YUYARIY S.A.C.** (Cusco – Perú, 2026).

> **Alcance operativo:** CuscoSafe es una herramienta complementaria de apoyo para facilitar la localización autorizada de turistas, la solicitud de asistencia SOS y el registro de horarios del **City Tour VR**. No sustituye llamadas telefónicas, mensajería por WhatsApp ni la búsqueda presencial en campo.

---

## 1. Roles y Funcionalidades Principales

1. **Turista**
   - Consentimiento informado explícito antes de compartir coordenadas (solo durante el tour activo).
   - Visualización de los 8 complejos oficiales del recorrido y telemetría (`Hora de captura`, `Última recepción confirmada`, `Precisión` y búfer `Store & Forward`).
   - Solicitud de asistencia **SOS** en 3 estados reales: `Pendiente de envío` → `Enviada / Recibida` → `Atendida`, junto con accesos directos a medios alternativos (POLTUR, SAMU 106, WhatsApp).

2. **Técnico Acompañante**
   - Selección de grupo asignado (`grupo-a`, `grupo-b`) y mapa del circuito con ubicaciones autorizadas.
   - Regla de frescura: separación de hora de captura vs recepción y advertencia automática cuando una coordenada supera los `2 minutos` (*usar solo como referencia*).
   - Atención de solicitudes SOS y flujo de **Separación de Turista (Procedimiento D)** en 4 pasos hasta la reincorporación.

3. **Área de Reservas**
   - Registro de horarios verificados de inicio, llegada/salida en los **8 complejos oficiales** y cierre de tour.
   - Protección de datos (**Procedimiento G**): acceso a mapa y coordenadas de turistas **restringido por defecto**; solo se habilita de forma excepcional registrando el motivo ante una incidencia escalada y se cierra automáticamente al finalizar el tour.

---

## 2. Los 8 Complejos Oficiales del City Tour

1. Q'enqo (`-13.5091, -71.9708`)
2. Tambomachay (`-13.4803, -71.9672`)
3. Puca Pucara (`-13.4832, -71.9616`)
4. Sacsayhuamán (`-13.5080, -71.9816`)
5. San Cristóbal (`-13.5133, -71.9806`)
6. Plaza de Armas (`-13.5160, -71.9788`)
7. Pampa del Castillo (`-13.5191, -71.9767`)
8. Qoricancha (`-13.5204, -71.9754`)

Sede institucional: **EPG YUYARIY S.A.C.** — Av. El Sol N.° 627-A int. 201, Centro Histórico, Cusco (`-13.5186, -71.9772`).

---

## 3. Estructura del Repositorio

```text
cuscosafe/
├── .github/workflows/build-apk.yml   # CI: flutter analyze, flutter test y build APK Release
├── android/                          # Configuración nativa Android (AndroidManifest.xml, iconos)
├── lib/                              # Aplicación móvil Flutter (Android)
│   ├── main.dart                     # Tema plano Material 3 y navegación en 3 roles
│   ├── core/
│   │   ├── constants/                # Paleta institucional y 8 complejos oficiales
│   │   ├── database/                 # SQLite local Store & Forward (offline_locations, sos_events)
│   │   ├── network/                  # Cliente REST nativo (dart:io HttpClient) hacia API CuscoSafe
│   │   └── ai/                       # Utilidades de geocerca y heurística
│   └── features/
│       ├── emergency/                # Botón SOS con confirmación y 3 estados reales
│       ├── monitoring/               # Vista Técnico (mapa, frescura, SOS y separación)
│       ├── reservas/                 # Vista Área de Reservas (horarios y acceso excepcional)
│       ├── tour_guide/               # Vista Turista (consentimiento, mapa, telemetría)
│       └── tracking/                 # Servicio GPS y despachador Store & Forward
├── test/                             # Pruebas unitarias y de widgets Flutter
├── web/                              # Aplicación Web/PWA + API REST Node.js (sin dependencias npm)
│   ├── server.js                     # Servidor HTTP y API REST (/api/* y /cuscosafe/api/*)
│   ├── index.html, style.css, app.js # Interfaz limpia responsiva (móvil Android y escritorio)
│   ├── sw.js, manifest.json          # Service Worker (cuscosafe-v10) y manifiesto PWA
│   └── test/                         # Pruebas API Node (`server.test.mjs`) y E2E Playwright (`android_e2e_test.py`)
└── docs/                             # Documentación de referencia histórica
```

---

## 4. Ejecución y Pruebas Locales

### Web / PWA y API REST (Node.js)
```bash
cd web
npm start     # Inicia el servidor en http://127.0.0.1:3060
npm test      # Ejecuta las pruebas de API y reglas de la tesis (node --test)
```

### Pruebas E2E Móvil Android + Escritorio (Playwright)
```bash
python web/test/android_e2e_test.py
```

### Aplicación Flutter Android (en entorno con Flutter 3.22.3)
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --no-tree-shake-icons
```

### Mensajes y SOS

Técnico y Reservas pueden marcar como atendidos los mensajes normales de pasajeros y las alertas SOS. En Reservas, las coordenadas permanecen restringidas salvo que el acceso excepcional esté activo.
