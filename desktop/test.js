// Tests the app on Windows against a local copy of the website. Run by GitHub before every release.
const http = require('http'), fs = require('fs'), path = require('path');
const { app, dialog, nativeImage } = require('electron');
const { destination, withoutPrivateParts } = require('./address.js');
const out = [], said = [];
const T = (name, ok, extra = '') => out.push(`${ok ? 'PASS' : 'FAIL'} ${name} ${extra}`.trim());
const nap = s => new Promise(r => setTimeout(r, s * 1000));
const until = async f => { for (let i = 0; i < 60; i++) { try { if (await f()) return true; } catch {} await nap(0.25); } return false; };
const finish = () => { fs.writeFileSync(path.join(__dirname, 'test-results.txt'), out.join('\n') + '\n'); app.exit(out.some(l => l.startsWith('FAIL')) ? 1 : 0); };
setTimeout(() => { T('finished in time', false); finish(); }, 100000);
process.on('uncaughtException', e => { T('no errors', false, e.stack); finish(); });
process.on('unhandledRejection', e => { T('no errors', false, String(e && e.stack || e)); finish(); });
dialog.showMessageBox = async (w, o) => { said.push(o.message); return { response: 0 }; };

const docs = path.join(__dirname, '..', 'docs');
const news = '<title>Moon facts</title><h1>Moon facts</h1><p>The moon is 384,400 km away.</p><a id="p" href="/other.html" target="_blank">open</a>';
const site = http.createServer((q, r) => {
  const f = path.join(docs, q.url.split(/[?#]/)[0] === '/' ? 'index.html' : q.url.split(/[?#]/)[0]);
  if (!f.startsWith(docs) || !fs.existsSync(f)) { r.writeHead(404); return r.end(); }
  r.setHeader('Content-Type', f.endsWith('.js') ? 'text/javascript' : 'text/html; charset=utf-8'); r.end(fs.readFileSync(f));
});
const web = http.createServer((q, r) => { r.setHeader('Content-Type', 'text/html'); r.end(q.url.startsWith('/news') ? news : '<title>Other page</title><h1>Other</h1>'); });

async function go() {
  await new Promise(r => site.listen(0, '127.0.0.1', r)); await new Promise(r => web.listen(0, '127.0.0.1', r));
  const W = `http://127.0.0.1:${web.address().port}`;
  require('./app-url.json').url = `http://127.0.0.1:${site.address().port}/#chat`;
  const m = require('./main.js');
  const js = (v, c) => v.webContents.executeJavaScript(c);
  const here = () => m.tabs[m.current].view, at = p => until(() => new URL(here().webContents.getURL()).pathname === p && !here().webContents.isLoading());
  const shot = async (v, f) => fs.writeFileSync(path.join(__dirname, f), (await v.webContents.capturePage()).resize({ width: 700 }).toJPEG(55));

  T('website loads', await until(() => js(m.chat, "!!document.getElementById('browser-btn')")));
  T('browser button shows', await until(() => js(m.chat, "!document.getElementById('browser-btn').hidden")));
  T('website knows it is in the app', await js(m.chat, "/SynthraDesktop/.test(navigator.userAgent)"), await js(m.chat, "navigator.userAgent.split(' ').pop()"));
  T('website has no computer access', await js(m.chat, "typeof require === 'undefined' && typeof process === 'undefined'"));
  await js(m.chat, "document.getElementById('browser-btn').click()");
  T('button opens browser', await until(() => m.open && m.tabs.length === 1));
  T('empty tab shows a hint', await until(async () => (await js(m.bar, "document.getElementById('note').textContent")).startsWith('Type a website')));
  const a = m.chat.getBounds(), b = m.bar.getBounds();
  T('both sides have room', a.width >= 340 && b.width >= 380 && b.x === a.width, `${a.width} ${b.width}`);
  await js(m.bar, `document.getElementById('address').value='${W.slice(7)}/news?code=SECRET'; document.getElementById('tools').requestSubmit()`);
  T('address opens page', await at('/news'), here().webContents.getTitle());
  T('page is visible', here().getVisible() && here().getBounds().y === 84);
  T('websites see a normal browser', !/electron|synthra/i.test(await js(here(), 'navigator.userAgent')), await js(here(), 'navigator.userAgent'));
  T('websites have no Synthra access', await js(here(), "typeof window.webkit === 'undefined' && typeof window.bar === 'undefined' && typeof require === 'undefined'"));
  await js(m.chat, 'window.realAttach = window.synthraAttachPage; 1');
  await js(m.bar, "document.getElementById('ask').click()");
  T('ask when logged out explains', await until(() => said.includes('Log in to Synthra first')));
  await js(m.chat, "window.synthraAttachPage = p => { window.got = p; return 'ok'; }; 1");
  await js(m.bar, "document.getElementById('ask').click()");
  await until(() => js(m.chat, '!!window.got'));
  const got = await js(m.chat, 'window.got');
  T('ask shares the page', got && got.title === 'Moon facts' && got.text.includes('384,400'));
  T('private codes are left out', got && !got.url.includes('SECRET'), got && got.url);
  await nap(0.5); await shot(m.bar, 'bar.jpg');
  await here().webContents.executeJavaScript("document.getElementById('p').click()", true);
  T('new-window link opens a tab', await until(() => m.tabs.length === 2) && await at('/other.html'));
  T('tabs are listed', await until(async () => (await js(m.bar, "[...document.querySelectorAll('.name')].map(x => x.textContent).join()")) === 'Moon facts,Other page'));
  await js(here(), "location.href='file:///C:/Windows/win.ini'; 1").catch(() => {}); await nap(0.5);
  await js(here(), "location.href='ms-settings:'; 1").catch(() => {}); await nap(0.7);
  T("sites can't open files or apps", new URL(here().webContents.getURL()).pathname === '/other.html');
  await js(m.chat, `(() => { const a = document.createElement('a'); a.href = '${W}/news'; a.target = '_blank'; document.body.append(a); a.click(); })()`);
  T('chat links open in browser', await until(() => m.tabs.length === 3) && await at('/news') && m.chat.webContents.getURL().includes(String(site.address().port)));
  m.commands.go(W + '/other.html'); await at('/other.html'); m.commands.back();
  T('back works', await at('/news'));
  m.commands.forward(); T('forward works', await at('/other.html'));
  m.commands.go('http://127.0.0.1:1/');
  T('failed page shows a message', await until(async () => !here().getVisible() && (await js(m.bar, "document.getElementById('note').textContent")).includes("can't be opened")));
  m.commands.go(W + '/news'); T('recovers after a failed page', await at('/news') && await until(() => here().getVisible()));
  m.commands.resize(m.win.getContentBounds().x + 500); T('resizing works', m.chat.getBounds().width === 500, String(m.chat.getBounds().width));
  m.commands.go('https://example.com'); T('real website loads', await until(() => here().webContents.getTitle() === 'Example Domain'));
  const boxes = [a, b, m.chat.getBounds()];
  while (m.tabs.length) m.closeTab(0);
  T('closing the last tab closes browser', !m.open && m.chat.getBounds().width === m.win.getContentBounds().width);
  m.showBrowser(true); await nap(0.5); T('browser opens again', m.open && m.tabs.length === 1);
  m.showBrowser(false); await shot(m.chat, 'chat.jpg');
  m.chat.webContents.loadFile(path.join(__dirname, 'offline.html')); await until(() => js(m.chat, "!!document.getElementById('synthra-retry')"));
  await js(m.chat, "document.getElementById('synthra-retry').click()").catch(() => {});
  T('try again works after being offline', await until(() => js(m.chat, "!!document.getElementById('browser-btn')")));
  for (const [i, o] of [['youtube.com', 'https://youtube.com/'], ['how do cats purr', 'https://duckduckgo.com/?q=how%20do%20cats%20purr'], ['c++', 'https://duckduckgo.com/?q=c%2B%2B'], ['3.14', 'https://duckduckgo.com/?q=3.14'], ['http://a.com/x', 'http://a.com/x'], ['localhost:3000', 'http://localhost:3000'], ['javascript:alert(1)', 'https://duckduckgo.com/?q=javascript%3Aalert(1)'], ['file:///etc', 'https://duckduckgo.com/?q=file%3A%2F%2F%2Fetc'], ['', null]])
    T('address: ' + i, destination(i) === o, String(destination(i)));
  T('private parts dropped', withoutPrivateParts('https://u:p@a.com/x?y=1#z') === 'https://a.com/x');
}
app.whenReady().then(go).catch(e => T('no errors', false, e.stack)).then(finish);
