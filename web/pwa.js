/**
 * CuscoSafe - Módulo PWA & Actualizaciones In-Place
 * Basado en el flujo discreto de Garantías Franduxs, adaptado al diseño sobrio de CuscoSafe.
 */

(function initCuscoSafePwa() {
  'use strict';

  const SW_URL = './sw.js?v=20261126-v11';
  const UPDATE_THROTTLE_MS = 60000;
  const DISMISS_STORAGE_KEY = 'cuscosafe_pwa_dismissed';

  let registration = null;
  let deferredInstallPrompt = null;
  let isRefreshing = false;
  let lastUpdateCheck = 0;
  let updateTimeoutId = null;

  try {
    sessionStorage.removeItem('pwa_update_accepted');
  } catch (_) {}

  function isStandaloneMode() {
    return (
      (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) ||
      window.navigator.standalone === true
    );
  }

  function hasPendingWork() {
    try {
      const queueRaw = localStorage.getItem('cuscosafe_offline_queue');
      if (queueRaw) {
        const parsed = JSON.parse(queueRaw);
        if (Array.isArray(parsed) && parsed.length > 0) return true;
      }
    } catch (_) {}

    const activeModal = document.querySelector('.modal-backdrop:not(.modal-hidden)');
    if (activeModal) return true;

    const noteEl = document.getElementById('tech-incident-note');
    if (noteEl && (noteEl.value || '').trim().length > 0) return true;

    return false;
  }

  function syncModalInstallControls() {
    const btn = document.getElementById('btn-install-pwa-modal');
    if (!btn) return;
    if (isStandaloneMode()) {
      btn.classList.add('hidden');
    } else {
      btn.classList.remove('hidden');
      btn.textContent = deferredInstallPrompt
        ? 'Instalar CuscoSafe como app'
        : 'Cómo instalar app en este dispositivo';
    }
  }

  function showManualInstallHint() {
    const hintEl = document.getElementById('pwa-install-hint');
    const ua = navigator.userAgent || '';
    const isIos = /iPhone|iPad|iPod/i.test(ua);
    const text = isIos
      ? 'En Safari (iPhone/iPad): toca Compartir y luego "Agregar a inicio".'
      : 'En Chrome o Edge: abre el menú (⋮) y selecciona "Instalar aplicación" o "Agregar a pantalla principal".';

    if (hintEl) {
      hintEl.textContent = text;
      hintEl.classList.remove('hidden');
    } else {
      alert(text);
    }
  }

  async function triggerInstallPrompt() {
    if (isStandaloneMode()) return false;

    if (!deferredInstallPrompt) {
      showManualInstallHint();
      return false;
    }

    const banner = document.getElementById('pwa-install-banner');
    if (banner) banner.remove();

    deferredInstallPrompt.prompt();
    let accepted = false;
    try {
      const choice = await deferredInstallPrompt.userChoice;
      accepted = choice && choice.outcome === 'accepted';
    } catch (_) {}
    deferredInstallPrompt = null;
    syncModalInstallControls();
    return accepted;
  }

  function renderInstallBanner() {
    if (isStandaloneMode()) return;
    if (document.getElementById('pwa-install-banner')) return;

    try {
      if (sessionStorage.getItem(DISMISS_STORAGE_KEY) === '1') return;
    } catch (_) {}

    const banner = document.createElement('div');
    banner.id = 'pwa-install-banner';
    banner.className = 'pwa-install-banner';
    banner.setAttribute('role', 'region');
    banner.setAttribute('aria-label', 'Instalar CuscoSafe como aplicación');
    banner.innerHTML = `
      <div class="pwa-install-info">
        <svg class="pwa-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <path d="M12 3v12"/>
          <polyline points="7 10 12 15 17 10"/>
          <path d="M5 21h14"/>
        </svg>
        <span>Instalar CuscoSafe como app</span>
      </div>
      <div class="pwa-install-actions">
        <button type="button" id="pwa-btn-install" class="pwa-btn-primary">Instalar app</button>
        <button type="button" id="pwa-install-close" class="pwa-btn-icon" aria-label="Cerrar">&times;</button>
      </div>
    `;

    document.body.appendChild(banner);

    banner.querySelector('#pwa-install-close').addEventListener('click', () => {
      try {
        sessionStorage.setItem(DISMISS_STORAGE_KEY, '1');
      } catch (_) {}
      banner.remove();
    });

    banner.querySelector('#pwa-btn-install').addEventListener('click', () => {
      triggerInstallPrompt();
    });
  }

  function setupInstallPrompt() {
    syncModalInstallControls();
    if (isStandaloneMode()) return;

    window.addEventListener('beforeinstallprompt', (e) => {
      e.preventDefault();
      deferredInstallPrompt = e;
      syncModalInstallControls();
      renderInstallBanner();
    });

    window.addEventListener('appinstalled', () => {
      deferredInstallPrompt = null;
      const banner = document.getElementById('pwa-install-banner');
      if (banner) banner.remove();
      const hintEl = document.getElementById('pwa-install-hint');
      if (hintEl) hintEl.classList.add('hidden');
      syncModalInstallControls();
    });
  }

  function cancelPendingUpdate(msg) {
    if (updateTimeoutId) {
      clearTimeout(updateTimeoutId);
      updateTimeoutId = null;
    }
    try {
      sessionStorage.removeItem('pwa_update_accepted');
    } catch (_) {}

    const btnUpdate = document.getElementById('pwa-btn-update');
    if (btnUpdate) {
      btnUpdate.disabled = false;
      btnUpdate.textContent = 'Actualizar';
    }
    if (msg) {
      alert(msg);
    }
  }

  function showUpdateNotification(reg) {
    if (document.getElementById('pwa-update-notice')) return;

    const notice = document.createElement('div');
    notice.id = 'pwa-update-notice';
    notice.className = 'pwa-toast pwa-update-toast';
    notice.setAttribute('role', 'alert');
    notice.innerHTML = `
      <div class="pwa-toast-content">
        <svg class="pwa-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <polyline points="23 4 23 10 17 10"/>
          <path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/>
        </svg>
        <span>Nueva versión disponible</span>
      </div>
      <div class="pwa-toast-actions">
        <button type="button" id="pwa-btn-update" class="pwa-btn-primary">Actualizar</button>
        <button type="button" id="pwa-btn-dismiss" class="pwa-btn-icon" aria-label="Cerrar">&times;</button>
      </div>
    `;

    document.body.appendChild(notice);

    const btnUpdate = notice.querySelector('#pwa-btn-update');
    const btnDismiss = notice.querySelector('#pwa-btn-dismiss');

    btnDismiss.addEventListener('click', () => {
      cancelPendingUpdate();
      notice.remove();
    });

    btnUpdate.addEventListener('click', () => {
      if (hasPendingWork()) {
        const ok = window.confirm('Hay datos pendientes o un cuadro abierto. ¿Deseas actualizar y recargar CuscoSafe ahora?');
        if (!ok) {
          cancelPendingUpdate();
          return;
        }
      }

      btnUpdate.disabled = true;
      btnUpdate.textContent = 'Actualizando...';

      try {
        sessionStorage.setItem('pwa_update_accepted', 'true');
      } catch (_) {}

      if (updateTimeoutId) clearTimeout(updateTimeoutId);
      updateTimeoutId = setTimeout(() => {
        cancelPendingUpdate('No se completó el cambio de versión. Intenta recargar la página.');
      }, 8000);

      if (reg && reg.waiting) {
        reg.waiting.postMessage({ action: 'skipWaiting' });
      } else {
        window.location.reload();
      }
    });
  }

  function triggerThrottledUpdate() {
    if (!registration) return;
    const now = Date.now();
    if (now - lastUpdateCheck < UPDATE_THROTTLE_MS) return;
    lastUpdateCheck = now;
    registration.update().catch(() => {});
  }

  function registerServiceWorker() {
    if (!('serviceWorker' in navigator)) return;

    navigator.serviceWorker
      .register(SW_URL, { scope: './' })
      .then((reg) => {
        registration = reg;

        if (reg.waiting) {
          showUpdateNotification(reg);
        }

        reg.addEventListener('updatefound', () => {
          const installingWorker = reg.installing;
          if (!installingWorker) return;

          installingWorker.addEventListener('statechange', () => {
            if (installingWorker.state === 'installed' && navigator.serviceWorker.controller) {
              showUpdateNotification(reg);
            }
          });
        });

        triggerThrottledUpdate();

        document.addEventListener('visibilitychange', () => {
          if (document.visibilityState === 'visible') {
            triggerThrottledUpdate();
          }
        });
        window.addEventListener('focus', triggerThrottledUpdate);
      })
      .catch((err) => {
        console.warn('ServiceWorker registro omitido:', err.message);
      });

    navigator.serviceWorker.addEventListener('controllerchange', () => {
      if (isRefreshing) return;

      let updateAccepted = false;
      try {
        updateAccepted = sessionStorage.getItem('pwa_update_accepted') === 'true';
      } catch (_) {}

      if (!updateAccepted) return;

      if (updateTimeoutId) {
        clearTimeout(updateTimeoutId);
        updateTimeoutId = null;
      }
      try {
        sessionStorage.removeItem('pwa_update_accepted');
      } catch (_) {}

      isRefreshing = true;
      window.location.reload();
    });
  }

  window.CuscoSafePWA = {
    promptInstall: triggerInstallPrompt,
    showManualInstallHint,
    canPromptInstall: () => Boolean(deferredInstallPrompt),
    isStandalone: isStandaloneMode
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => {
      setupInstallPrompt();
      registerServiceWorker();
    });
  } else {
    setupInstallPrompt();
    registerServiceWorker();
  }
})();
