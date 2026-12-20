const $ = id => document.getElementById(id), address = $('address');
const svg = d => `<svg viewBox="0 0 16 16"><path d="${d}"/></svg>`;
let editing = false;
document.querySelectorAll('[data-do]').forEach(b => b.addEventListener('click', () => bar.send(b.dataset.do)));
$('tools').addEventListener('submit', e => { e.preventDefault(); editing = false; bar.send('go', address.value); });
address.addEventListener('input', () => { editing = true; });
address.addEventListener('focus', () => address.select());
address.addEventListener('blur', () => { editing = false; });
bar.onFocus(() => { address.focus(); address.select(); });

let shown = -1;
bar.onState(s => {
  const list = $('tabs');
  list.textContent = '';
  s.tabs.forEach((title, i) => {
    const t = document.createElement('div'), name = document.createElement('button'), x = document.createElement('button');
    t.className = 'tab' + (i === s.current ? ' on' : '');
    name.className = 'name'; name.textContent = title; name.title = title; name.onclick = () => bar.send('select', i);
    if (i === s.current) name.setAttribute('aria-current', 'true');
    x.className = 'ic'; x.innerHTML = svg('m4 4 8 8M12 4l-8 8'); x.setAttribute('aria-label', 'Close ' + title); x.onclick = () => bar.send('close-tab', i);
    t.onauxclick = e => { if (e.button === 1) bar.send('close-tab', i); };
    t.append(name, x); list.append(t);
  });
  const plus = document.createElement('button');
  plus.className = 'ic'; plus.innerHTML = svg('M8 3v10M3 8h10'); plus.title = 'New tab'; plus.setAttribute('aria-label', 'New tab'); plus.onclick = () => bar.send('new-tab');
  list.append(plus);
  if (!editing || s.current !== shown) { address.value = s.url; editing = false; }
  shown = s.current;
  document.querySelector('[data-do=back]').disabled = !s.back;
  document.querySelector('[data-do=forward]').disabled = !s.forward;
  document.querySelector('[data-do=reload]').disabled = !s.url && !s.note.startsWith('This');
  $('ask').disabled = !s.url || !!s.note;
  $('note').textContent = s.note;
  $('line').style.display = s.loading ? 'block' : 'none';
});

// Drag the strip on the left to make the browser wider or narrower.
const grip = $('grip');
grip.addEventListener('pointerdown', e => grip.setPointerCapture(e.pointerId));
grip.addEventListener('pointermove', e => { if (grip.hasPointerCapture(e.pointerId)) bar.send('resize', e.screenX); });
