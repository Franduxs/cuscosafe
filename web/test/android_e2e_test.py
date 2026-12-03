"""
Pruebas E2E completas en navegador móvil Android (390x844) y escritorio (1280x800)
usando Playwright Chromium para CuscoSafe Web/PWA.

Verifica:
  - Diseño limpio sin efectos visuales recargados (sin backdrop-filter, gradientes ni sombras)
  - Cero desbordamiento horizontal en Android (390px) y escritorio (1280px)
  - Sin solapamiento del pin de sede YUYARIY sobre los complejos 6, 7 y 8 en Leaflet
  - Persistencia offline tras recarga (Store & Forward), estado SOS en 3 etapas
  - Escape XSS en notas/motivos, aislamiento grupo-a/grupo-b, detección de fallo del servidor
  - Validaciones negativas (acceso excepcional sin motivo, revocación y cierre de tour)
"""

import os
import re
import subprocess
import tempfile
import time
from pathlib import Path
from playwright.sync_api import sync_playwright

WEB_DIR = Path(__file__).resolve().parent.parent
SCREENSHOT_DIR = Path(
    os.environ.get("CUSCOSAFE_SCREENSHOT_DIR", r"C:\Users\User\auditorias\cuscosafe-ui-20261126")
)
ANDROID_UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36"
)


def start_isolated_server(tmp_dir: str):
    data_file = os.path.join(tmp_dir, "state.json")
    runner = (
        "import('./server.js').then(m => {"
        "  const s = m.createAppServer({ dataFile: process.env.TEST_DATA_FILE });"
        "  s.listen(0, '127.0.0.1', () => console.log('READY:' + s.address().port));"
        "});"
    )
    env = os.environ.copy()
    env["CUSCOSAFE_NO_AUTOSTART"] = "1"
    env["TEST_DATA_FILE"] = data_file
    proc = subprocess.Popen(
        ["node", "-e", runner],
        cwd=str(WEB_DIR),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    deadline = time.time() + 10
    while time.time() < deadline:
        line = proc.stdout.readline().strip()
        if line.startswith("READY:"):
            port = int(line.split(":", 1)[1])
            return proc, f"http://127.0.0.1:{port}"
        if proc.poll() is not None:
            raise RuntimeError(f"Server exited early: {proc.stderr.read()}")
    proc.kill()
    raise RuntimeError("Timed out waiting for CuscoSafe server")


def assert_clean_design(page, view_name: str):
    metrics = page.evaluate(
        """() => {
            const docEl = document.documentElement;
            const header = document.querySelector('.app-header');
            const cards = Array.from(document.querySelectorAll('.view-active .card'));
            const modalBackdrop = document.querySelector('.modal-backdrop');
            const headerStyle = header ? getComputedStyle(header) : null;
            const backdropStyle = modalBackdrop ? getComputedStyle(modalBackdrop) : null;
            const badCards = cards.filter(c => {
                const s = getComputedStyle(c);
                return s.boxShadow !== 'none' || s.backgroundImage !== 'none';
            }).length;
            return {
                scrollWidth: docEl.scrollWidth,
                clientWidth: docEl.clientWidth,
                headerBgImage: headerStyle ? headerStyle.backgroundImage : 'none',
                headerShadow: headerStyle ? headerStyle.boxShadow : 'none',
                backdropFilter: backdropStyle ? (backdropStyle.backdropFilter || backdropStyle.webkitBackdropFilter || 'none') : 'none',
                badCards
            };
        }"""
    )
    assert metrics["scrollWidth"] <= metrics["clientWidth"], (
        f"[{view_name}] Overflow horizontal: {metrics['scrollWidth']} > {metrics['clientWidth']}"
    )
    assert metrics["headerBgImage"] == "none", f"[{view_name}] Header usa gradiente: {metrics['headerBgImage']}"
    assert metrics["headerShadow"] == "none", f"[{view_name}] Header usa sombra: {metrics['headerShadow']}"
    assert metrics["backdropFilter"] == "none", f"[{view_name}] Modal usa blur: {metrics['backdropFilter']}"
    assert metrics["badCards"] == 0, f"[{view_name}] {metrics['badCards']} tarjeta(s) con sombra o gradiente"


def assert_no_leaflet_office_overlap(page, map_selector: str):
    overlap = page.evaluate(
        """(sel) => {
            const root = document.querySelector(sel);
            if (!root) return { checked: false };
            const office = root.querySelector('.cusco-office-pin');
            if (!office) return { checked: false };
            const oRect = office.getBoundingClientRect();
            const points = Array.from(root.querySelectorAll('.cusco-point-pin'));
            const hits = [];
            for (const pt of points) {
                const pRect = pt.getBoundingClientRect();
                const interX = Math.max(0, Math.min(oRect.right, pRect.right) - Math.max(oRect.left, pRect.left));
                const interY = Math.max(0, Math.min(oRect.bottom, pRect.bottom) - Math.max(oRect.top, pRect.top));
                const overlapArea = interX * interY;
                const pArea = pRect.width * pRect.height;
                if (pArea > 0 && (overlapArea / pArea) > 0.35) {
                    hits.push({ text: pt.textContent.trim(), ratio: overlapArea / pArea });
                }
            }
            return { checked: true, hits };
        }""",
        map_selector,
    )
    assert overlap["checked"], f"No se encontró pin de oficina en {map_selector}"
    assert not overlap["hits"], f"Solapamiento del pin YUYARIY sobre complejos: {overlap['hits']}"


def login_operator(page, username: str, password: str):
    logout_btn = page.locator("#btn-operator-logout")
    if logout_btn.is_visible():
        logout_btn.click()
    page.locator("#btn-operator-login-open").click()
    page.wait_for_selector("#operator-login-modal:not(.modal-hidden)")
    page.locator("#operator-username").fill(username)
    page.locator("#operator-password").fill(password)
    page.locator("#btn-operator-login-submit").click()
    page.wait_for_selector("#operator-login-modal.modal-hidden", state="attached")


def run_android_flow(p, base_url: str, console_errors: list, page_errors: list):
    browser = p.chromium.launch(headless=True)
    context = browser.new_context(
        viewport={"width": 390, "height": 844},
        device_scale_factor=2.75,
        is_mobile=True,
        has_touch=True,
        user_agent=ANDROID_UA,
        permissions=["geolocation"],
        geolocation={"latitude": -13.5204, "longitude": -71.9754, "accuracy": 8},
    )
    context.route(
        re.compile(r"https://[abc]\.tile\.openstreetmap\.org/.*"),
        lambda route: route.abort(),
    )
    page = context.new_page()
    page.on("pageerror", lambda err: page_errors.append(str(err)))
    page.on(
        "console",
        lambda msg: console_errors.append(msg.text)
        if msg.type == "error"
        and "ERR_FAILED" not in msg.text
        and "502" not in msg.text
        and "status of 400" not in msg.text
        else None,
    )

    page.goto(base_url, wait_until="domcontentloaded")
    # 1. Turista: vista inicial limpia (sin paneles admin visibles)
    assert not page.locator("button.nav-btn[data-role='technician']").is_visible(), "Técnico no debe ser visible para Turista"
    assert not page.locator("button.nav-btn[data-role='reservas']").is_visible(), "Reservas no debe ser visible para Turista"
    page.wait_for_selector("#t-tourist-select option[value='T-A1']", state="attached")

    # 1. Turista inicial + diseño limpio Android + banner PWA discreto
    assert page.locator("#t-consent-badge").inner_text().strip() == "No autorizado"
    assert page.locator("#btn-capture-now").is_disabled()
    assert page.evaluate("Boolean(window.CuscoSafePWA && typeof window.CuscoSafePWA.promptInstall === 'function')")
    # Simular beforeinstallprompt en Android Chrome para validar banner sin tapar bottom-nav ni efectos recargados
    page.evaluate(
        """() => {
            const ev = new Event('beforeinstallprompt', { cancelable: true });
            ev.prompt = () => Promise.resolve();
            ev.userChoice = Promise.resolve({ outcome: 'dismissed', platform: 'web' });
            window.dispatchEvent(ev);
        }"""
    )
    page.wait_for_selector("#pwa-install-banner")
    banner_check = page.evaluate(
        """() => {
            const b = document.getElementById('pwa-install-banner');
            const nav = document.querySelector('.bottom-nav');
            const bRect = b.getBoundingClientRect();
            const nRect = nav.getBoundingClientRect();
            const st = getComputedStyle(b);
            return {
                text: b.textContent,
                aboveNav: bRect.bottom <= nRect.top + 1,
                boxShadow: st.boxShadow,
                bgImage: st.backgroundImage,
                backdrop: st.backdropFilter || st.webkitBackdropFilter || 'none'
            };
        }"""
    )
    assert "Instalar app" in banner_check["text"]
    assert banner_check["aboveNav"], f"Banner PWA tapa barra inferior: {banner_check}"
    assert banner_check["boxShadow"] == "none"
    assert banner_check["bgImage"] == "none"
    assert banner_check["backdrop"] == "none"
    assert_clean_design(page, "android-turista-inicial")
    page.locator("#pwa-install-close").click()
    assert page.locator("#pwa-install-banner").count() == 0

    # Autorizar y capturar
    page.locator("#btn-consent-toggle").click()
    page.wait_for_function("document.getElementById('t-consent-badge').textContent.trim() === 'Autorizado'")
    page.locator("#btn-capture-now").click()
    page.wait_for_function("document.getElementById('t-captured-at').textContent.trim() !== '—'")
    page.screenshot(path=str(SCREENSHOT_DIR / "android-turista.png"), full_page=False)

    # 2. Offline + recarga de página (persistencia Store & Forward en localStorage)
    page.locator("#network-badge").click()
    page.locator("#btn-toggle-sim-offline").click()
    page.wait_for_function("document.getElementById('network-status-text').textContent.includes('Sin conexión')")
    page.keyboard.press("Escape")
    assert page.locator("#connectivity-modal").evaluate("el => el.classList.contains('modal-hidden')")
    assert not page.locator("#tourist-map-offline").evaluate("el => el.classList.contains('hidden')")

    page.locator("#btn-capture-now").click()
    page.wait_for_function("parseInt(document.getElementById('t-buffer-count').textContent, 10) >= 1")

    page.locator("#btn-open-sos").click()
    assert not page.locator("#sos-offline-warning").evaluate("el => el.classList.contains('hidden')")
    page.locator("#btn-confirm-sos").click()
    page.wait_for_function("document.getElementById('sos-step-pending').classList.contains('is-pending')")

    # Recargar manteniendo localStorage (ahora en línea, sincroniza automático al cargar)
    page.reload(wait_until="domcontentloaded")
    page.wait_for_function("document.getElementById('t-buffer-count').textContent.includes('0 puntos')")
    page.wait_for_function("document.getElementById('sos-step-received').classList.contains('is-received')")

    # 3. Técnico: login operador + mapa sin solapamiento, preservación de selector, XSS y atención SOS
    login_operator(page, "tecnico", "CuscoTech2026!")
    login_operator(page, "tecnico", "CuscoTech2026!")
    page.locator("button.nav-btn[data-role='technician']").click()
    page.wait_for_selector("#view-technician.view-active")
    page.wait_for_selector("#technician-map .cusco-office-pin")
    assert_clean_design(page, "android-tecnico")
    assert_no_leaflet_office_overlap(page, "#technician-map")
    page.wait_for_selector("[data-attend-sos]")
    page.screenshot(path=str(SCREENSHOT_DIR / "android-tecnico.png"), full_page=False)

    page.locator("[data-attend-sos]").first.click()
    page.wait_for_function("document.querySelectorAll('[data-attend-sos]').length === 0")

    # Preservar selección del selector de turista ante refreshState
    page.locator("#tech-incident-tourist").select_option("T-A3")
    page.evaluate("refreshState(true)")
    page.wait_for_timeout(300)
    assert page.locator("#tech-incident-tourist").input_value() == "T-A3"

    # Prueba XSS en nota de incidencia + escalamiento a Reservas
    xss_payload = '<img src=x onerror="window.__xss=1"> Ref Qoricancha'
    page.locator("#tech-incident-note").fill(xss_payload)
    page.locator("#btn-create-incident").click()
    page.wait_for_selector("[data-inc-step='escalada_reservas']")
    assert page.evaluate("window.__xss") is None
    page.locator("[data-inc-step='escalada_reservas']").first.click()
    page.wait_for_function(
        "document.getElementById('tech-incidents-list').textContent.includes('Escalada a Reservas')"
    )

    # Aislamiento grupo-b
    page.locator("#tech-group-select").select_option("grupo-b")
    page.wait_for_function("document.getElementById('tech-tourists-list').textContent.includes('T-B1') || document.getElementById('tech-tourists-list').textContent.includes('Sofia') || document.getElementById('tech-tourists-list').textContent.includes('Sofía')")
    assert "Mateo Paredes" not in page.locator("#tech-tourists-list").inner_text()

    # 4. Reservas: validación negativa sin motivo, tabla 8 puntos, acceso excepcional y cierre
    login_operator(page, "reservas", "CuscoRes2026!")
    page.locator("button.nav-btn[data-role='reservas']").click()
    page.wait_for_selector("#view-reservas.view-active")
    assert_clean_design(page, "android-reservas")
    assert page.locator("#res-access-badge").inner_text().strip() == "Restringido"
    assert page.locator("#res-schedule-tbody tr").count() == 8

    # Intentar habilitar acceso sin motivo -> sigue restringido
    page.locator("#btn-enable-exceptional").click()
    page.wait_for_timeout(250)
    assert page.locator("#res-access-badge").inner_text().strip() == "Restringido"

    # Registrar llegada con hora fija y verificar botón Limpiar
    page.locator("#res-custom-time").fill("10:15")
    assert not page.locator("#btn-res-clear-time").evaluate("el => el.classList.contains('hidden')")
    page.locator("[data-sched-point='qoricancha'][data-sched-action='arrival']").click()
    page.wait_for_function("document.getElementById('res-schedule-tbody').textContent.includes('10:15')")
    page.locator("#btn-res-clear-time").click()
    assert page.locator("#res-custom-time").input_value() == ""
    page.screenshot(path=str(SCREENSHOT_DIR / "android-reservas.png"), full_page=False)

    # Habilitar acceso excepcional con payload XSS en motivo, verificar y finalizar
    page.locator("#res-access-reason").fill('<img src=x onerror="window.__xss=2"> Incidencia Qoricancha')
    page.locator("#btn-enable-exceptional").click()
    page.wait_for_function("document.getElementById('res-access-badge').textContent.trim() === 'Excepcional activo'")
    assert page.evaluate("window.__xss") is None
    page.locator("#btn-disable-exceptional").click()
    page.wait_for_function("document.getElementById('res-access-badge').textContent.trim() === 'Restringido'")

    # Finalizar tour y verificar bloqueo en Turista
    page.locator("#btn-res-finish").click()
    page.wait_for_function("document.getElementById('res-tour-status-badge').textContent.trim() === 'Finalizado'")
    page.locator("button.nav-btn[data-role='tourist']").click()
    page.wait_for_function("document.getElementById('t-tour-status-badge').textContent.trim() === 'Finalizado'")
    assert page.locator("#btn-capture-now").is_disabled()
    assert page.locator("#btn-open-sos").is_disabled()

    # 5. Simular fallo de servidor (502) -> badge debe advertir 'Sin respuesta del servidor'
    page.route(
        re.compile(r".*/api/state.*"),
        lambda route: route.fulfill(status=502, content_type="application/json", body='{"error":"Bad Gateway"}'),
    )
    page.evaluate("refreshState(true)")
    page.wait_for_function(
        "document.getElementById('network-status-text').textContent.includes('Sin respuesta del servidor')"
    )
    browser.close()


def run_desktop_check(p, base_url: str, console_errors: list, page_errors: list):
    browser = p.chromium.launch(headless=True)
    context = browser.new_context(viewport={"width": 1280, "height": 800})
    context.route(
        re.compile(r"https://[abc]\.tile\.openstreetmap\.org/.*"),
        lambda route: route.abort(),
    )
    page = context.new_page()
    page.on("pageerror", lambda err: page_errors.append(str(err)))
    page.on(
        "console",
        lambda msg: console_errors.append(msg.text)
        if msg.type == "error" and "ERR_FAILED" not in msg.text
        else None,
    )

    page.goto(base_url, wait_until="domcontentloaded")
    # 1. Turista: vista inicial limpia (sin paneles admin visibles)
    assert not page.locator("button.nav-btn[data-role='technician']").is_visible(), "Técnico no debe ser visible para Turista"
    assert not page.locator("button.nav-btn[data-role='reservas']").is_visible(), "Reservas no debe ser visible para Turista"
    page.wait_for_selector("#t-tourist-select option[value='T-A1']", state="attached")
    assert_clean_design(page, "desktop-turista")

    login_operator(page, "tecnico", "CuscoTech2026!")
    page.locator("button.nav-btn[data-role='technician']").click()
    page.wait_for_selector("#view-technician.view-active")
    page.wait_for_selector("#technician-map .cusco-office-pin")
    assert_clean_design(page, "desktop-tecnico")
    assert_no_leaflet_office_overlap(page, "#technician-map")
    page.screenshot(path=str(SCREENSHOT_DIR / "desktop-tecnico.png"), full_page=False)

    login_operator(page, "reservas", "CuscoRes2026!")
    page.locator("button.nav-btn[data-role='reservas']").click()
    page.wait_for_selector("#view-reservas.view-active")
    assert_clean_design(page, "desktop-reservas")
    browser.close()


def run_tests():
    SCREENSHOT_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cuscosafe-e2e-") as tmp_dir:
        proc, base_url = start_isolated_server(tmp_dir)
        console_errors = []
        page_errors = []
        try:
            with sync_playwright() as p:
                run_android_flow(p, base_url, console_errors, page_errors)
                run_desktop_check(p, base_url, console_errors, page_errors)
            assert not page_errors, f"Errores JS no capturados: {page_errors}"
            assert not console_errors, f"Errores de consola: {console_errors}"
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()

    print("OK: Pruebas E2E móvil Android (390x844) y escritorio (1280x800) aprobadas sin errores.")


if __name__ == "__main__":
    run_tests()
