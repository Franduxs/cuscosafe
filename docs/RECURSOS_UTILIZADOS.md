# Inventario de Recursos Utilizados — CuscoSafe

Documento técnico de referencia con los recursos reales empleados en **CuscoSafe** (`C:/Users/User/cuscosafe`), verificados directamente en `pubspec.yaml`, `web/package.json`, `web/index.html`, `web/style.css`, `web/manifest.json`, `web/server.js` y `.github/workflows/build-apk.yml`.

---

## 1. Frontend Web / PWA (`web/`)

- **Tecnologías base:** HTML5, CSS3 y JavaScript Vanilla (ES Modules, `type: "module"`), sin frameworks ni dependencias npm de frontend.
- **Cartografía 2D:** Leaflet `1.9.4` cargado desde CDN (`https://unpkg.com/leaflet@1.9.4/dist/leaflet.css`) con capa base de **OpenStreetMap** tiles.
- **Tipografía:** Pila de fuentes `--font-family: "Inter", -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif` (definida en `web/style.css`), con soporte `tabular-nums` para telemetría y coordenadas.
- **Iconografía:** Iconos SVG lineales embebidos (`stroke="currentColor"`, `stroke-width="2"`) e iconos PNG institucionales (`icons/icon-192.png`, `icons/icon-512.png`, `icons/apple-touch-icon.png`).
- **Capacidades PWA:**
  - Service Worker (`web/sw.js`) para caché offline y control de actualizaciones.
  - Manifiesto (`web/manifest.json`) con `id: "/cuscosafe/"`, `display: "standalone"`, `lang: "es-PE"`, `theme_color: "#1F2933"`, `background_color: "#F4F6F8"` e iconos `any` y `maskable`.
  - Instalador PWA (`web/pwa.js`).
  - Almacenamiento local del navegador (`localStorage`) para búfer Store & Forward en el cliente.

---

## 2. Backend y Base de Datos (`web/server.js`, `web/db.js`)

- **Runtime:** Node.js (v22/v24) con módulos ES nativos (`"type": "module"` en `web/package.json`), sin dependencias externas de `npm`.
- **Módulos estándar de Node.js:** `node:sqlite` (`DatabaseSync` con modo WAL), `http`, `fs`, `path`, `crypto`, `url`.
- **Persistencia:** Base de datos SQLite en `data/cuscosafe.db` (gestionada mediante `web/db.js` con `openCuscoSafeDb`, `loadStateFromDb`, `persistStateToDb` y `getMetricsFromDb`).
- **Servidor HTTP:** `web/server.js` en puerto configurable (`process.env.PORT || 3060`), sirviendo archivos estáticos y endpoints API (`/api/state`, `/api/metrics`) con aislamiento por rol (`Turista`, `Técnico`, `Reservas`).

---

## 3. App Móvil Flutter / Dart (`pubspec.yaml`, `lib/`)

- **SDK:** Dart `>=3.2.0 <4.0.0` y Flutter (`3.22.3` en CI, `uses-material-design: true`).
- **Versión de aplicación:** `1.0.0+1` (`com.yuyariy`).
- **Dependencias declaradas en `pubspec.yaml`:**
  - `flutter` (SDK): Framework UI multiplataforma.
  - `sqflite: ^2.3.2`: Persistencia local SQLite para arquitectura Offline-First (Store & Forward).
  - `path: ^1.9.0`: Manipulación de rutas de archivos locales para la base de datos.
  - `connectivity_plus: ^5.0.2`: Detección de estado de conectividad de red.
  - `geolocator: ^11.0.0` (con `dependency_overrides: geolocator_android: 4.6.1`): Captura de geolocalización GPS y sensores de movimiento.
  - `flutter_map: ^6.1.0`: Renderizado de mapas 2D libres basados en OpenStreetMap.
  - `latlong2: ^0.9.1`: Cálculo y representación de coordenadas geográficas (`LatLng`).
  - `provider: ^6.1.1`: Gestión de estado reactivo.
  - `intl: ^0.19.0`: Formateo de fechas, horas y localización.
- **Dependencias de desarrollo (`dev_dependencies`):**
  - `flutter_test` (SDK): Suite de pruebas unitarias y de widgets.
  - `flutter_lints: ^3.0.0`: Reglas de análisis estático de código Dart/Flutter.
- **Cliente HTTP nativo:** `dart:io` (`HttpClient`) para comunicación con la API en Oracle Cloud sin dependencias HTTP adicionales.
- **Recursos estáticos (`assets`):** `assets/icons/`.

---

## 4. Infraestructura y Despliegue

- **Servidor:** Oracle Cloud VM (`129.153.230.64`), directorio productivo `/home/ubuntu/cuscosafe-web`.
- **Gestor de procesos:** PM2 (`cuscosafe-web`).
- **Proxy inverso y TLS:** Caddy reverse proxy con HTTPS automático en `https://franduxs-bot.xyz/cuscosafe/`.

---

## 5. CI/CD y Pruebas

- **Integración y Entrega Continua:** GitHub Actions (`.github/workflows/build-apk.yml`) en `ubuntu-latest` con:
  - `actions/checkout@v4`
  - `actions/setup-java@v4` (Temurin Java 17)
  - `subosito/flutter-action@v2` (Flutter `3.22.3`, canal `stable`, caché habilitada)
  - Generación de plataforma Android (`com.yuyariy`, Kotlin `1.9.10`, `minSdkVersion 21`)
  - `flutter pub get`, `flutter analyze`, `flutter test`
  - Compilación `flutter build apk --release --no-tree-shake-icons` (`CuscoSafe.apk`)
  - `actions/upload-artifact@v4` y publicación automática en GitHub Release (`v1.0.0-apk` mediante `gh release`).
- **Pruebas Backend / API:** `node --test test/server.test.mjs` (declarado en `web/package.json`).
- **Pruebas E2E Web / Móvil:** Playwright (`web/test/android_e2e_test.py`) emulando viewport Android táctil.
- **Pruebas Flutter:** `flutter analyze` y `flutter test` (`test/geofence_and_anomaly_test.dart`, `test/thesis_ui_rules_test.dart`).
