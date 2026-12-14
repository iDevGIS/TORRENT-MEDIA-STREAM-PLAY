// What the page draws itself: elements, icons, a PC's picture, and the posters that stand in until the PC's own
// cover has come (the same drawn art as the phone app: picked by a hash of the video's id).
const SVG = 'http://www.w3.org/2000/svg';

/** h('div#id.a.b', {onclick, style, …}, ...children): text goes in as text, never as HTML. */
// One listener per element and event; what it calls is in el._on, so morph() can hand an element new handlers.
function dispatch(e) { const fn = this._on && this._on[e.type]; if (fn) return fn.call(this, e); }

/**
 * Makes `a` (on the page) look like `b` (just built) without replacing what is the same: nothing flickers, pictures
 * are not loaded again, animations do not start over, the scroll and the focus stay. An element with data-keep is
 * kept whole while its key is the same (a poster). Returns the element now on the page.
 */
export function morph(a, b) {
  if (a.nodeType !== b.nodeType || a.nodeName !== b.nodeName) { a.replaceWith(b); return b; }
  if (a.nodeType === 3) { if (a.data !== b.data) a.data = b.data; return a; }
  if (a.nodeType !== 1) return a;
  const ka = a.getAttribute('data-keep'), kb = b.getAttribute('data-keep');
  if (ka !== kb) { a.replaceWith(b); return b; }
  if (ka !== null) return a;
  if (a.namespaceURI !== 'http://www.w3.org/1999/xhtml') {          // an icon: small, compared whole
    if (a.outerHTML !== b.outerHTML) { a.replaceWith(b); return b; }
    return a;
  }
  for (const { name } of [...a.attributes]) if (!b.hasAttribute(name)) a.removeAttribute(name);
  for (const { name, value } of [...b.attributes]) if (a.getAttribute(name) !== value) a.setAttribute(name, value);
  for (const type of Object.keys(b._on || {})) if (!a._on || !a._on[type]) a.addEventListener(type, dispatch);
  a._on = b._on || null;
  if (a.nodeName === 'INPUT') { if (document.activeElement !== a && a.value !== b.value) a.value = b.value; return a; }
  const old = [...a.childNodes], fresh = [...b.childNodes];
  for (let i = 0; i < fresh.length; i++) { if (i < old.length) morph(old[i], fresh[i]); else a.append(fresh[i]); }
  for (let i = fresh.length; i < old.length; i++) old[i].remove();
  return a;
}

export function h(spec, attrs, ...kids) {
  const [head, ...classes] = spec.split('.');
  const [tag, id] = head.split('#');
  const el = document.createElement(tag || 'div');
  if (id) el.id = id;
  if (classes.length) el.className = classes.join(' ');
  if (attrs && (typeof attrs !== 'object' || attrs instanceof Node || Array.isArray(attrs))) { kids.unshift(attrs); attrs = null; }
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k.startsWith('on')) { (el._on || (el._on = {}))[k.slice(2)] = v; el.addEventListener(k.slice(2), dispatch); }
    else if (k === 'style') el.style.cssText = v;
    else if (k === 'value') el.value = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  add(el, kids);
  return el;
}

function add(el, kids) {
  for (const k of kids) {
    if (k === null || k === undefined || k === false) continue;
    if (Array.isArray(k)) add(el, k); else el.append(k instanceof Node ? k : document.createTextNode(String(k)));
  }
}

function s(tag, attrs) {
  const el = document.createElementNS(SVG, tag);
  for (const [k, v] of Object.entries(attrs)) el.setAttribute(k, v);
  return el;
}

export const I = {
  lock: 'M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3',
  eye: 'M2 12s3.6-6.5 10-6.5S22 12 22 12s-3.6 6.5-10 6.5S2 12 2 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z',
  key: 'M8 19a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM11 12l9-9M17 6l3 3M14 9l2.5 2.5',
  unlink: 'M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1 1M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1-1M4 4l16 16',
  wifiOff: 'M3 3l18 18M8.5 16.5a5 5 0 0 1 7 0M5 13a10 10 0 0 1 4.5-2.6M19 13a10 10 0 0 0-3.2-2.2M2 9.5A15 15 0 0 1 6.5 6.8M22 9.5A15 15 0 0 0 12 5.5M12 20v.01',
  play: 'M8 5.5v13a1 1 0 0 0 1.5.86l10.4-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z',
  pause: 'M7 5h3.5v14H7zM13.5 5H17v14h-3.5z',
  info: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 11v5M12 7.5v.5',
  search: 'M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4',
  back: 'M15 18l-6-6 6-6',
  cc: 'M3 6h18v12H3zM10 10.5a2 2 0 1 0 0 3M16 10.5a2 2 0 1 0 0 3',
  tune: 'M4 7h10M18 7h2M4 17h4M12 17h8M16 4.5v5M10 14.5v5',
  full: 'M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5',
  close: 'M6 6l12 12M18 6L6 18',
  globe: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM3 12h18M12 3c2.6 2.4 3.9 5.4 3.9 9s-1.3 6.6-3.9 9c-2.6-2.4-3.9-5.4-3.9-9S9.4 5.4 12 3z',
  shield: 'M12 3l8 3v6c0 4.5-3.4 8-8 9-4.6-1-8-4.5-8-9V6z',
  pen: 'M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4',
  phone: 'M7 2.5h10a1.5 1.5 0 0 1 1.5 1.5v16a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 20V4A1.5 1.5 0 0 1 7 2.5zM10.5 18.5h3',
  check: 'M5 12.5l4.5 4.5L19 7',
  heart: 'M12 20.5s-8-4.9-8-11a4.6 4.6 0 0 1 8-3.1A4.6 4.6 0 0 1 20 9.5c0 6.1-8 11-8 11z',
  send: 'M4 12l16-7.5-5.5 15.5-3.2-6.3zM11.3 13.7L20 4.5',
  share: 'M12 15V3.5M7.5 8L12 3.5 16.5 8M5 12.5V19a1.5 1.5 0 0 0 1.5 1.5h11A1.5 1.5 0 0 0 19 19v-6.5',
  sound: 'M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9a4.2 4.2 0 0 1 0 6M18 6.5a7.8 7.8 0 0 1 0 11',
  mute: 'M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9.5l5 5M20.5 9.5l-5 5',
  down: 'M6 9l6 6 6-6',
  live: 'M7.8 16.2a6 6 0 0 1 0-8.4M16.2 7.8a6 6 0 0 1 0 8.4M5 19a10 10 0 0 1 0-14M19 5a10 10 0 0 1 0 14M12 13.2a1.2 1.2 0 1 0 0-2.4 1.2 1.2 0 0 0 0 2.4z',
  gear: 'M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 13.5l1.6 1.2-2 3.4-1.9-.7a7.6 7.6 0 0 1-2.2 1.3L14.5 21h-4l-.4-2.3a7.6 7.6 0 0 1-2.2-1.3l-1.9.7-2-3.4 1.6-1.2a7.7 7.7 0 0 1 0-3l-1.6-1.2 2-3.4 1.9.7a7.6 7.6 0 0 1 2.2-1.3L10.5 3h4l.4 2.3a7.6 7.6 0 0 1 2.2 1.3l1.9-.7 2 3.4-1.6 1.2a7.7 7.7 0 0 1 0 3z',
  back10: 'M4 12a8 8 0 1 0 2.6-5.9M4 4v4h4M10 10v5M13 10h2a1 1 0 0 1 1 1v3a1 1 0 0 1-1 1h-2z',
  fwd10: 'M20 12a8 8 0 1 1-2.6-5.9M20 4v4h-4M9 10v5M12 10h2a1 1 0 0 1 1 1v3a1 1 0 0 1-1 1h-2z',
  plus: 'M12 6v12M6 12h12',
  minus: 'M6 12h12',
  prev: 'M18.5 5.7v12.6a.8.8 0 0 1-1.25.66l-9-6.3a.8.8 0 0 1 0-1.32l9-6.3a.8.8 0 0 1 1.25.66zM5 5h2.2v14H5z',
  next: 'M5.5 5.7v12.6a.8.8 0 0 0 1.25.66l9-6.3a.8.8 0 0 0 0-1.32l-9-6.3a.8.8 0 0 0-1.25.66zM16.8 5H19v14h-2.2z',
  // playlists: the list with a play mark, the two ways through it, the handle a row is moved by, the bin
  list: 'M4 6h12M4 11h12M4 16h7M15.5 14.2v6.1l5-3.05z',
  shuffle: 'M3 7h3.2c5.2 0 6.4 10 11.6 10H21M18 14l3 3-3 3M3 17h3.2c1.7 0 3-.9 4.1-2.4M21 7h-3.2c-1.7 0-3 .9-4.1 2.4M18 4l3 3-3 3',
  crossfade: 'M3 7c7 0 11 10 18 10M3 17c7 0 11-10 18-10',
  repeat: 'M17 2.5 20.5 6 17 9.5M3.5 11V9.5A3.5 3.5 0 0 1 7 6h13.5M7 21.5 3.5 18 7 14.5M20.5 13v1.5A3.5 3.5 0 0 1 17 18H3.5',
  repeat1: 'M17 2.5 20.5 6 17 9.5M3.5 11V9.5A3.5 3.5 0 0 1 7 6h13.5M7 21.5 3.5 18 7 14.5M20.5 13v1.5A3.5 3.5 0 0 1 17 18H3.5M11 10.6l1.6-1.1v5.2',
  grip: 'M9 6h.01M15 6h.01M9 12h.01M15 12h.01M9 18h.01M15 18h.01',
  trash: 'M4 7h16M9 7V4.5h6V7M6.5 7l1 13h9l1-13M10 11v5.5M14 11v5.5',
  hand: 'M8 11V5.5a1.5 1.5 0 0 1 3 0V10m0-.5v-5a1.5 1.5 0 0 1 3 0V10m0-3.5a1.5 1.5 0 0 1 3 0V14a7 7 0 0 1-7 7 6 6 0 0 1-5-2.7L3.5 14a1.5 1.5 0 0 1 2.4-1.8L8 14.5',
  // a PC's picture (deck/server.py LOOK_ICONS; the same paths as the PC's PcLook.qml and the phone's pc_look.dart)
  screen: 'M4.5 4.5h15a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2zM8 21h8M12 17.5V21',
  telly: 'M3.5 7.5h17a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-17a1 1 0 0 1-1-1v-10a1 1 0 0 1 1-1zM8 3l4 4.5L16 3',
  laptop: 'M5 6.5A1.5 1.5 0 0 1 6.5 5h11A1.5 1.5 0 0 1 19 6.5V15H5zM2.5 18.5h19',
  home: 'M4 10.5L12 4l8 6.5V20h-5.5v-5.5h-5V20H4z',
  film: 'M4 4h16v16H4zM8 4v16M16 4v16M4 9h4M4 15h4M16 9h4M16 15h4',
  note: 'M9 18V5.5l11-2V16M9 18a3 3 0 1 1-6 0a3 3 0 1 1 6 0zM20 16a3 3 0 1 1-6 0a3 3 0 1 1 6 0z',
  gamepad: 'M7.5 8h9a4.5 4.5 0 0 1 4.4 5.5l-.8 3.4a2 2 0 0 1-3.4.9L14.5 15h-5l-2.2 2.8a2 2 0 0 1-3.4-.9l-.8-3.4A4.5 4.5 0 0 1 7.5 8zM8 10.5v3M6.5 12h3M15.5 11.5h.01M17.5 13h.01',
  star: 'M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8L3.5 9.7l5.9-.8z',
};

/** An icon. opts: {fill: true for a solid one, stroke: width, label: for screen readers}. */
export function ico(name, size = 18, opts = {}) {
  const svg = s('svg', { width: size, height: size, viewBox: '0 0 24 24', fill: opts.fill ? 'currentColor' : 'none' });
  if (!opts.fill) for (const [k, v] of [['stroke', 'currentColor'], ['stroke-width', opts.stroke || 2.1], ['stroke-linecap', 'round'], ['stroke-linejoin', 'round']]) svg.setAttribute(k, v);
  if (opts.label) svg.setAttribute('aria-label', opts.label); else svg.setAttribute('aria-hidden', 'true');
  svg.append(s('path', { d: I[name] || I.info }));
  return svg;
}

/** The line of a route card: dashes that run from the PC to this browser. */
export function flow() {
  // a beam from the PC to this browser: light runs along it, and a lock sits on it (the line is encrypted)
  return h('span.flow', { 'aria-hidden': 'true' },
    h('i.rail'), h('i.comet'), h('i.comet.b'), h('i.comet.c'),
    h('span.seal', ico('lock', 11, { stroke: 2.4 })));
}

const LOOK_ICONS = { screen: 'screen', tv: 'telly', laptop: 'laptop', home: 'home', film: 'film', music: 'note', game: 'gamepad', star: 'star' };
const LOOK_COLORS = {
  violet: ['#9B8CF2', '#8AA6F2'], sky: ['#8AB8F2', '#8FD6E3'], mint: ['#7FD6A8', '#6CCFC0'], lime: ['#C7E07A', '#8FD68A'],
  amber: ['#F3C27A', '#EFA07A'], coral: ['#F09A8A', '#EE7B8C'], pink: ['#F29AC8', '#C79BF2'], slate: ['#A7B0C4', '#7E889E'],
};

/** A PC's picture: its icon on its colour (a PC that sends none gets the screen on violet). */
export function look(lk, size, radius) {
  const [a, b] = LOOK_COLORS[lk && lk.color] || LOOK_COLORS.violet;
  const el = h('span.look', { style: `width:${size}px;height:${size}px;border-radius:${radius}px;background:linear-gradient(135deg,${a},${b})` });
  el.append(ico(LOOK_ICONS[lk && lk.icon] || 'screen', Math.round(size * 0.5), { stroke: 2.2 }));
  return el;
}

const ART = (() => {
  const a = {
    tos: { s1: '#1A0B2E', s2: '#C96A8C', sun: '#F7C59A', cx: 140, cy: 108, r: 28, stars: 0.7, bf: '#5A2A4C', ff: '#14051C',
      back: 'M0 232V196h14v-28h12v18h10v-44h16v34h10v-22h14v38h12v-58h18v48h10v-28h14v32h12v-18h14v30h12v-10h12V300H0z',
      front: 'M0 262v-22h20v-16h18v26h22v-34h16v30h28v-20h20v24h24v-14h18v18h34V300H0z' },
    sintel: { s1: '#03101C', s2: '#2B7A9B', sun: '#E8F8FF', cx: 58, cy: 78, r: 15, stars: 0.9, bf: '#174A63', ff: '#06202F',
      back: 'M0 220L40 150 70 190 110 116 150 185 175 156 200 190V300H0z', front: 'M0 262L50 212 90 244 140 198 200 250V300H0z' },
    bbb: { s1: '#9FD3EE', s2: '#F6E7B0', sun: '#FFF7D6', cx: 150, cy: 70, r: 22, stars: 0, bf: '#8DB86A', ff: '#4E7A3A',
      back: 'M0 212Q50 168 100 198T200 188V300H0z', front: 'M0 252Q60 214 120 244T200 232V300H0z' },
    cosmos: { s1: '#0E0424', s2: '#7A4C93', sun: '#F4C59C', cx: 108, cy: 118, r: 40, stars: 1, bf: '#3B0D4F', ff: '#160420',
      back: 'M0 238Q100 198 200 238V300H0z', front: 'M0 270Q100 244 200 270V300H0z' },
    spring: { s1: '#FFE4F1', s2: '#EFA0AE', sun: '#FFFFFF', cx: 68, cy: 98, r: 20, stars: 0, bf: '#EBA8C8', ff: '#A2557A',
      back: 'M0 214Q40 178 90 204T200 194V300H0z', front: 'M0 254Q70 218 130 248T200 238V300H0z' },
    ed: { s1: '#0B1220', s2: '#475569', sun: '#CBD5E1', cx: 100, cy: 106, r: 30, stars: 0.5, bf: '#1E293B', ff: '#020617',
      back: 'M0 230h30v-40h20v25h30v-55h25v45h20v-30h25v40h30v-20h20V300H0z', front: 'M0 266Q100 240 200 266V300H0z' },
  };
  const tint = (base, o) => ({ ...a[base], ...o });
  return [a.tos, a.sintel, a.bbb, a.cosmos, a.spring, a.ed,
    tint('tos', { s1: '#101A2E', s2: '#5B7BA6', sun: '#E9D8A6', bf: '#2A3B57', ff: '#0B1322', cx: 60, cy: 96 }),
    tint('sintel', { s1: '#0E1F17', s2: '#5E9A78', sun: '#F3E6B4', bf: '#2E5A44', ff: '#0F2A1F', stars: 0.3 }),
    tint('cosmos', { s1: '#2A1810', s2: '#A9765A', sun: '#F4D3A8', bf: '#5A3A2A', ff: '#22140D', stars: 0.2 }),
    tint('ed', { s1: '#1E0E12', s2: '#9C5A63', sun: '#F2B8A8', bf: '#4A2329', ff: '#160709' }),
    tint('bbb', { s1: '#F2C9A0', s2: '#F7E4C2', sun: '#FFF4DE', bf: '#C99A6B', ff: '#8C6440' }),
    tint('spring', { s1: '#CFE3FF', s2: '#9BB8F0', sun: '#FFF3C4', bf: '#7E9BD6', ff: '#3E5A99', cx: 140 })];
})();

function hash(text) {
  let x = 2166136261;
  for (let i = 0; i < text.length; i++) { x ^= text.charCodeAt(i); x = Math.imul(x, 16777619); }
  return x >>> 0;
}

let uid = 0;

/** The drawn art for an id, filling its box. */
function drawn(id, music) {
  const n = hash(String(id)), a = ART[n % ART.length], u = 'p' + (++uid);
  const svg = s('svg', { viewBox: '0 0 200 300', preserveAspectRatio: 'xMidYMid slice', 'aria-hidden': 'true' });
  const defs = s('defs', {});
  const sky = s('linearGradient', { id: u + 's', x1: 0, y1: 0, x2: 0, y2: 1 });
  sky.append(s('stop', { offset: 0, 'stop-color': a.s1 }), s('stop', { offset: 1, 'stop-color': a.s2 }));
  const glow = s('radialGradient', { id: u + 'g' });
  glow.append(s('stop', { offset: 0, 'stop-color': a.sun, 'stop-opacity': 0.55 }), s('stop', { offset: 1, 'stop-color': a.sun, 'stop-opacity': 0 }));
  defs.append(sky, glow);
  svg.append(defs, s('rect', { width: 200, height: 300, fill: `url(#${u}s)` }));
  for (let i = 0; i < 14 && a.stars; i++) {
    const r = hash(id + ':' + i);
    svg.append(s('circle', { cx: r % 200, cy: (r >>> 8) % 170, r: 0.5 + ((r >>> 16) % 10) / 12, fill: '#fff', opacity: a.stars * (0.3 + ((r >>> 20) % 6) / 10) }));
  }
  svg.append(s('circle', { cx: a.cx, cy: a.cy, r: a.r * 3.2, fill: `url(#${u}g)` }), s('circle', { cx: a.cx, cy: a.cy, r: a.r, fill: a.sun }));
  if (music) {
    // an album: a record over sound bars
    for (let i = 0; i < 16; i++) {
      const hgt = 16 + (hash(id + '#' + i) % 54);
      svg.append(s('rect', { x: 8 + i * 11.6, y: 262 - hgt, width: 7, height: hgt, rx: 3.5, fill: a.ff, opacity: 0.85 }));
    }
    svg.append(s('rect', { x: 0, y: 262, width: 200, height: 38, fill: a.ff }),
      s('circle', { cx: 100, cy: 150, r: 46, fill: '#0b0c12', opacity: 0.92 }), s('circle', { cx: 100, cy: 150, r: 34, fill: 'none', stroke: '#fff', 'stroke-opacity': 0.12 }),
      s('circle', { cx: 100, cy: 150, r: 15, fill: a.sun }), s('circle', { cx: 100, cy: 150, r: 3, fill: '#0b0c12' }));
  } else {
    svg.append(s('path', { d: a.back, fill: a.bf }), s('path', { d: a.front, fill: a.ff }));
  }
  return svg;
}

/**
 * A poster for a video (or `id` "lid:index" for an episode or a track). `cover` is a promise of the PC's picture
 * (a blob: URL, or null when there is none or it can't be fetched now).
 */
export function poster(id, opts = {}) {
  const el = h('span.poster' + (opts.album ? '.album' : ''));
  el.setAttribute('data-keep', [id, opts.artOf || '', opts.music ? 1 : 0, opts.album ? 1 : 0, opts.cover ? 1 : 0].join('|'));
  el.append(drawn(opts.artOf || id, opts.music));
  if (opts.cover) {
    opts.cover.then((url) => {
      if (!url) return;
      const img = h('img', { alt: '', decoding: 'async', draggable: 'false' });
      img.onload = () => img.classList.add('in');
      img.src = url;
      el.append(img);
    });
  }
  return el;
}
