{
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const calm = matchMedia('(prefers-reduced-motion:reduce)').matches;

// Sections rise into view. Only what is below the first screen is hidden, so nothing is lost without this script.
if (!calm && 'IntersectionObserver' in window) {
  const show = e => { e.classList.add('in'); seen.unobserve(e); };
  const seen = new IntersectionObserver(es => {
    es.forEach(e => e.isIntersecting && show(e.target));
    // a quick jump can skip a block without ever showing it: reveal everything already passed
    $$('.rv:not(.in)').forEach(e => e.offsetParent && e.getBoundingClientRect().bottom < 0 && show(e));
  }, {threshold: .15});
  $$('main section:not(.hero) h2:not(.kin>h2), main .lead, .steps>li, .fit>div, .tile, .short>li, .tell, .under, .cmp, .req>div, .faq>div, .reel, .cost, .give .copy p, .give .copy .btn, .thx').forEach(e => {
    const same = [...e.parentNode.children].filter(x => x.tagName === e.tagName);
    e.style.setProperty('--d', Math.min(same.indexOf(e), 5) % 3 * .12 + 's');
    if (e.getBoundingClientRect().top >= innerHeight || !e.offsetParent) e.classList.add('rv');
    seen.observe(e);
  });
}

// Vintik looks at the pointer, the laptop leans after it, a click makes him jump.
if (!calm) {
  let busy;
  addEventListener('pointermove', ev => {
    if (busy || ev.pointerType === 'touch') return;
    busy = requestAnimationFrame(() => {
      busy = 0;
      $$('.pal').forEach(p => {
        const b = p.getBoundingClientRect();
        if (!b.width || b.bottom < 0) return;
        const x = ev.clientX - b.left - b.width / 2, y = ev.clientY - b.top - b.height * .35, d = Math.hypot(x, y) || 1, k = Math.min(1, d / 160);
        p.querySelector('.eyes').style.transform = `translate(${x / d * k * 20}px,${y / d * k * 16}px)`;
        p.querySelector('.glint').style.transform = `translate(${x / d * k * 7}px,${y / d * k * 9}px)`;
        const lap = p.parentNode.querySelector('.lap').style;
        lap.setProperty('--ry', (ev.clientX / innerWidth - .5) * 7 + 'deg');
        lap.setProperty('--rx', (.5 - ev.clientY / innerHeight) * 4 + 'deg');
      });
    });
  }, {passive: true});
  $$('.pal').forEach(p => p.addEventListener('click', () => {
    p.classList.remove('again'); void p.getBoundingClientRect(); p.classList.add('again');
  }));
}

// Gallery: the picture in the middle faces the reader, its neighbours turn away. A click on a neighbour brings it closer, a click on the middle one enlarges it.
$$('.reel').forEach(reel => {
  const shots = $$('figure', reel), turn = reel.nextElementSibling, [prev, next] = $$('button', turn), dots = turn.querySelector('span');
  let now = 0, busy;
  const go = i => reel.scrollTo({left: shots[i].offsetLeft - reel.offsetLeft - (reel.clientWidth - shots[i].offsetWidth) / 2, behavior: calm ? 'auto' : 'smooth'});
  const draw = () => {
    busy = 0;
    if (!reel.clientWidth) return;
    const mid = reel.getBoundingClientRect().left + reel.clientWidth / 2;
    const off = shots.map(f => { const b = f.getBoundingClientRect(); return (b.left + b.width / 2 - mid) / b.width; });
    now = off.reduce((m, x, i) => Math.abs(x) < Math.abs(off[m]) ? i : m, 0);
    shots.forEach((f, i) => {
      const p = Math.max(-1, Math.min(1, off[i]));
      f.style.setProperty('--p', calm ? 0 : p.toFixed(3)); f.style.setProperty('--a', Math.abs(p).toFixed(3));
      f.classList.toggle('now', i === now); dots.children[i].classList.toggle('now', i === now);
    });
    prev.disabled = !now; next.disabled = now === shots.length - 1;
  };
  const later = () => { busy = busy || requestAnimationFrame(draw); };
  dots.append(...shots.map(() => document.createElement('i')));
  shots.forEach((f, i) => {
    const img = f.firstElementChild;
    img.tabIndex = 0; img.setAttribute('role', 'button'); img.setAttribute('aria-label', img.alt + '. ' + reel.dataset.zoom);
    const open = () => {
      const big = document.createElement('dialog'), pic = new Image(), x = document.createElement('button');
      big.className = 'zoomed'; pic.src = img.src; pic.alt = img.alt; x.type = 'button'; x.setAttribute('aria-label', reel.dataset.close);
      x.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"/></svg>';
      big.append(pic, x); document.body.append(big);
      big.addEventListener('click', () => big.close()); big.addEventListener('close', () => { big.remove(); img.focus({preventScroll: true}); });
      big.showModal();
    };
    f.addEventListener('click', () => i === now ? open() : go(i));
    img.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); open(); } });
  });
  prev.addEventListener('click', () => go(Math.max(0, now - 1)));
  next.addEventListener('click', () => go(Math.min(shots.length - 1, now + 1)));
  reel.addEventListener('keydown', e => {
    const d = {ArrowLeft: -1, ArrowRight: 1}[e.key];
    if (d && shots[now + d]) { e.preventDefault(); go(now + d); }
  });
  reel.addEventListener('scroll', later, {passive: true});
  new ResizeObserver(later).observe(reel);
  turn.hidden = false;
});

// Game database: search as you type. It forgives typing mistakes, the wrong keyboard layout and Roman numerals, but never a wrong number: Portal 3 is not Portal 2.
$$('.db').forEach(db => {
  const form = db.parentNode.querySelector('.find'), input = form.elements.q, wipe = form.querySelector('.wipe');
  const chips = $$('.chips button', db), count = db.querySelector('.count'), none = db.querySelector('.none'), near = none.querySelector('.near'), list = db.querySelector('.list');
  const ROMAN = {ii: 2, iii: 3, iv: 4, v: 5, vi: 6, vii: 7, viii: 8, ix: 9, x: 10}, SKIP = new Set(['the', 'of', 'and', 'a', 'edition', 'engine', 'на', 'движок', 'движке']);
  const words = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f'’`™®]/g, '').replace(/(\d)(?=[^\W\d_]|[а-я])|([a-zа-я])(?=\d)/g, '$1$2 ')
    .split(/[^a-zа-я0-9]+/).filter(Boolean).map(w => String(ROMAN[w] || w));
  const EN = "qwertyuiop[]asdfghjkl;'zxcvbnm,.", RU = 'йцукенгшщзхъфывапролджэячсмитьбю';
  const relay = s => [...s.toLowerCase()].map(c => { const e = EN.indexOf(c), r = RU.indexOf(c); return e >= 0 ? RU[e] : r >= 0 ? EN[r] : c; }).join('');
  const typos = (a, b) => {  // how many letters to change, add, drop or swap
    let p2, p = [...Array(b.length + 1).keys()];
    for (let i = 1; i <= a.length; i++) {
      const c = [i];
      for (let k = 1; k <= b.length; k++) {
        c[k] = Math.min(p[k] + 1, c[k - 1] + 1, p[k - 1] + (a[i - 1] !== b[k - 1]));
        if (i > 1 && k > 1 && a[i - 1] === b[k - 2] && a[i - 2] === b[k - 1]) c[k] = Math.min(c[k], p2[k - 2] + 1);
      }
      p2 = p; p = c;
    }
    return p[b.length];
  };
  const fit = (q, w) => {
    if (q === w) return 0;
    if (/^\d+$/.test(q) || /^\d+$/.test(w)) return 9;
    if (w.startsWith(q)) return .1;
    if (q.length > 2 && w.includes(q)) return .4;
    const may = q.length < 4 ? 0 : q.length < 8 ? 1 : 2;
    return may && Math.min(typos(q, w), typos(q, w.slice(0, q.length))) <= may ? .7 : 9;
  };
  const read = li => ({li, names: li.dataset.k.split('|').map(words)});
  const games = [...list.children].map(read), engines = $$('.kin', db).map(read);
  const rate = (g, q) => Math.min(...g.names.map(n => {
    const joined = q.join(''), whole = n.join('');
    if (joined === whole) return -1;
    const sum = q.reduce((s, w) => s + Math.min(...n.map(x => fit(w, x))), 0);
    return sum < 9 ? sum : joined.length > 4 && /\D$/.test(joined) && whole.startsWith(joined) ? .5 : 9;
  }));
  const best = (all, q) => all.map(g => [rate(g, q), g.li]).filter(x => x[0] < 9).sort((a, b) => a[0] - b[0]).map(x => x[1]);
  // By the name of the game; if there is none, by the name of the engine.
  const find = q => {
    const hit = best(games, q);
    return hit.length ? hit : best(engines, q).slice(0, 1).flatMap(e => games.map(g => g.li).filter(li => li.dataset.e === e.dataset.e));
  };
  const look = s => {
    const q = words(s), main = q.filter(w => !SKIP.has(w));
    return main.length ? find(main) : q.length ? find(q) : [];
  };
  let kind = '';
  const draw = () => {
    const s = input.value.trim(), all = games.map(g => g.li);
    let hit = s ? look(s) : all;
    if (!hit.length) hit = look(relay(s));
    const lost = s && !hit.length;
    if (lost) {  // the closest ones: the same name with another number, or at least one long word in common
      const q = words(s).filter(w => !/^\d+$/.test(w) && !SKIP.has(w));
      hit = q.length ? find(q) : [];
      if (!hit.length) hit = [...new Set(q.filter(w => w.length > 3).flatMap(w => find([w])))];
    }
    const shown = lost ? hit : hit.filter(li => !kind || li.dataset.s === kind);
    list.append(...(s ? shown : all));
    // The other games on the engines of those found, each engine under its own heading.
    let more = 0;
    engines.forEach(({li: box}) => {
      const ask = !lost && s.length > 2 && hit.some(li => li.dataset.e === box.dataset.e);
      const kin = ask ? all.filter(li => li.dataset.e === box.dataset.e && !hit.includes(li) && (!kind || li.dataset.s === kind)) : [];
      box.lastElementChild.append(...kin); box.hidden = !kin.length;
      shown.push(...kin); more += kin.length;
    });
    all.forEach(li => { li.hidden = !shown.includes(li); });
    none.hidden = !lost; near.hidden = !hit.length;
    none.querySelector('h3').textContent = lost ? none.querySelector('h3').dataset.none.replace('%', () => s) : '';
    count.textContent = lost ? none.querySelector('h3').textContent : count.dataset.n + (shown.length - more) + (more ? count.dataset.more + more : '');
    count.classList.toggle('mute', !!lost);
    count.hidden = !s; db.querySelector('h2').hidden = !!lost;
    wipe.hidden = !input.value;
    chips.forEach(b => { b.setAttribute('aria-pressed', b.dataset.f === kind); });
    db.querySelector('.chips').hidden = !!lost;
  };
  const type = () => {
    kind = ''; draw();
    try { const u = new URL(location.href); if (input.value.trim()) u.searchParams.set('q', input.value.trim()); else u.searchParams.delete('q'); u.hash = ''; history.replaceState(null, '', u); } catch {}
  };
  input.addEventListener('input', type);
  form.addEventListener('submit', e => { e.preventDefault(); input.blur(); });
  wipe.addEventListener('click', () => { input.value = ''; type(); input.focus(); });
  chips.forEach(b => b.addEventListener('click', () => { kind = b.dataset.f; draw(); }));
  form.hidden = db.querySelector('.chips').hidden = false;
  input.value = new URLSearchParams(location.search).get('q') || '';
  draw();
});

let timer;
document.addEventListener('click', e => {
  $$('.menu[open]').forEach(m => { if (!m.contains(e.target) || e.target.closest('.menu a')) m.open = false; });
  const a = e.target.closest('a');
  if (!a) return;
  if (a.dataset.lang && location.search && a.getAttribute('href') !== '#') a.search = location.search;
  if (a.dataset.lang) try { localStorage.setItem('lang', a.dataset.lang); } catch {}
  if (a.dataset.soon) {
    e.preventDefault();
    const t = $$('.toast').find(x => x.parentNode.offsetParent !== null || x.parentNode === document.body) || $$('.toast')[0];
    t.textContent = a.dataset.soon; t.hidden = false;
    clearTimeout(timer); timer = setTimeout(() => t.hidden = true, 3500);
  }
});
addEventListener('keydown', e => { if (e.key === 'Escape') $$('.menu[open]').forEach(m => { m.open = false; m.firstElementChild.focus(); }); });
}
