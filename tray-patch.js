// OpenCode Bandeja - patch de bandeja/notificacao (creditos: Kronnos142101)
// ===== OpenCode patch: minimizar para a bandeja (tray) =====
// Injetado no fim de out/main/index.js pelo apply-tray-patch.ps1.
// Nao faz parte do aplicativo original.
import { app as __ocApp, BrowserWindow as __ocBrowserWindow, Tray as __ocTray, Menu as __ocMenu, nativeImage as __ocNativeImage, powerMonitor as __ocPowerMonitor } from "electron";
import __ocFs from "node:fs";
import __ocPath from "node:path";

(function __opencodeTrayPatch() {
  const app = __ocApp;
  const BrowserWindow = __ocBrowserWindow;
  const attached = new WeakSet();
  const hiddenByUs = new WeakSet();
  let tray = null;
  let quitting = false;
  let quitResetTimer = null;
  let lastHidden = null;
  let balloonShown = false;

  function debug(message) {
    if (process.env.OPENCODE_TRAY_DEBUG !== "1") return;
    try {
      __ocFs.appendFileSync(__ocPath.join(app.getPath("userData"), "tray-debug.log"), new Date().toISOString() + " " + message + "\n");
    } catch {}
  }

  const alive = (win) => !!win && !win.isDestroyed();
  const allWindows = () => BrowserWindow.getAllWindows().filter(alive);
  const hiddenWindows = () => allWindows().filter((win) => !win.isVisible());

  function showWindow(win) {
    if (!alive(win)) return false;
    try {
      win.setSkipTaskbar(false);
      win.show();
      if (win.isMinimized()) win.restore();
      win.show();
      win.focus();
    } catch {}
    return true;
  }

  function restoreLast() {
    if (alive(lastHidden)) return showWindow(lastHidden);
    const hidden = hiddenWindows();
    if (hidden.length) return showWindow(hidden[hidden.length - 1]);
    const visible = allWindows().find((win) => win.isVisible());
    return visible ? showWindow(visible) : false;
  }

  function restoreAll() {
    for (const win of hiddenWindows()) showWindow(win);
    if (alive(lastHidden)) showWindow(lastHidden);
  }

  function updateTray() {
    if (!tray) return;
    try {
      const hidden = hiddenWindows();
      const anyVisible = hidden.length < allWindows().length;
      tray.setToolTip(anyVisible ? "OpenCode" : "OpenCode - rodando em segundo plano");
      const items = [{ label: "Abrir OpenCode", click: () => restoreLast() }];
      if (hidden.length > 1) items.push({ label: "Mostrar todas as janelas", click: () => restoreAll() });
      items.push({ type: "separator" }, { label: "Sair do OpenCode", click: () => quitApp() });
      tray.setContextMenu(__ocMenu.buildFromTemplate(items));
    } catch {}
  }

  function hideToTray(win, reason) {
    if (!alive(win)) return;
    lastHidden = win;
    if (hiddenByUs.has(win)) return;
    hiddenByUs.add(win);
    try {
      win.setSkipTaskbar(true);
      if (win.isMinimized()) win.restore();
      win.setSkipTaskbar(true);
      win.hide();
    } catch (error) {
      hiddenByUs.delete(win);
      debug("hide falhou (" + reason + "): " + error);
      return;
    }
    debug("ocultada para a bandeja (" + reason + ")");
    updateTray();
    if (tray && !balloonShown) {
      balloonShown = true;
      try {
        tray.displayBalloon({
          iconType: "info",
          title: "OpenCode",
          content: "O OpenCode continua rodando em segundo plano. Clique no icone da bandeja para abrir.",
        });
      } catch {}
    }
  }

  function quitApp() {
    debug("quit solicitado pela bandeja");
    quitting = true;
    try {
      app.quit();
    } catch {}
  }

  function attachWindow(win) {
    if (!alive(win) || attached.has(win)) return;
    attached.add(win);
    debug("janela anexada ao tray");
    win.on("minimize", () => {
      hideToTray(win, "minimize");
    });
    win.on("close", (event) => {
      if (quitting) return;
      event.preventDefault();
      hideToTray(win, "close");
    });
    win.on("show", () => {
      hiddenByUs.delete(win);
      try { win.setSkipTaskbar(false); } catch {}
      updateTray();
    });
    win.on("restore", () => {
      const wasHidden = hiddenByUs.has(win);
      hiddenByUs.delete(win);
      if (!wasHidden) {
        try { win.setSkipTaskbar(false); } catch {}
      }
      updateTray();
    });
    win.on("hide", () => {
      hiddenByUs.add(win);
      updateTray();
    });
    win.on("closed", () => {
      hiddenByUs.delete(win);
      if (lastHidden === win) lastHidden = null;
      updateTray();
    });
  }

  function loadTrayIcon() {
    try {
      const inAsar = __ocPath.join(app.getAppPath(), "resources", "icons", "icon.ico");
      const bytes = __ocFs.readFileSync(inAsar);
      if (!bytes || !bytes.length) return null;
      const tmp = __ocPath.join(app.getPath("userData"), "tray-icon.ico");
      let same = false;
      try {
        const cur = __ocFs.readFileSync(tmp);
        same = cur.length === bytes.length && Buffer.compare(cur, bytes) === 0;
      } catch {}
      if (!same) __ocFs.writeFileSync(tmp, bytes);
      const image = __ocNativeImage.createFromPath(tmp);
      return image && !image.isEmpty() ? image : null;
    } catch (error) {
      debug("falha ao ler icone do asar: " + error);
      return null;
    }
  }

  function createTray(image) {
    if (tray) return;
    if (!image || image.isEmpty()) {
      debug("icone vazio; tray nao criado");
      return;
    }
    try {
      tray = new __ocTray(image);
      tray.on("click", () => restoreLast());
      tray.on("double-click", () => restoreLast());
      updateTray();
      debug("tray criado");
    } catch (error) {
      tray = null;
      debug("falha ao criar tray: " + error);
    }
  }

  function initTray() {
    if (typeof app.hasSingleInstanceLock === "function" && !app.hasSingleInstanceLock()) return;
    allWindows().forEach(attachWindow);
    const icon = loadTrayIcon();
    if (icon) {
      createTray(icon);
    } else {
      debug("usando fallback app.getFileIcon");
      app
        .getFileIcon(process.execPath, { size: "small" })
        .then((image) => createTray(image))
        .catch((error) => debug("getFileIcon falhou: " + error));
    }
  }

  app.on("browser-window-created", (_event, win) => attachWindow(win));

  // Segunda instancia (atalho/executavel): garante que a janela oculta na bandeja reapareca,
  // mesmo quando o app nao tem janela focada para o handler interno encontrar.
  app.on("second-instance", () => {
    if (quitting) return;
    debug("second-instance: restaurando janela");
    restoreLast();
  });

  app.on("before-quit", () => {
    debug("before-quit (quitting=true)");
    quitting = true;
    if (quitResetTimer) clearTimeout(quitResetTimer);
    // Se o quit for cancelado (ex.: dialogo de aviso), volta a ocultar no fechamento.
    // Quando o quit prossegue, o Electron fecha as janelas antes deste timer disparar.
    quitResetTimer = setTimeout(() => {
      quitting = false;
    }, 1500);
    if (quitResetTimer && quitResetTimer.unref) quitResetTimer.unref();
  });

  try {
    __ocPowerMonitor.on("shutdown", () => {
      quitting = true;
    });
  } catch {}

  debug("patch de bandeja carregado");
  if (app.isReady()) initTray();
  else app.whenReady().then(initTray);
})();
// ===== fim do patch de bandeja =====
