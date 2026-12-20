// Synthra desktop app: a window that opens your Synthra website.
const { app, BrowserWindow, shell, Menu } = require('electron');
const path = require('path');
const { url: APP_URL } = require(path.join(__dirname, 'app-url.json'));
const SITE = new URL(APP_URL).origin;

function createWindow() {
  const win = new BrowserWindow({
    width: 1180, height: 800, minWidth: 420, minHeight: 520,
    title: 'Synthra', backgroundColor: '#04040a',
    titleBarStyle: process.platform === 'darwin' ? 'hiddenInset' : 'default',
    webPreferences: { contextIsolation: true, nodeIntegration: false, sandbox: true }
  });
  // Lets the website know it's inside the app (it opens the chat and hides "Download").
  win.webContents.setUserAgent(win.webContents.getUserAgent() + ' SynthraDesktop/' + app.getVersion());
  // Links to other websites open in the normal browser, not inside Synthra.
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (url.startsWith('https://')) shell.openExternal(url);
    return { action: 'deny' };
  });
  win.webContents.on('will-navigate', (e, url) => {
    if (new URL(url).origin !== SITE) { e.preventDefault(); if (url.startsWith('https://')) shell.openExternal(url); }
  });
  win.loadURL(APP_URL);
}

if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.on('second-instance', () => { const w = BrowserWindow.getAllWindows()[0]; if (w) { if (w.isMinimized()) w.restore(); w.focus(); } });
  app.whenReady().then(() => {
    if (process.platform !== 'darwin') Menu.setApplicationMenu(null);
    createWindow();
    app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
  });
  app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
}
