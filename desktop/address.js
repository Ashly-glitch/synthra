// Turns what someone types in the address bar into a web address, or a search.
function destination(typed) {
  const s = String(typed || '').trim();
  if (!s) return null;
  const parse = u => { try { return new URL(u); } catch { return null; } };
  if (/^https?:\/\//i.test(s)) { const u = parse(s); if (u && u.hostname) return u.href; }
  else if (!/\s/.test(s)) {
    const u = parse('https://' + s);
    if (u && !u.username) {
      if (u.hostname === 'localhost' || u.hostname === '127.0.0.1') return 'http://' + s;
      if (/\.[a-z\u0080-\uffff]{2,}$/i.test(s.split(/[/?#:]/)[0])) return u.href;
    }
  }
  return 'https://duckduckgo.com/?q=' + encodeURIComponent(s);
}
// Drops everything after "?" and "#": it can hold private login codes.
function withoutPrivateParts(url) { const u = new URL(url); return u.origin + u.pathname; }
module.exports = { destination, withoutPrivateParts };
