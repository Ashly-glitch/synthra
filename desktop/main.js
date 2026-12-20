// Synthra for Windows: the Synthra chat, with a web browser beside it.
// Websites opened in the browser are kept apart from the chat: they can't reach it or your login,
// and Synthra only sees a page when you press "Ask Synthra".
const { app, BaseWindow, WebContentsView, Menu, clipboard, dialog, ipcMain, nativeTheme, session, shell, webContents } = require('electron');
const path = require('path');
const { url: APP_URL } = require('./app-url.json');
const { destination, withoutPrivateParts } = require('./address.js');

const SITE = new URL(APP_URL).origin;
const BAR = 84;        // height of the tabs and address bar
const GRIP = 6;        // the strip you drag to resize
const HINT = 'Type a website or a search above.';
const safePrefs = { contextIsolation: true, nodeIntegration: false, sandbox: true };

let win, chat, bar, pages, open = false, share = 0.42, full = null, current = 0;
const tabs = [];       // { view, note }

const isWeb = u => /^https?:\/\//i.test(u || '');
const isHome = u => { try { return new URL(u).origin === SITE; } catch { return false; } };
const tab = () => tabs[current];
const say = (message, detail) => dialog.showMessageBox(win, { type: 'info', title: 'Synthra', message, detail, buttons: ['OK'] });

// ---------- Window ----------
function createWindow() {
  win = new BaseWindow({ width: 1180, height: 800, minWidth: 420, minHeight: 520, title: 'Synthra', backgroundColor: '#04040a', autoHideMenuBar: true });
  chat = new WebContentsView({ webPreferences: { ...safePrefs, preload: path.join(__dirname, 'chat-preload.js') } });
  chat.setBackgroundColor('#04040a');
  const wc = chat.webContents;
  // Lets the website know it's inside the app (it opens the chat and hides "Download").
  wc.setUserAgent(wc.getUserAgent() + ' SynthraDesktop/' + app.getVersion());
  wc.setWindowOpenHandler(({ url }) => { route(url); return { action: 'deny' }; });
  wc.on('will-navigate', e => { if (!isHome(e.url)) { e.preventDefault(); route(e.url); } });
  wc.on('did-fail-load', (e, code, why, url, main) => { if (main && code !== -3) wc.loadFile(path.join(__dirname, 'offline.html')); });
  wc.on('render-process-gone', () => loadHome());
  contextMenu(wc);
  win.contentView.addChildView(chat);
  win.on('resize', layout);
  win.on('closed', () => app.quit());
  layout();
  loadHome();
}
const loadHome = () => chat.webContents.loadURL(APP_URL).catch(() => {});
function route(url) {            // links from the chat
  if (isWeb(url)) { showBrowser(true, true); openLink(url); }
  else if (/^mailto:/i.test(url)) shell.openExternal(url);
}

function layout() {
  if (!win || win.isDestroyed()) return;
  const { width: w, height: h } = win.getContentBounds();
  if (full) { full.setBounds({ x: 0, y: 0, width: w, height: h }); return; }
  const left = open ? Math.round(Math.max(340, Math.min(w - 380, w * share))) : w;
  chat.setBounds({ x: 0, y: 0, width: left, height: h });
  if (!bar) return;
  bar.setVisible(open);
  bar.setBounds({ x: left, y: 0, width: Math.max(0, w - left), height: h });
  tabs.forEach((t, i) => {
    t.view.setBounds({ x: left + GRIP, y: BAR, width: Math.max(0, w - left - GRIP), height: Math.max(0, h - BAR) });
    t.view.setVisible(open && i === current && !note(t));
  });
}

// ---------- The browser ----------
function browserSession() {
  if (pages) return pages;
  pages = session.fromPartition('persist:browser');       // its own cookies, separate from your Synthra login
  pages.setUserAgent(pages.getUserAgent().replace(/ (Electron|synthra)\/\S+/gi, ''));
  const ok = (what, d) => what === 'fullscreen' || what === 'clipboard-sanitized-write' ||
    (what === 'openExternal' && /^mailto:/i.test((d && d.externalURL) || ''));
  pages.setPermissionRequestHandler((wc, what, done, d) => done(ok(what, d)));   // no camera, microphone, location or other apps
  pages.setPermissionCheckHandler((wc, what, origin, d) => ok(what, d));
  return pages;                                            // downloads ask where to save, which is Electron's default
}
function showBrowser(on, noTab) {
  if (on === open) return;
  if (on && !bar) {
    bar = new WebContentsView({ webPreferences: { ...safePrefs, preload: path.join(__dirname, 'bar-preload.js') } });
    bar.setBackgroundColor('#090913');
    bar.webContents.on('will-navigate', e => e.preventDefault());
    bar.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    bar.webContents.on('did-finish-load', refresh);
    contextMenu(bar.webContents);
    bar.webContents.loadFile(path.join(__dirname, 'bar.html'));
    win.contentView.addChildView(bar);
  }
  open = on;
  if (on) {
    const [w, h] = win.getSize();
    if (w < 1000 && !win.isMaximized() && !win.isFullScreen()) win.setSize(1180, h);
    win.setMinimumSize(780, 520);
    if (!tabs.length && !noTab) newTab();
  } else { win.setMinimumSize(420, 520); chat.webContents.focus(); }
  layout(); refresh();
}
function newTab(url, popup) {
  const view = new WebContentsView(popup || { webPreferences: { ...safePrefs, session: browserSession() } });
  const wc = view.webContents, t = { view, note: '' };
  view.setBackgroundColor('#ffffff');
  tabs.push(t);
  win.contentView.addChildView(view);
  contextMenu(wc);
  // Links that want a new window open in a new tab.
  wc.setWindowOpenHandler(({ url }) => !url || isWeb(url) || url === 'about:blank' || url.startsWith('blob:')
    ? { action: 'allow', overrideBrowserWindowOptions: { webPreferences: { ...safePrefs, session: browserSession() } }, createWindow: o => newTab(null, o) }
    : { action: 'deny' });
  wc.on('will-navigate', e => { if (!isWeb(e.url) && !/^(about|blob|mailto):/i.test(e.url)) e.preventDefault(); });
  wc.on('will-prevent-unload', e => e.preventDefault());   // a page can't refuse to be left
  wc.on('did-start-navigation', e => { if (e.isMainFrame && !e.isSameDocument) { t.note = ''; layout(); refresh(); } });
  wc.on('did-fail-load', (e, code, why, u, main) => {
    if (main && code !== -3) { t.note = "This page can't be opened. Check the address and your internet connection.\n\n" + why; layout(); refresh(); }
  });
  wc.on('render-process-gone', () => { if (tabs.includes(t)) { t.note = 'This page stopped working. Press reload to try again.'; layout(); refresh(); } });
  for (const ev of ['page-title-updated', 'did-navigate', 'did-navigate-in-page', 'did-start-loading', 'did-stop-loading']) wc.on(ev, () => { layout(); refresh(); });
  wc.on('enter-html-full-screen', () => { full = view; win.contentView.addChildView(view); win.setFullScreen(true); layout(); });
  wc.on('leave-html-full-screen', () => { full = null; win.setFullScreen(false); layout(); });
  wc.on('destroyed', () => { const i = tabs.indexOf(t); if (i >= 0) drop(i); });      // a page closed itself
  select(tabs.length - 1);
  if (url) go(url); else if (!popup) focusAddress();
  return wc;
}
function go(url) { const t = tab(); if (!t) return newTab(url); t.note = ''; t.view.webContents.loadURL(url).catch(() => {}); t.view.webContents.focus(); }
function openLink(url) { const t = tab(); if (t && !t.view.webContents.getURL() && !t.view.webContents.isLoading()) go(url); else newTab(url); }
function select(i) { if (tabs[i]) { current = i; layout(); refresh(); } }
function drop(i) {
  const [t] = tabs.splice(i, 1);
  if (full === t.view) { full = null; win.setFullScreen(false); }
  if (!win.isDestroyed()) win.contentView.removeChildView(t.view);
  if (i < current || current >= tabs.length) current = Math.max(0, current - 1);
  if (!tabs.length) showBrowser(false); else { layout(); refresh(); }
  return t;
}
function closeTab(i) { if (tabs[i]) { const t = drop(i); if (!t.view.webContents.isDestroyed()) t.view.webContents.close(); } }
function note(t) { return t.note || (!t.view.webContents.getURL() && !t.view.webContents.isLoading() ? HINT : ''); }
function refresh() {
  if (!bar || bar.webContents.isDestroyed()) return;
  const t = tab(), wc = t && t.view.webContents, url = wc ? wc.getURL() : '';
  bar.webContents.send('state', {
    current, note: t ? note(t) : '',
    tabs: tabs.map(x => { const w = x.view.webContents; let h = ''; try { h = new URL(w.getURL()).host; } catch {} return w.getTitle() || h || 'New Tab'; }),
    url: isWeb(url) ? url : '', loading: !!wc && wc.isLoading(),
    back: !!wc && wc.navigationHistory.canGoBack(), forward: !!wc && wc.navigationHistory.canGoForward()
  });
}
function focusAddress() { if (bar) { bar.webContents.focus(); bar.webContents.send('focus-address'); } }
function reload() { const t = tab(); if (t) { t.note = ''; t.view.webContents.reload(); layout(); } }

// Ask Synthra: the only moment a page's text leaves the browser.
async function ask() {
  const t = tab(), wc = t && t.view.webContents;
  if (!wc || !isWeb(wc.getURL()) || !isHome(chat.webContents.getURL())) return;
  const url = wc.getURL(), title = wc.getTitle();
  // The selected text if there is some, otherwise the page. Runs apart from the website's own code.
  const code = "(() => { const s = String(getSelection() || '').trim(); return (s.length > 20 ? s : (document.body ? document.body.innerText : '')).replace(/\\n{3,}/g, '\\n\\n').slice(0, 12000); })()";
  const text = String(await wc.executeJavaScriptInIsolatedWorld(1001, [{ code }]).catch(() => '') || '').trim();
  if (!text) return say("Synthra can't read this page", "There's no text on it that can be shared.");
  const page = JSON.stringify({ title, url: withoutPrivateParts(url), text });
  const r = await chat.webContents.executeJavaScript(`window.synthraAttachPage ? window.synthraAttachPage(${page}) : 'old'`).catch(() => 'old');
  if (r === 'ok') chat.webContents.focus();
  else if (r === 'login') say('Log in to Synthra first', 'Then press Ask Synthra again.');
  else if (r === 'limit') say("You've reached a Synthra limit", 'Start a new chat if you have one left, or try again tomorrow.');
  else say("Synthra isn't ready yet", 'Click in the chat, press Ctrl+R, then try again.');
}

// ---------- Messages from the chat page and the address bar ----------
ipcMain.on('toggle-browser', e => {
  if (chat && e.sender === chat.webContents && e.senderFrame === chat.webContents.mainFrame && isHome(e.senderFrame.url)) showBrowser(!open);
});
ipcMain.on('retry', e => { if (chat && e.sender === chat.webContents) loadHome(); });
const commands = {
  go: s => { const u = destination(s); if (u) go(u); },
  back: () => tab() && tab().view.webContents.navigationHistory.goBack(),
  forward: () => tab() && tab().view.webContents.navigationHistory.goForward(),
  reload, ask, close: () => showBrowser(false), 'new-tab': () => newTab(),
  select: i => select(i), 'close-tab': i => closeTab(i),
  resize: x => { const b = win.getContentBounds(); if (Number.isFinite(x)) { share = (x - b.x) / b.width; layout(); } }
};
ipcMain.on('bar', (e, name, arg) => { if (bar && e.sender === bar.webContents && Object.hasOwn(commands, name)) commands[name](arg); });

// ---------- Menus and shortcuts ----------
function contextMenu(wc) {
  wc.on('context-menu', (e, p) => {
    const inPage = tabs.some(t => t.view.webContents === wc), items = [];
    if (isWeb(p.linkURL)) items.push({ label: 'Open link in new tab', click: () => { showBrowser(true, true); newTab(p.linkURL); } }, { label: 'Copy link', click: () => clipboard.writeText(p.linkURL) }, { type: 'separator' });
    if (inPage && p.mediaType === 'image' && isWeb(p.srcURL)) items.push({ label: 'Save picture as…', click: () => wc.downloadURL(p.srcURL) }, { type: 'separator' });
    if (p.isEditable) items.push({ label: 'Cut', enabled: p.editFlags.canCut, click: () => wc.cut() });
    if (p.isEditable || p.selectionText) items.push({ label: 'Copy', enabled: p.editFlags.canCopy, click: () => wc.copy() });
    if (p.isEditable) items.push({ label: 'Paste', enabled: p.editFlags.canPaste, click: () => wc.paste() });
    items.push({ label: 'Select all', click: () => wc.selectAll() });
    Menu.buildFromTemplate(items).popup({ window: win });
  });
}
const inBrowser = () => { const f = webContents.getFocusedWebContents(); return open && !!f && (f === bar.webContents || tabs.some(t => t.view.webContents === f)); };
const zoom = d => () => { const f = webContents.getFocusedWebContents(); if (f) f.setZoomLevel(d === 0 ? 0 : Math.max(-4, Math.min(6, f.getZoomLevel() + d))); };
function buildMenu() {
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    { label: 'Synthra', submenu: [
      { label: 'New chat', accelerator: 'Ctrl+N', click: () => chat.webContents.executeJavaScript("document.getElementById('new-chat') && document.getElementById('new-chat').click()").catch(() => {}) },
      { label: 'Reload', accelerator: 'Ctrl+R', click: () => inBrowser() ? reload() : loadHome() },
      { label: 'Full screen', accelerator: 'F11', click: () => win.setFullScreen(!win.isFullScreen()) },
      { label: 'Zoom in', accelerator: 'Ctrl+=', click: zoom(0.5) }, { label: 'Zoom out', accelerator: 'Ctrl+-', click: zoom(-0.5) }, { label: 'Normal size', accelerator: 'Ctrl+0', click: zoom(0) },
      { type: 'separator' }, { label: 'Quit', click: () => app.quit() }] },
    { label: 'Browser', submenu: [
      { label: 'Show or hide browser', accelerator: 'Ctrl+Shift+B', click: () => showBrowser(!open) },
      { label: 'New tab', accelerator: 'Ctrl+T', click: () => { if (open) newTab(); else { showBrowser(true); focusAddress(); } } },
      { label: 'Close tab or window', accelerator: 'Ctrl+W', click: () => inBrowser() ? closeTab(current) : win.close() },
      { label: 'Go to address', accelerator: 'Ctrl+L', click: () => { showBrowser(true); focusAddress(); } },
      { label: 'Ask Synthra about this page', accelerator: 'Ctrl+Shift+A', click: () => { if (open) ask(); } }] }
  ]));
}

if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.setAppUserModelId('app.synthra.desktop');
  app.on('second-instance', () => { if (win && !win.isDestroyed()) { if (win.isMinimized()) win.restore(); win.focus(); } });
  app.on('window-all-closed', () => app.quit());
  app.whenReady().then(() => {
    nativeTheme.themeSource = 'dark';
    const ok = (what, from) => (what === 'clipboard-sanitized-write' || what === 'fullscreen') && isHome(from);
    session.defaultSession.setPermissionRequestHandler((wc, what, done, d) => done(ok(what, d.requestingUrl)));
    session.defaultSession.setPermissionCheckHandler((wc, what, origin) => ok(what, origin));
    buildMenu();
    createWindow();
  });
}

// For test.js, which isn't part of the installed app.
module.exports = { get win() { return win; }, get chat() { return chat; }, get bar() { return bar; }, get open() { return open; }, get current() { return current; }, tabs, commands, showBrowser, select, closeTab };
