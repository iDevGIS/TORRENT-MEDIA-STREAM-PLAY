// TMSP Link: the page a Link member opens at link.idevgis.com/<the PC's address>. A viewer only: it lists what
// is on the PC and plays it; it never runs the PC. Screens as DESIGN/tmsp-deck/project/Web.dc.html (board 10):
// the door (an invite, an invite key, a dead link, a PC that is away), the library, the player, "you".
// The connection is core/deck.js; this file only draws. Text from the PC goes in as text (art.js h()), never as HTML.
import { flow, h, ico, look, morph, poster } from './art.js';
import { Deck, KEY_TRIES, KEY_WAIT } from './core/deck.js';
import { LiveSeat } from './core/live.js';
import { cleanSeconds, MAX as FADE_MAX, SECONDS as FADE_SECONDS, stage as fadeStage } from './core/fade.js';
import { playOrder, startPlace, stepPlayable } from './core/queue.js';
import { cleanKey } from './core/tmsp.js';
import { t, setLang } from './i18n.js';
import { canFade, Player } from './player.js';
import { appLink, inApp, OUT, parseInvite, parseTarget, targetHash } from './share.js';
import { Spectrum } from './spectrum.js';
import { FilmStrip } from './strip.js';
import { BUILD, VERSION } from './version.js';

const root = document.getElementById('app');
const local = ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname);

// ---- what this browser keeps: its place on each PC (the token), and how it likes the page ----
function saved(key, fallback) {
  try { const v = JSON.parse(localStorage.getItem(key)); return v === null || v === undefined ? fallback : v; } catch { return fallback; }
}
function save(key, value) {
  try { if (value === null) localStorage.removeItem(key); else localStorage.setItem(key, JSON.stringify(value)); } catch { /* private mode: lives as long as the tab */ }
}
const prefs = saved('tmsp.link.prefs', {});
const setPref = (k, v) => { prefs[k] = v; save('tmsp.link.prefs', prefs); };

function applyTheme() {
  const pick = prefs.theme === 'light' || prefs.theme === 'dark' ? prefs.theme : (matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark');
  document.documentElement.dataset.theme = pick;
  const meta = document.querySelector('meta[name=theme-color]');
  if (meta) meta.content = pick === 'light' ? '#F7F6FA' : '#0E0F17';
}
matchMedia('(prefers-color-scheme: light)').addEventListener('change', applyTheme);
applyTheme();
setLang(navigator.language);
document.documentElement.lang = navigator.language.toLowerCase().startsWith('th') ? 'th' : 'en';

function browser() {
  const ua = navigator.userAgent;
  const name = /Edg\w*\//.test(ua) ? 'Edge' : /OPR\//.test(ua) ? 'Opera' : /SamsungBrowser/.test(ua) ? 'Samsung Internet'
    : /FxiOS|Firefox\//.test(ua) ? 'Firefox' : /CriOS|Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Browser';
  const os = /iPhone|iPod/.test(ua) ? 'iPhone' : /iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1) ? 'iPad'
    : /Android/.test(ua) ? 'Android' : /Windows/.test(ua) ? 'Windows' : /Macintosh/.test(ua) ? 'Mac' : /Linux|CrOS/.test(ua) ? 'Linux' : '';
  return { name, os };
}
const me = () => (prefs.name || '').trim();
const intro = () => ({ name: me().slice(0, 24) || browser().name, browser: browser().name, os: browser().os, app: VERSION, build: BUILD });

// ---- the address: /<rid>, an invite in #i=, and (on a developer's own machine only) another relay ----
const rid = (location.pathname.split('/')[1] || '');
const hashInvite = parseInvite(location.hash);
let relay = (location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host;
if (local) {
  const dev = new URLSearchParams(location.search).get('relay') || sessionStorage.getItem('tmsp.link.relay');
  if (dev && /^wss?:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(dev)) { relay = dev; sessionStorage.setItem('tmsp.link.relay', dev); }
}

const ui = {
  view: 'library',          // library | player | live  (when online)
  room: null,               // the PC's live room as this browser sees it (null: none, or not for this browser)
  chat: [], liveHere: false, liveSub: '',
  sheet: '',                // '' | me | quality | add (to a playlist)
  tab: 'home',              // the library's page: home | lists (this browser's playlists)
  lists: null,              // the playlists (null: not fetched yet)
  shared: [],               // the others' playlists, each with `by`
  plist: null,              // the playlist that is open: {id, name, items (null while fetching)}
  plNew: '', plRename: false, plDel: false, drag: null,
  add: null,                // what the Add to playlist sheet puts in: {picks: [[video, file]], label}
  queue: null,              // the playlist that plays: {id, name, items, order, pos}  (core/queue.js)
  videos: null,             // the library (null: not fetched yet)
  search: null,             // null: closed; else the text
  hero: 0,                  // the hero's slide
  open: null,               // the player's video: {row, list (episodes / tracks, null while fetching)}
  keyDraft: '', keyWrong: '', joining: false, renaming: false, leaveArmed: false,
  drawn: '',                // what the screen under the sheets shows now (redrawn only when this changes)
  goto: parseTarget(location.hash),   // a share link's video, track and second: opened once the library is here
};

if (!/^[A-Za-z0-9_-]{22}$/.test(rid)) {
  root.replaceChildren(aurora(), gateCard({ icon: 'unlink', tone: 'err', over: t('No way in'), name: 'TMSP Link',
    title: t("This link doesn't work"), text: t('The address is not complete. Open the link the owner of the PC sent you, whole.') }));
  throw new Error('no address');
}

const storeKey = 'tmsp.link.' + rid;
const deck = new Deck({ rid, relay, invite: hashInvite, intro,
  store: { get: () => saved(storeKey, null), set: (v) => save(storeKey, v), clear: () => save(storeKey, null) } });

const media = h('video', { playsinline: true, 'webkit-playsinline': true, preload: 'auto', disablepictureinpicture: true });
const player = new Player(deck, media, (what) => {
  if (what === 'ended') return void nextUp();
  if (ui.view === 'player') drawStage();
});

// ---- covers: the PC's pictures, read through the tunnel once the browser is straight to the PC ----
const covers = new Map();
function cover(id, has) {
  if (!has) return null;
  if (covers.has(id)) return covers.get(id);
  const tunnel = deck.tunnel, base = deck.state.covers;
  if (!tunnel || !base) return null;
  const p = tunnel.get(base + encodeURIComponent(id)).then(
    (r) => (r.status === 200 && r.body.length ? URL.createObjectURL(new Blob([r.body], { type: r.headers['content-type'] || 'image/jpeg' })) : null),
    () => { covers.delete(id); return null; });
  covers.set(id, p);
  return p;
}

// ---- words for numbers ----
const two = (n) => String(n).padStart(2, '0');
function clock(sec) {
  sec = Math.max(0, Math.floor(sec || 0));
  const hh = Math.floor(sec / 3600), mm = Math.floor((sec % 3600) / 60), ss = sec % 60;
  return hh ? `${hh}:${two(mm)}:${two(ss)}` : `${two(mm)}:${two(ss)}`;
}
function size(bytes) {
  if (!(bytes > 0)) return '';
  return bytes >= 1e9 ? (bytes / 1e9).toFixed(1) + ' GB' : Math.max(1, Math.round(bytes / 1e6)) + ' MB';
}
function left(pos) {
  const s = Math.max(0, (pos.d || 0) - (pos.p || 0));
  return s >= 3600 ? t('{h} h {m} min left', { h: Math.floor(s / 3600), m: Math.round((s % 3600) / 60) }) : t('{n} min left', { n: Math.max(1, Math.round(s / 60)) });
}
const span = (sec) => (sec >= 3600 ? t('{h} h {m} min', { h: Math.floor(sec / 3600), m: Math.round((sec % 3600) / 60) }) : t('{n} min', { n: Math.max(1, Math.round(sec / 60)) }));
const pct = (pos) => (pos && pos.d > 0 ? Math.min(100, Math.round((pos.p / pos.d) * 100)) : 0);
const started = (pos) => !!pos && pos.p > 5 && !pos.w && pos.d > 0;
function day(epoch) {
  if (!(epoch > 0)) return '';
  try { return new Date(epoch * 1000).toLocaleDateString(undefined, { day: 'numeric', month: 'short' }); } catch { return ''; }
}

// ---- pieces ----
function aurora() { return h('div.aurora', { 'aria-hidden': 'true' }, h('i'), h('i')); }

function toast(text) {
  for (const old of root.querySelectorAll('.toast')) old.remove();
  const el = h('div.toast', { role: 'status' }, text);
  root.append(el);
  setTimeout(() => el.remove(), 3200);
}

function gateCard(g) {
  const tones = { err: 'var(--err)', amber: 'var(--amber)', accent: 'var(--accent-ink)' };
  const tile = g.look
    ? h('span.gate-tile', { style: 'background:none' }, look(g.look, 52, 16))
    : h('span.gate-tile' + (g.spin ? '.spin' : ''), { style: `color:${tones[g.tone] || tones.accent}` }, ico(g.icon, 25, { stroke: 2 }));
  return h('div.screen.gate', h('div.gate-card.glass',
    h('div.gate-top', h('img', { src: '/_/logo.svg', width: 30, height: 30, alt: '' }), 'TMSP Link', h('span.grow'),
      h('span.pill', ico('eye', 12, { stroke: 2.2 }), t('Watch only'))),
    h('div.gate-who', tile, h('div.grow', h('div.over', g.over), h('div.gate-name.sora', g.name))),
    h('div.gate-title.sora', g.title),
    h('div.gate-text', g.text),
    g.body || null,
    g.foot ? h('div.gate-foot', g.foot) : null));
}

// ---- the door ----
function keyState() {
  const k = saved(storeKey + '.tries', { n: 0, until: 0 });
  if (k.until && k.until <= Date.now() / 1000) return { n: 0, until: 0 };
  return k;
}

function nameField() {
  return h('label.field', t('Your name'),
    h('input', { type: 'text', maxlength: 24, autocomplete: 'nickname', placeholder: t('So the owner knows who this is'), value: prefs.name || '',
      oninput: (e) => setPref('name', e.target.value) }));
}

async function doJoin(kind, secret) {
  if (ui.joining) return;
  ui.joining = true; ui.keyWrong = '';
  draw(true);
  const why = await deck.join(kind, secret);
  ui.joining = false;
  if (!why) {
    save(storeKey + '.tries', null);
    ui.keyDraft = '';
    if (location.hash) history.replaceState(history.state, '', location.pathname + location.search);    // the invite is spent: out of the address bar
    return;                                     // deck says "online": the library draws
  }
  if (kind === 'key') {
    if (why === 'bad_invite' || why === 'used' || why === 'expired') {
      const k = keyState();
      k.n += 1;
      if (k.n >= KEY_TRIES) { k.n = 0; k.until = Math.floor(Date.now() / 1000) + KEY_WAIT; }
      save(storeKey + '.tries', k);
      ui.keyWrong = why === 'bad_invite' ? 'wrong' : why;
    } else ui.keyWrong = why;                   // locked | full | offline | …
  } else if (!['used', 'expired', 'bad_invite'].includes(why)) {
    toast(why === 'full' ? t('This PC has all the Link members it can take.') : t("Couldn't reach the PC. Try again."));
  }
  draw(true);
}

function keyAlert() {
  const k = keyState(), w = ui.keyWrong;
  const mins = (until) => Math.max(1, Math.ceil((until - Date.now() / 1000) / 60));
  if (k.until) return t('Too many wrong keys. Try again in {n} min.', { n: mins(k.until) });
  if (!w) return '';
  if (w === 'wrong') return t("That key didn't work. {n} tries left.", { n: KEY_TRIES - k.n });
  if (w === 'used') return t('That key was already used. Ask for a new one.');
  if (w === 'expired') return t('That key has run out. Ask for a new one.');
  if (w === 'locked') return t('Too many wrong keys were tried on this PC. Try again in {n} min.', { n: mins(deck.until) });
  if (w === 'full') return t('This PC has all the Link members it can take.');
  if (w === 'short') return t('A key is 8 letters and numbers, like K7QM-3XPA.');
  return t("Couldn't reach the PC. Try again.");
}

function gate() {
  const pc = deck.pc.name || t('a PC'), lk = deck.pc.name ? deck.pc.look : null;
  const s = deck.status;
  if (s === 'join') {
    return gateCard({ look: lk || {}, over: t('An invite from'), name: pc, title: t('Watch its videos here'),
      text: t('You are invited to watch what is on this PC, in this browser. Nothing to install.'),
      body: [nameField(), h('button.cta.tap', { type: 'button', disabled: ui.joining, onclick: () => doJoin('link', deck.invite) }, ui.joining ? t('Joining…') : t('Join'))],
      foot: t('The invite works once: this browser becomes the member. Use the same browser to come back.') });
  }
  if (s === 'key') {
    const k = keyState(), alert = keyAlert();
    const go = () => {
      if (!cleanKey(ui.keyDraft)) { ui.keyWrong = 'short'; return draw(true); }
      doJoin('key', ui.keyDraft);
    };
    const over = deck.why === 'used' ? t('This invite was already used for') : deck.why ? t("This invite doesn't work any more for") : t('To watch');
    const text = deck.why === 'used' ? t('Another browser opened this link first. Ask the owner of the PC for an invite key: it works once.')
      : deck.why ? t('The invite has run out or was cancelled. Ask the owner of the PC for an invite key: it works once.')
        : t('This browser is not a member yet. Ask the owner of the PC for an invite key: it works once.');
    return gateCard({ icon: 'key', over, name: pc, title: t('Enter an invite key'), text,
      body: [
        h('label.field.key' + (alert ? '.wrong' : ''), t('Invite key'),
          h('input.mono', { type: 'text', maxlength: 9, placeholder: 'XXXX-XXXX', autocapitalize: 'characters', autocomplete: 'off', autocorrect: 'off', spellcheck: 'false',
            value: ui.keyDraft, disabled: !!k.until,
            oninput: (e) => {
              const raw = e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 8);
              ui.keyDraft = raw.length > 4 ? raw.slice(0, 4) + '-' + raw.slice(4) : raw;
              e.target.value = ui.keyDraft;
              if (ui.keyWrong) { ui.keyWrong = ''; draw(true); }
            },
            onkeydown: (e) => { if (e.key === 'Enter') go(); } })),
        alert ? h('div.alert', { role: 'alert' }, alert) : null,
        nameField(),
        h('button.cta.tap', { type: 'button', disabled: ui.joining || !!k.until, onclick: go }, ui.joining ? t('Joining…') : t('Join with the key')),
      ],
      foot: t('Opened the link yourself, in another browser? Go back to that one: it is the member.') });
  }
  if (s === 'gone') {
    return gateCard({ icon: 'unlink', tone: 'err', over: t('No way in to'), name: pc,
      title: deck.why === 'left' ? t('This browser has left') : t("This link doesn't work any more"),
      text: deck.why === 'left' ? t('It is no longer a member of this PC. To come back, ask the owner for a new invite.')
        : t('The owner made a new address for the PC, or removed this browser. Ask them for a new invite.'),
      foot: t('Nothing is kept here: your place and what you watched were on the PC.') });
  }
  if (s === 'blocked') {
    return gateCard({ icon: 'hand', tone: 'amber', over: t('Paused by'), name: pc, title: t('The owner has paused this browser'),
      text: t('You are still a member, but the owner of the PC has stopped this browser for now. This page opens by itself when they let it back in.'),
      foot: t('Trying again every little while…') });
  }
  if (s === 'offline') {
    return gateCard({ icon: 'wifiOff', tone: 'amber', spin: true, over: t('Waiting for'), name: pc, title: t("The PC isn't online"),
      text: deck.member
        ? t('Its app is closed, or the PC is asleep or has no internet. This page keeps trying and opens by itself when the PC is back.')
        : t('Its app is closed, the PC is asleep or has no internet, or this address is not in use any more. This page keeps trying.'),
      foot: t('Trying again every few seconds…') });
  }
  return gateCard({ look: lk, icon: 'telly', spin: true, over: t('Reaching'), name: pc, title: t('Connecting…'), text: t('Finding the way to the PC.') });
}

// ---- the library ----
async function refresh() {
  if (deck.status !== 'online') return;
  const a = await deck.paged('library', {}, 'videos');
  if (!a.ok) return;
  ui.videos = a.r.videos;
  if (ui.open) { const now = ui.videos.find((v) => v.id === ui.open.row.id); if (now) ui.open.row = now; }
  if (ui.view === 'library') draw();
  follow();
}

// ---- share links: #/<video>/<track>/<seconds> ----
// "?openExternalBrowser=1" was for LINE (share.js OUT): out of the address bar once the page is open
if (/^\?openExternalBrowser=1$/.test(location.search)) history.replaceState(history.state, '', location.pathname + location.hash);

// A chat program's own browser keeps a link to itself, so the phone never offers the app: say so, with a link only
// the app answers. Outside #app: the screens are redrawn under it. Gone at a tap on its x.
if (ui.goto && /^[A-Za-z0-9_-]{22}$/.test(rid) && inApp(navigator.userAgent)) {
  const bar = h('div.appbar', { role: 'region', 'aria-label': 'TMSP Deck' },
    h('span.grow', t('Have TMSP Deck on this phone?')),
    h('a.tap', { href: appLink(rid, ui.goto) }, t('Open in TMSP Deck')),
    h('button.x.tap', { type: 'button', 'aria-label': t('Close'), onclick: () => bar.remove() }, ico('close', 14, { stroke: 2.3 })));
  document.body.append(bar);
}
/** Opens what the address asked for, once: the library has to be here first (and the way in, for a new member). */
function follow() {
  const g = ui.goto;
  if (!g || !ui.videos || deck.status !== 'online') return;
  ui.goto = null;
  const row = ui.videos.find((v) => v.id === g.id);
  if (!row) { address(); return toast(t("The video in this link isn't in this library.")); }
  if (ui.view === 'live') return;
  if (ui.open && ui.open.row.id === row.id) {
    if (g.track >= 0 && row.episodes >= 2 && g.track !== player.episode) { player.start(row, g.track, g.t >= 0 ? { position: g.t } : {}); drawList(); }
    else if (g.t >= 0) player.seek(g.t);
    return;
  }
  if (ui.open) { player.stop(); ui.open = null; ui.view = 'library'; }
  // the page under the player is the library: its address loses the link, or going back to it (the Library
  // button does) would read the link again and open the player once more
  history.replaceState(history.state, '', location.pathname + location.search);
  openPlayer(row, true, g);
}

/** The link to what plays now (`at`: with the second it is at). */
function shareUrl(at) {
  const o = ui.open;
  if (!o) return location.origin + '/' + rid;
  const many = o.row.episodes >= 2;
  return location.origin + '/' + rid + OUT + targetHash({ id: o.row.id, track: many ? player.episode : -1, t: at && player.phase === 'ready' ? media.currentTime || 0 : -1 });
}

/** The address bar says what is open (the video and its track), so the address itself can be passed on. */
function address() {
  if (deck.status !== 'online' || ui.goto) return;
  const want = ui.view === 'player' && ui.open ? shareUrl(false).slice((location.origin + '/' + rid + OUT).length) : '';
  if (want === location.hash) return;
  if (!want && !parseTarget(location.hash)) return;            // an invite still being used stays
  history.replaceState(history.state, '', location.pathname + location.search + want);
}

async function share() {
  const url = shareUrl(true), title = ui.open ? ui.open.row.title : 'TMSP Link';
  if (navigator.share && matchMedia('(pointer: coarse)').matches) {
    try { await navigator.share({ title, url }); } catch { /* closed without sharing */ }
    return;
  }
  try { await navigator.clipboard.writeText(url); toast(t('Link copied. Whoever opens it starts where you are.')); }
  catch { toast(t("The link couldn't be copied.")); }
}


function stateWord(v) {
  const p = Math.round(v.progress * 100);
  if (v.state === 'ready') return '';
  if (v.state === 'paused') return t('paused on the PC at {n}%', { n: p });
  if (v.state === 'waiting') return t('getting ready on the PC');
  if (v.state === 'error') return t('a problem on the PC');
  return t('{n}% on the PC', { n: p });
}

function tile(v) {
  const busy = v.state !== 'ready', many = v.episodes >= 2;
  const sub = busy ? stateWord(v) : [many ? (v.music ? t('{n} tracks', { n: v.episodes }) : t('{n} episodes', { n: v.episodes })) : '', size(v.size)].filter(Boolean).join(' · ');
  const shown = started(v.me) ? pct(v.me) : 0;
  return h('button.tile.tap' + (v.music ? '.music' : ''), { type: 'button', onclick: () => openPlayer(v, true) },
    h('span.frame', poster(v.id, { music: v.music, cover: cover(v.id, v.cover) }),
      busy ? h('span.badge.glass', h('span.dot'), Math.round(v.progress * 100) + '%') : null,
      many && !v.music ? h('span.eps', t('{n} EP', { n: v.episodes })) : null,
      busy ? h('span.under', h('i', { style: `width:${Math.round(v.progress * 100)}%` })) : shown ? h('span.under', h('i', { style: `width:${shown}%` })) : null),
    h('b.clip', v.title), h('small.clip', sub || ' '));
}

function contCard(v) {
  return h('button.cont.tap', { type: 'button', onclick: () => openPlayer(v, true) },
    poster(v.id, { music: v.music, cover: cover(v.id, v.cover) }), h('span.shade'),
    h('span.row', h('span.play', ico('play', 17, { fill: true })), h('span.grow', h('b.clip', v.title), h('small', left(v.me)))),
    h('span.under', h('i', { style: `width:${pct(v.me)}%` })));
}

function topbar() {
  const direct = deck.via === 'p2p';
  const line = direct ? t('Straight to the PC') : t('Through the relay');
  const bar = h('div.topbar');
  if (ui.search !== null) {
    const input = h('input.search.glass', { type: 'search', placeholder: t('Search this PC'), value: ui.search, 'aria-label': t('Search'),
      oninput: (e) => { ui.search = e.target.value; drawShelves(); } });
    bar.append(input, h('button.round.tap.glass', { type: 'button', 'aria-label': t('Close search'), onclick: () => { ui.search = null; draw(true); } }, ico('close', 16, { stroke: 2.3 })));
    setTimeout(() => input.focus(), 0);
    return bar;
  }
  bar.append(
    h('span.chip-pc.glass', look(deck.pc.look, 28, 9),
      h('span.grow', h('b.clip', deck.pc.name || 'PC'), h('small', h('span.dot' + (direct ? '' : '.amber')), h('span#line', line + (deck.ms ? ` · ${deck.ms} ms` : ''))))),
    h('span.grow'),
    h('button.round.tap.glass', { type: 'button', 'aria-label': t('Search'), onclick: () => { ui.search = ''; draw(true); } }, ico('search', 16, { stroke: 2.2 })),
    h('span.role.glass', ico('eye', 12, { stroke: 2.2 }), t('Viewer')));
  return bar;
}

function shelves() {
  const all = ui.videos || [], out = [];
  // a group's heading: its own picture and colour, its name, how many, and a line to the edge (the groups ran together)
  const head = (title, icon, tone, n) => h('div.h2.sect.sora.' + tone, h('span.g-ico', ico(icon, 16, { stroke: 2.2 })), h('span.g-name', title),
    n ? h('span.g-n.mono', n) : '', h('i.g-line'));
  const shelf = (title, icon, tone, rows, music) => {
    if (!rows.length) return;
    out.push(head(title, icon, tone, rows.length), h('div.rows.grid' + (music ? '.music' : ''), rows.map(tile)));
  };
  if (ui.search !== null) {
    const q = ui.search.trim().toLowerCase();
    const hits = q ? all.filter((v) => (v.title + ' ' + v.name).toLowerCase().includes(q)) : all;
    if (!hits.length) return [h('div.empty', h('b', t('Nothing by that name')), t('Try fewer letters.'))];
    shelf(q ? t('Found') : t('Everything'), 'search', 'violet', hits);
    return out;
  }
  const cont = all.filter((v) => started(v.me)).sort((a, b) => (b.me.t || 0) - (a.me.t || 0));
  if (cont.length) out.push(head(t('Continue watching'), 'play', 'violet', 0), h('div.rows', cont.map(contCard)));
  const ready = all.filter((v) => v.state === 'ready');
  const newest = (a, b) => (b.added || 0) - (a.added || 0);
  shelf(t('Getting ready on the PC'), 'down', 'amber', all.filter((v) => v.state !== 'ready'));
  shelf(t('Series'), 'telly', 'sky', ready.filter((v) => !v.music && v.episodes >= 2).sort(newest));
  shelf(t('Movies'), 'film', 'pink', ready.filter((v) => !v.music && v.episodes < 2).sort(newest));
  shelf(t('Music'), 'note', 'mint', ready.filter((v) => v.music).sort(newest), true);
  return out;
}

function drawShelves() {
  const box = root.querySelector('#shelves');
  if (box) box.replaceChildren(...shelves());
}

/** The floating bar, as the phone's: the library, the live room while it is on, you. */
function tabs() {
  const home = ui.tab !== 'lists';
  return h('div.dock', h('nav.tabs.glass',
    h('button.tap' + (home ? '.on' : ''), { type: 'button', 'aria-label': t('Library'), 'aria-current': home ? 'page' : null,
      onclick: () => { if (!home) return setTab('home'); const l = root.querySelector('.lib'); if (l) l.scrollTo({ top: 0, behavior: 'smooth' }); } },
      ico('home', 18, { stroke: 2 }), home ? h('span', t('Library')) : null),
    h('button.tap' + (home ? '' : '.on'), { type: 'button', 'aria-label': t('Playlists'), 'aria-current': home ? null : 'page',
      onclick: () => { if (home || ui.plist) return setTab('lists'); const l = root.querySelector('.lib'); if (l) l.scrollTo({ top: 0, behavior: 'smooth' }); } },
      ico('list', 18, { stroke: 2 }), home ? null : h('span', t('Playlists'))),
    ui.room ? h('button.tap', { type: 'button', 'aria-label': t('Live room'), onclick: openLive }, ico('live', 18, { stroke: 2 }), h('i')) : null,
    h('button.tap', { type: 'button', 'aria-label': t('You: {name}', { name: me() || t('no name yet') }), onclick: () => { ui.sheet = 'me'; drawSheet(); } }, ico('gear', 18, { stroke: 2 }))));
}

/** The hero's slides: what this browser was watching, then the newest on the PC. */
function slides() {
  const all = ui.videos || [];
  const cont = all.filter((v) => started(v.me)).sort((a, b) => (b.me.t || 0) - (a.me.t || 0)).slice(0, 2);
  const ready = all.filter((v) => v.state === 'ready');
  const fresh = [...(ready.length ? ready : all)].sort((a, b) => (b.added || 0) - (a.added || 0)).filter((v) => !cont.includes(v));
  return [...cont.map((v) => ({ v, resume: true })), ...fresh.map((v) => ({ v, resume: false }))].slice(0, 4);
}

let swipeX = null;
function library() {
  if (ui.tab === 'lists') return ui.plist ? playlistScreen() : listsScreen();
  const all = ui.videos;
  const el = h('div.screen.lib');
  if (all === null || !all.length || ui.search !== null) {
    el.classList.add('plain');
    el.append(topbar());
    if (ui.search === null) el.append(liveCard() || '');
    if (all === null) el.append(h('div.empty', t('Reading the library…')));
    else if (!all.length) el.append(h('div.empty', h('b', t('Nothing here yet')), t('The owner of this PC has not added a video yet.')));
    else el.append(h('div#shelves', shelves()));
    el.append(tabs());
    return el;
  }
  const list = slides();
  if (!(ui.hero < list.length)) ui.hero = 0;
  const { v: top, resume } = list[ui.hero];
  const step = (d) => { ui.hero = (ui.hero + d + list.length) % list.length; draw(true); };
  el.append(h('div.hero', {
    onpointerdown: (e) => { swipeX = e.clientX; }, onpointercancel: () => { swipeX = null; },
    onpointerup: (e) => { const d = swipeX === null ? 0 : e.clientX - swipeX; swipeX = null; if (list.length > 1 && Math.abs(d) > 48) step(d < 0 ? 1 : -1); } },
    h('div.hero-art', poster(top.id, { music: top.music, cover: cover(top.id, top.cover) }), h('div.hero-veil')),
    topbar(),
    h('div.hero-body',
      h('span.tag', resume ? t('Continue watching') : t('New on this PC')),
      h('div.hero-title.sora', top.title),
      resume ? h('div.hero-left', h('span.bar', h('i', { style: `width:${pct(top.me)}%` })), left(top.me)) : null,
      h('div.hero-meta', [top.episodes >= 2 ? (top.music ? t('{n} tracks', { n: top.episodes }) : t('{n} episodes', { n: top.episodes })) : '', size(top.size),
        top.added ? t('added {date}', { date: day(top.added) }) : '', stateWord(top)].filter(Boolean).join('  ·  ')),
      h('div.hero-go',
        h('button.btn-main.tap', { type: 'button', onclick: () => openPlayer(top, true) }, ico('play', 15, { fill: true }), resume ? t('Resume') : t('Play')),
        h('button.btn-round.tap.glass', { type: 'button', 'aria-label': t('Details'), onclick: () => openPlayer(top, false) }, ico('info', 18, { stroke: 2 })))),
    // the bars fill with the slide's time, as stories do; the one that has filled brings the next slide
    list.length > 1 ? h('div.story', list.map((sl, i) => h('button' + (i < ui.hero ? '.past' : i === ui.hero ? '.now' : ''),
      { type: 'button', 'aria-label': sl.v.title, 'aria-current': i === ui.hero ? 'true' : null, onclick: () => { ui.hero = i; draw(true); } },
      h('span', h('i', { onanimationend: () => { if (ui.view === 'library' && !ui.sheet) step(1); } }))))) : null),
    liveCard() || '',
    h('div#shelves', shelves()),
    tabs());
  return el;
}

// ---- playlists: this browser's own lists, kept on the PC (pl.* commands), and the others' to see and play (pl.shared:
// `by` = whose; only the owner changes one) ----
// A list holds single files: a video, one episode, one song, from anywhere in the library, in the order you like.
function setTab(tab) {
  ui.tab = tab; ui.plist = null; ui.search = null; ui.plRename = false; ui.plDel = false;
  draw(true);
  const l = root.querySelector('.lib');
  if (l) l.scrollTop = 0;
  if (tab === 'lists') loadLists();
}

async function loadLists() {
  if (deck.status !== 'online') return;
  const a = await deck.paged('pl.lists', {}, 'lists');
  if (!a.ok) return;
  const first = ui.lists === null;
  ui.lists = a.r.lists;
  const s = await deck.paged('pl.shared', {}, 'lists');
  if (s.ok) ui.shared = s.r.lists; else if (s.err === 'unknown_action') ui.shared = [];      // a PC from before it
  if (ui.view === 'library' && ui.tab === 'lists') draw();
  if (first && ui.sheet === 'add') drawSheet();
}

async function loadList(id) {
  const a = await deck.paged('pl.get', { id }, 'items');
  if (!ui.plist || ui.plist.id !== id || ui.drag) return;
  if (!a.ok) {
    if (a.err === 'not_found') { ui.plist = null; loadLists(); }
    return draw();
  }
  ui.plist = { id, name: a.r.name, items: a.r.items, other: a.r.mine === false, by: a.r.by || '' };
  draw();
}

function openList(p) {
  ui.plist = { id: p.id, name: p.name, items: null, other: 'by' in p, by: p.by || '' };
  ui.plRename = false; ui.plDel = false;
  draw(true);
  const l = root.querySelector('.lib');
  if (l) l.scrollTop = 0;
  loadList(p.id);
}

const plWhy = (err) => (err === 'full' ? t('There is no room for more.') : err === 'not_found' ? t('That is not on the PC any more.') : t("Couldn't reach the PC. Try again."));

async function makeList(name, then) {
  name = String(name || '').trim();
  if (!name) return;
  const a = await deck.cmd('pl.new', { name });
  if (!a.ok) return toast(plWhy(a.err));
  ui.plNew = '';
  for (const i of root.querySelectorAll('.pl-new input')) i.value = '';
  if (then) await then(a.r.id, name);
  loadLists();
}

/** A playlist's picture: the covers of its first items (one, or four in a square), else the playlist's mark. */
function mosaic(art) {
  const keys = (art || []).length >= 4 ? art.slice(0, 4) : (art || []).slice(0, 1);
  if (!keys.length) return h('span.mosaic.none', ico('list', 22, { stroke: 2 }));
  return h('span.mosaic' + (keys.length === 4 ? '.four' : ''), keys.map((k) => poster(k, { cover: cover(k, true) })));
}

function newListField(then) {
  const go = () => makeList(ui.plNew, then);
  return h('div.pl-new',
    h('input', { type: 'text', maxlength: 60, placeholder: t("A new playlist's name"), 'aria-label': t("A new playlist's name"), autocomplete: 'off', value: ui.plNew,
      oninput: (e) => { ui.plNew = e.target.value; }, onkeydown: (e) => { if (e.key === 'Enter') go(); } }),
    h('button.tap', { type: 'button', 'aria-label': t('Create'), onclick: go }, ico('plus', 18, { stroke: 2.4 })));
}

const countWord = (n) => (n === 1 ? t('1 item') : t('{n} items', { n }));

const byWord = (p) => t('by {name}', { name: p.by || t('someone else') });

function listsScreen() {
  const lists = ui.lists;
  const cards = (ps) => h('div.pl-cards', ps.map((p) => h('button.pl-card.tap', { type: 'button', onclick: () => openList(p) },
    mosaic(p.art), h('span.grow', h('b.clip', p.name), h('small.clip', countWord(p.count) + ('by' in p ? ' · ' + byWord(p) : ''))))));
  return h('div.screen.lib.plain.pl', { 'data-page': 'lists' },
    h('div.pl-top', h('b.sora', t('Playlists')), h('small', t('Kept on the PC. Only its owner changes one.'))),
    newListField(),
    lists === null ? h('div.empty', t('Reading…'))
      : !lists.length ? h('div.empty', h('b', t('No playlist yet')), t('Name one above. Then add videos, single episodes or single songs to it from their pages.'))
        : cards(lists),
    ui.shared.length ? [h('h2.pl-others.sora', t('From others')), cards(ui.shared)] : null,
    h('div.pl-pad'), tabs());
}

const canPlay = (it) => !!it && !it.gone && (ui.videos || []).some((v) => v.id === it.id);
const repeatWord = () => (prefs.plRepeat === 'one' ? t('Repeat one') : prefs.plRepeat === 'all' ? t('Repeat all') : t('Repeat'));
// song into song (player.js): prefs.plCrossfade is its length in seconds, 0 = off (it was true / false once)
const fadeSecs = () => (canFade ? cleanSeconds(prefs.plCrossfade) : 0);
const fadeOn = () => fadeSecs() > 0;
function setFade(n) {
  n = cleanSeconds(n);
  if (n > 0) prefs.plCrossfadeLast = n;
  setPref('plCrossfade', n);
}
/** Crossfade's length: the label switches it off and back on, − and + move it a second. Nothing where a page can't set the volume. */
function fadeStepper(redraw) {
  if (!canFade) return null;
  const n = fadeSecs(), go = (v) => () => { setFade(v); redraw(); };
  return h('div.pl-fade', { role: 'group', 'aria-label': t('Crossfade songs') },
    h('button.pl-step.tap', { type: 'button', 'aria-label': t('Shorter crossfade'), disabled: n <= 0 ? '' : null, onclick: go(n - 1) }, ico('minus', 16, { stroke: 2.4 })),
    h('button.pl-mode.tap', { type: 'button', 'aria-pressed': String(n > 0), onclick: go(n > 0 ? 0 : cleanSeconds(prefs.plCrossfadeLast) || FADE_SECONDS) },
      ico('crossfade', 16, { stroke: 2 }), h('span', n > 0 ? t('Crossfade · {n} s', { n }) : t('Crossfade off'))),
    h('button.pl-step.tap', { type: 'button', 'aria-label': t('Longer crossfade'), disabled: n >= FADE_MAX ? '' : null, onclick: go(n + 1) }, ico('plus', 16, { stroke: 2.4 })));
}
function nextRepeat() { setPref('plRepeat', prefs.plRepeat === 'all' ? 'one' : prefs.plRepeat === 'one' ? 'off' : 'all'); }

function playlistScreen() {
  const p = ui.plist, items = p.items;
  const total = (items || []).reduce((a, it) => a + (it.length || 0), 0);
  const rename = () => {
    if (!ui.plRename) return;
    const i = root.querySelector('#pl-rename'), name = i ? i.value.trim() : '';
    ui.plRename = false;
    if (name && name !== p.name) { p.name = name; deck.cmd('pl.rename', { id: p.id, name }).then((a) => { if (!a.ok) toast(plWhy(a.err)); loadList(p.id); loadLists(); }); }
    draw(true);
  };
  const del = async () => {
    if (!ui.plDel) { ui.plDel = true; return draw(true); }
    ui.plDel = false;
    const a = await deck.cmd('pl.delete', { id: p.id });
    if (!a.ok && a.err !== 'not_found') return toast(plWhy(a.err));
    ui.plist = null;
    draw(true);
    loadLists();
  };
  const rows = (items || []).map((it, i) => {
    const key = it.art || it.id + ':' + it.file;
    const sub = [it.sub, it.length ? clock(it.length) : '', it.gone ? t('not on the PC any more') : it.ready ? '' : t('still coming to the PC')].filter(Boolean).join(' · ');
    return h('div.pl-row' + (it.gone ? '.gone' : '') + (it.music ? '.track' : ''), { role: 'button', tabindex: 0, 'aria-label': it.title || '',
      onclick: () => playList(i), onkeydown: (e) => { if (e.key === 'Enter' && e.target === e.currentTarget) playList(i); } },
      p.other ? h('span.pl-gap') : h('span.grip', { 'aria-hidden': 'true', onpointerdown: (e) => dragStart(e, i), onclick: (e) => e.stopPropagation() }, ico('grip', 18, { stroke: 2.8 })),
      h('span.thumb', poster(key, { artOf: it.id, music: it.music, cover: it.art ? cover(it.art, true) : null }), h('span.no', String(i + 1))),
      h('span.grow', h('b.clip', it.title || t('A video that is gone')), h('small.clip', sub || ' ')),
      p.other ? null : h('button.pl-x.tap', { type: 'button', 'aria-label': t('Take out of the playlist'), onclick: (e) => { e.stopPropagation(); removeItem(i); } }, ico('close', 14, { stroke: 2.3 })));
  });
  const known = [...(ui.lists || []), ...ui.shared].find((l) => l.id === p.id);
  return h('div.screen.lib.plain.pl', { 'data-page': 'list:' + p.id },
    h('div.pl-top.row',
      h('button.back-pill.tap', { type: 'button', 'aria-label': t('Back to the playlists'), onclick: () => setTab('lists') }, ico('back', 16, { stroke: 2.6 }), h('span', t('Playlists')))),
    h('div.pl-head',
      mosaic(items ? items.map((it) => it.art).filter(Boolean) : known ? known.art : []),
      h('div.grow',
        h('span.over', t('PLAYLIST')),
        ui.plRename
          ? h('input#pl-rename', { type: 'text', maxlength: 60, value: p.name, 'aria-label': t('Playlist name'),
            onkeydown: (e) => { if (e.key === 'Enter') rename(); else if (e.key === 'Escape') { ui.plRename = false; draw(true); } }, onblur: rename })
          : h('h1.sora.clip', p.name),
        h('small', items === null ? t('Reading…') : countWord(items.length) + (total >= 60 ? ' · ' + span(total) : '') + (p.other ? ' · ' + byWord(p) : '')))),
    h('div.pl-acts',
      h('button.btn-main.tap', { type: 'button', disabled: items && items.some(canPlay) ? null : '', onclick: () => playList(-1) }, ico('play', 15, { fill: true }), t('Play')),
      h('button.pl-mode.tap', { type: 'button', 'aria-label': t('Shuffle'), 'aria-pressed': String(!!prefs.plShuffle), onclick: () => { setPref('plShuffle', !prefs.plShuffle); draw(); } }, ico('shuffle', 16, { stroke: 2 }), h('span', t('Shuffle'))),
      h('button.pl-mode.tap', { type: 'button', 'aria-label': repeatWord(), 'aria-pressed': String(!!prefs.plRepeat && prefs.plRepeat !== 'off'), onclick: () => { nextRepeat(); draw(); } },
        ico(prefs.plRepeat === 'one' ? 'repeat1' : 'repeat', 16, { stroke: 2 }), h('span', repeatWord())),
      h('span.grow'),
      p.other ? null : h('button.pl-mode.tap', { type: 'button', 'aria-label': t('Rename'),
        onclick: () => { ui.plRename = true; ui.plDel = false; draw(true); setTimeout(() => { const i = root.querySelector('#pl-rename'); if (i) { i.focus(); i.select(); } }, 0); } }, ico('pen', 16, { stroke: 2 })),
      p.other ? null : h('button.pl-mode.tap' + (ui.plDel ? '.danger' : ''), { type: 'button', 'aria-label': t('Delete this playlist'), onclick: del }, ico('trash', 16, { stroke: 2 }), ui.plDel ? h('span', t('Tap again to delete')) : null),
      fadeStepper(draw)),
    items === null ? h('div.empty', t('Reading…'))
      : !items.length ? h('div.empty', h('b', t('Nothing in it yet')), t('Open a video and tap Playlist, or the + on an episode or a song.'))
        : h('div.pl-rows', rows),
    h('div.pl-pad'), tabs());
}

async function removeItem(at) {
  const p = ui.plist;
  if (!p || !p.items || ui.drag) return;
  p.items = p.items.filter((_, i) => i !== at);
  draw(true);
  const a = await deck.cmd('pl.remove', { id: p.id, at });
  if (!a.ok) toast(plWhy(a.err));
  loadList(p.id); loadLists();
}

// Moving a row: hold its handle and drag (a finger or the mouse). The row follows the pointer and the rows it
// passes make room; letting go tells the PC (pl.move). Nothing is redrawn while it is held (draw() waits on ui.drag).
function dragStart(e, from) {
  const p = ui.plist, box = root.querySelector('.pl-rows'), lib = root.querySelector('.lib');
  if (!p || !p.items || p.items.length < 2 || !box || ui.drag) return;
  e.preventDefault(); e.stopPropagation();
  const rows = [...box.children], row = rows[from];
  const hgt = row.getBoundingClientRect().height + (parseFloat(getComputedStyle(row).marginBottom) || 0);
  const d = ui.drag = { from, to: from, y0: e.clientY, s0: lib.scrollTop, id: e.pointerId };
  try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* the window's listeners still follow it */ }
  row.classList.add('moving');
  const move = (ev) => {
    if (ev.pointerId !== d.id) return;
    const r = lib.getBoundingClientRect();
    if (ev.clientY < r.top + 70) lib.scrollTop -= 12; else if (ev.clientY > r.bottom - 110) lib.scrollTop += 12;
    const dy = ev.clientY - d.y0 + (lib.scrollTop - d.s0);
    d.to = Math.max(0, Math.min(rows.length - 1, from + Math.round(dy / hgt)));
    row.style.transform = `translateY(${dy}px)`;
    rows.forEach((el, i) => {
      if (i === from) return;
      el.style.transform = i > from && i <= d.to ? `translateY(${-hgt}px)` : i < from && i >= d.to ? `translateY(${hgt}px)` : '';
    });
  };
  const end = async (ev) => {
    if (ev.pointerId !== d.id) return;
    removeEventListener('pointermove', move); removeEventListener('pointerup', end); removeEventListener('pointercancel', end);
    for (const el of rows) el.style.transform = '';
    row.classList.remove('moving');
    ui.drag = null;
    const to = ev.type === 'pointercancel' ? from : d.to;
    if (to === from) return;
    const items = [...p.items];
    items.splice(to, 0, items.splice(from, 1)[0]);
    p.items = items;
    draw(true);
    const a = await deck.cmd('pl.move', { id: p.id, from, to });
    if (!a.ok) toast(plWhy(a.err));
    loadList(p.id); loadLists();
  };
  addEventListener('pointermove', move); addEventListener('pointerup', end); addEventListener('pointercancel', end);
}

// ---- Add to playlist: a sheet with this browser's playlists, and a field for a new one ----
function askAdd(picks, label) {
  ui.add = { picks, label: label || '' };
  ui.sheet = 'add'; ui.plNew = '';
  drawSheet();
  loadLists();
}

async function addTo(id, name) {
  const add = ui.add;
  if (!add) return;
  ui.sheet = ''; ui.add = null;
  drawSheet();
  const a = await deck.cmd('pl.add', { id, items: add.picks });
  if (!a.ok) toast(a.err === 'full' ? t('“{name}” is full', { name }) : plWhy(a.err));
  else toast(a.r.added > 0 ? t('Added to “{name}”', { name }) : t('“{name}” has it already', { name }));
  loadLists();
  if (ui.plist && ui.plist.id === id) loadList(id);
}

function addSheet() {
  const close = () => { ui.sheet = ''; ui.add = null; drawSheet(); wakeStage(); };
  const lists = ui.lists;
  return [
    h('div.sheet-head', h('span.grow', h('b.sora', t('Add to playlist')), h('small.clip', ui.add ? ui.add.label : '')),
      h('button.x.tap', { type: 'button', 'aria-label': t('Close'), onclick: close }, ico('close', 15, { stroke: 2.3 }))),
    lists === null ? h('div.sheet-foot', t('Reading…'))
      : lists.length ? h('div.group.pl-pick', lists.map((p) => h('button', { type: 'button', onclick: () => addTo(p.id, p.name) },
        mosaic(p.art), h('span.k.clip', p.name), h('span.v', countWord(p.count)), ico('plus', 16, { stroke: 2.3 }))))
        : h('div.sheet-foot', t('No playlist yet: name the first one here.')),
    newListField((id, name) => addTo(id, name)),
  ];
}

// ---- the playlist that plays (ui.queue): the order is core/queue.js, the same rules as the PC's own ----
function playList(at) {
  const p = ui.plist;
  if (!p || !p.items || !p.items.length || ui.drag) return;
  const items = p.items, shuffle = !!prefs.plShuffle;
  const able = items.map((it, i) => (canPlay(it) ? i : -1)).filter((i) => i >= 0);
  if (!able.length) return toast(t('Nothing in this playlist can play now.'));
  if (at < 0) at = shuffle ? able[Math.floor(Math.random() * able.length)] : able[0];
  const q = { id: p.id, name: p.name, items, order: playOrder(items.length, at, shuffle), pos: startPlace(at, shuffle) };
  if (!canPlay(items[at])) {
    q.pos = stepPlayable(q.order, q.pos, 1, 'off', (i) => canPlay(items[i]));
    if (q.pos < 0) return toast(t('Nothing after this one can play now.'));
  }
  ui.queue = q;
  queuePlay();
}

/** Where Next (+1) or Previous (-1) would go in the playing list; -1 = nowhere. */
function queueTo(by) {
  const q = ui.queue;
  return q ? stepPlayable(q.order, q.pos, by, prefs.plRepeat || 'off', (i) => canPlay(q.items[i])) : -1;
}

function queueStep(by) {
  const to = queueTo(by);
  if (to < 0) return false;
  ui.queue.pos = to;
  queuePlay();
  return true;
}

/** Plays the playlist's item at its place. shown: a crossfade has started it already, only the screen follows. */
function queuePlay(shown) {
  const q = ui.queue, it = q.items[q.order[q.pos]];
  const row = (ui.videos || []).find((v) => v.id === it.id);
  if (!row) return;
  const file = row.episodes >= 2 ? it.file : -1;
  if (ui.view === 'player' && ui.open && ui.open.row.id === row.id) {      // the same video: another of its files, or this one again
    const list = ui.open.list || [];
    if (!shown) player.start(row, file >= 0 ? file : list.length ? list[0].index : -1, { position: 0 });
    drawList(); drawAbout();
    return;
  }
  if (ui.view === 'player' && !shown) player.stop();
  openPlayer(row, true, { id: row.id, track: file, t: 0 }, true, shown);
}

/** In the player, under the title: which playlist plays and where it is, with Shuffle and Repeat. */
function queueLine() {
  const q = ui.queue;
  if (!q) return null;
  const reorder = () => {
    const cur = q.order[q.pos];
    q.order = playOrder(q.items.length, cur, !!prefs.plShuffle); q.pos = startPlace(cur, !!prefs.plShuffle);
    drawStage();
  };
  return h('div.q-line',
    h('span.q-ico', ico('list', 15, { stroke: 2.2 })),
    h('span.grow', h('b.clip', q.name), h('small', t('{n} of {m}', { n: q.pos + 1, m: q.items.length }))),
    h('button.pl-mode.tap', { type: 'button', 'aria-label': t('Shuffle'), 'aria-pressed': String(!!prefs.plShuffle), onclick: () => { setPref('plShuffle', !prefs.plShuffle); reorder(); } }, ico('shuffle', 16, { stroke: 2 })),
    h('button.pl-mode.tap', { type: 'button', 'aria-label': repeatWord(), 'aria-pressed': String(!!prefs.plRepeat && prefs.plRepeat !== 'off'), onclick: () => { nextRepeat(); drawStage(); } },
      ico(prefs.plRepeat === 'one' ? 'repeat1' : 'repeat', 16, { stroke: 2 })),
    fadeStepper(drawStage));
}

/**
 * A crossfade, song into song (core/fade.js, player.js): some seconds before a song of the playlist ends the next
 * one is read, and at the fade the player takes it over while the page follows (queuePlay(true): the screen only).
 */
let fadeFor = '';
function fadeTick() {
  const q = ui.queue;
  if (!q || !fadeOn() || prefs.plRepeat === 'one' || ui.view !== 'player') return;
  if (player.phase !== 'ready' || !player.music || !player.row || !player.row.music || media.paused || player.crossing) return;
  const secs = fadeSecs(), what = fadeStage(media.currentTime, media.duration, secs);
  if (!what) return;
  const to = queueTo(1);
  if (to < 0 || to === q.pos) return;
  const it = q.items[q.order[to]], row = (ui.videos || []).find((v) => v.id === it.id);
  if (!row || !row.music) return;
  const file = row.episodes >= 2 ? it.file : -1;
  if (what === 'prepare') {
    const key = player.row.id + ':' + player.episode + '>' + row.id + ':' + file;
    if (fadeFor !== key) { fadeFor = key; player.preload(row, file); }      // once for this pair
    return;
  }
  player.crossTo(row, file, secs).then((ok) => {
    if (!ok || ui.queue !== q) return;
    q.pos = to;
    queuePlay(true);
  });
}

// ---- the player ----
async function openPlayer(row, autoplay, at, queued, playing) {
  const from = at && at.t >= 0 ? { position: at.t } : {};
  if (!queued) ui.queue = null;                 // a video picked by hand: the playlist is over
  ui.open = { row, list: null };
  ui.view = 'player'; ui.sheet = '';
  if (!(history.state && history.state.v === 'player')) history.pushState({ v: 'player' }, '');
  draw(true);
  const many = row.episodes >= 2;
  if (!many) { ui.open.list = []; if (autoplay && !playing) player.start(row, -1, from); return; }
  const a = await deck.paged('video', { id: row.id }, 'list');
  if (!ui.open || ui.open.row.id !== row.id) return;
  ui.open.list = a.ok ? a.r.list : [];
  drawList();
  if (playing) return;                           // a crossfade plays it already
  if (at && at.track >= 0 && ui.open.list.some((e) => e.index === at.track)) {      // a share link's track
    player.start(row, at.track, from);
    drawList();
  } else if (autoplay && !row.music && ui.open.list.length) {
    // a series: go on with the episode this browser was in, else the first not watched
    const list = ui.open.list;
    const going = [...list].filter((e) => started(e.me)).sort((x, y) => (y.me.t || 0) - (x.me.t || 0))[0];
    const next = going || list.find((e) => !(e.me && e.me.w)) || list[0];
    player.start(row, next.index);
    drawList();
  }
}

function closePlayer(fromHistory) {
  if (ui.view !== 'player') return;
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  player.stop();
  if (film) film.stop();
  film = null; filmKey = ''; hover = null;
  ui.view = 'library'; ui.open = null; ui.sheet = ''; ui.queue = null;
  if (!fromHistory && history.state && history.state.v === 'player') history.back();
  draw(true);
  refresh();
}
addEventListener('popstate', () => {
  // a share link pasted into this tab's address bar lands here too (only its # changed)
  const g = parseTarget(location.hash);
  if (g && deck.status === 'online') { ui.goto = g; return follow(); }
  closePlayer(true); closeLive(true);
});

function nextUp() {
  if (ui.queue) {                               // a playlist: the same one again, or its next item
    if (prefs.plRepeat === 'one') { player.seek(0); media.play().catch(() => {}); return; }
    if (!queueStep(1)) drawStage();
    return;
  }
  const o = ui.open;
  if (!o || !o.list || !o.list.length) return drawStage();
  const i = o.list.findIndex((e) => e.index === player.episode);
  const next = i >= 0 ? o.list[i + 1] : null;
  if (!next) return drawStage();
  player.start(o.row, next.index, { position: 0 });
  drawList();
}

function episodeOf(index) { return ui.open && ui.open.list ? ui.open.list.find((e) => e.index === index) : null; }

let idleTimer = 0;
function wakeStage() {
  const stage = root.querySelector('.stage');
  if (!stage) return;
  stage.classList.remove('idle');
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => { if (player.playing && !ui.sheet) stage.classList.add('idle'); }, 3200);
}

function qualityWord() {
  if (player.music) return '';
  const lv = player.level ? player.level + 'p' : '';
  return player.quality === 'auto' ? (lv ? t('Auto') + ' · ' + lv : t('Auto')) : player.quality + 'p';
}

const ERRORS = () => ({
  direct: t("Couldn't get a line straight to the PC. Videos don't go through the relay. Check the connection and try again."),
  not_ready: t('The PC is still fetching the start of this one. Try again in a moment.'),
  not_found: t('This video is not on the PC any more.'),
  format: t("The PC couldn't turn this file into something a browser plays."),
  browser: t("This browser can't play the PC's video. On an iPhone it needs iOS 17.1 or newer; else try Chrome, Edge, Firefox or Safari."),
  failed: t('The video stopped coming. Try again.'),
});
const NOTES = () => ({ reach: t('Reaching the PC…'), getting: t('The PC is getting it ready…'), starting: t('Starting…'), loading: t('Loading the track… {n}%', { n: Math.round(player.pct * 100) }) });

/** The parts of the stage that change while it plays: the Play button, notes, the chip. */
function drawStage() {
  const stage = root.querySelector('.stage');
  if (!stage || !ui.open) return;
  const row = ui.open.row, ready = player.phase === 'ready', idle = player.phase === 'idle';
  const waiting = player.phase === 'opening' || (ready && media.seeking) || (ready && !media.paused && media.readyState < 3);
  const mid = h('div.mid');
  const jump = (d) => (e) => { e.stopPropagation(); player.seek(media.currentTime + d); wakeStage(); };
  // an album steps through its tracks instead (Previous goes to the start of this one first, as players do)
  // a playlist steps through its items, whatever they are
  const q = ui.queue, list = ui.open.list || [], album = !!q || (player.music && list.length > 1);
  const last = q ? queueTo(1) < 0 : album && list.findIndex((e) => e.index === player.episode) >= list.length - 1;
  const first = q ? queueTo(-1) < 0 : list.findIndex((x) => x.index === player.episode) <= 0;
  const skip = (d) => (e) => {
    e.stopPropagation();
    if (d < 0 && (media.currentTime > 3 || first)) player.seek(0); else stepEpisode(d);
    wakeStage();
  };
  if (player.phase === 'error') {
    mid.append(h('div.stage-note.err', ERRORS()[player.err] || ERRORS().failed,
      h('button.tap', { type: 'button', onclick: () => player.start(row, player.episode) }, t('Try again'))));
  } else if (waiting) {
    mid.append(h('div.busy'), player.phase === 'opening' ? h('div.stage-note', NOTES()[player.note] || '') : '');
  } else {
    const paused = idle || media.paused;
    mid.append(h('div.trio',
      !ready ? '' : album ? h('button.jump.tap', { type: 'button', 'aria-label': q ? t('Previous in the playlist') : t('Previous track'), onclick: skip(-1) }, ico('prev', 26, { fill: true }))
        : h('button.jump.tap', { type: 'button', 'aria-label': t('Back 10 seconds'), onclick: jump(-10) }, ico('back10', 26, { stroke: 2 })),
      h('button.big-play.tap.glass', { type: 'button', 'aria-label': paused ? t('Play') : t('Pause'),
        onclick: (e) => { e.stopPropagation(); if (idle) startDefault(); else player.toggle(); wakeStage(); } }, ico(paused ? 'play' : 'pause', 26, { fill: true })),
      !ready ? '' : album ? h('button.jump.tap', { type: 'button', 'aria-label': q ? t('Next in the playlist') : t('Next track'), disabled: last ? '' : null, onclick: skip(1) }, ico('next', 26, { fill: true }))
        : h('button.jump.tap', { type: 'button', 'aria-label': t('Forward 10 seconds'), onclick: jump(10) }, ico('fwd10', 26, { stroke: 2 }))));
  }
  morph(stage.querySelector('.mid'), mid);
  const chip = stage.querySelector('.q-chip');
  chip.hidden = !ready || player.music;
  chip.lastChild.textContent = qualityWord();
  stage.querySelector('.cc-chip').hidden = !ready || player.music || !(player.tracks.subs.length || player.tracks.audio.length > 1);
  stage.querySelector('.stage-bottom').hidden = !ready;
  // the picture hides the poster once it plays; a track keeps its cover
  stage.querySelector('.poster').hidden = ready && !player.music && media.readyState >= 2;
  const ep = episodeOf(player.episode);
  const art = stage.querySelector('.poster');
  const want = ep && (row.music || ep.art) ? row.id + ':' + ep.index : row.id;
  if (art.dataset.id !== want) {
    const fresh = poster(want, { artOf: row.id, music: row.music, album: row.music, cover: cover(want, want === row.id ? row.cover : ep.art) });
    fresh.dataset.id = want; fresh.hidden = art.hidden;
    art.replaceWith(fresh);
  }
  drawViz();
  drawFilm();
  drawAbout();
  drawTime();
  if (ui.sheet === 'quality') drawSheet();
  wakeStage();
  mediaNow();
}

// The visualizer of the track that plays (spectrum.js): its bands come from the PC, next to the covers.
let viz = null, vizKey = '';
function drawViz() {
  const canvas = root.querySelector('.stage canvas.viz');
  const key = canvas && ui.open && player.music && player.phase === 'ready' && player.episode >= 0 ? ui.open.row.id + ':' + player.episode : '';
  if (key === vizKey && (!viz || viz.canvas === canvas)) return;
  if (viz) viz.stop();
  viz = null; vizKey = key;
  if (!key) return;
  const id = ui.open.row.id;
  viz = new Spectrum(canvas, media, async () => {
    const tunnel = deck.tunnel, base = deck.state.bands;
    if (!tunnel || !base) return null;
    const r = await tunnel.get(base + encodeURIComponent(key));
    return r.status === 200 ? r.body : null;
  }, async () => {
    // a track that finished downloading after the PC listed the album: listing it again tells the PC it is whole
    const a = await deck.paged('video', { id }, 'list');
    if (a.ok && ui.open && ui.open.row.id === id) { ui.open.list = a.r.list; drawList(); }
  });
}

// Pictures along the seek bar (strip.js): a strip of the whole video over the line, and the picture of the moment
// under a dragging finger or a pointing mouse. The PC cuts them, next to the covers; none for music, a video that
// is not all on the PC yet, or before the browser is straight to the PC.
let film = null, filmKey = '', hover = null;
function drawFilm() {
  const canvas = root.querySelector('.stage canvas.film');
  const d = Number.isFinite(media.duration) ? Math.round(media.duration) : 0;
  const on = canvas && ui.open && !player.music && !ui.open.row.music && player.phase === 'ready' && d > 0 && deck.tunnel && deck.state.strip;
  const name = on ? ui.open.row.id + (player.episode >= 0 ? ':' + player.episode : '') : '';
  const key = on ? name + '/' + d : '';
  if (key === filmKey) return;
  if (film) film.stop();
  film = null; filmKey = key; hover = null;
  paintFilm();
  if (!key) return;
  const base = deck.state.strip;
  film = new FilmStrip(d * 1000, async (at, step, n) => {
    const tunnel = deck.tunnel;
    if (!tunnel) throw new Error('no line');
    const r = await tunnel.get(base + encodeURIComponent(name) + '/' + at + '-' + step + '-' + n);
    if (r.status !== 200 || !r.body.length) throw new Error('no pictures');
    return r.body;
  }, (jpeg) => createImageBitmap(new Blob([jpeg], { type: 'image/jpeg' })), paintFilm);
}

function paintFilm() {
  const scrub = root.querySelector('.stage .scrub');
  if (!scrub) return;
  const canvas = scrub.querySelector('canvas.film'), peek = scrub.querySelector('.peek');
  const ready = !!(film && film.ready);
  scrub.classList.toggle('filmed', ready);
  const d = Number.isFinite(media.duration) ? media.duration : 0;
  const point = scrubbing !== null ? scrubbing : hover;
  peek.hidden = !(ready && d && point !== null);
  if (!ready || !d) return;
  const dpr = Math.min(2, window.devicePixelRatio || 1), size = (c) => {
    const w = Math.round(c.clientWidth * dpr), hh = Math.round(c.clientHeight * dpr);
    if (c.width !== w || c.height !== hh) { c.width = w; c.height = hh; }
    return [w, hh];
  };
  const [w, hh] = size(canvas), g = canvas.getContext('2d');
  if (w && hh) {
    const slots = Math.max(1, Math.round(w / (hh * film.aspect))), each = w / slots;
    g.fillStyle = '#0B0C12'; g.fillRect(0, 0, w, hh);
    for (let k = 0; k < slots; k++) {
      const p = film.wide((k + 0.5) / slots);
      if (p) g.drawImage(p.image, p.x, p.y, p.w, p.h, k * each, 0, each + 0.5, hh);
    }
    const x = Math.min(1, (scrubbing !== null ? scrubbing : media.currentTime) / d) * w;
    g.fillStyle = 'rgba(0,0,0,.3)'; g.fillRect(x, 0, w - x, hh);
    g.fillStyle = '#fff'; g.fillRect(Math.max(0, Math.min(w - 2 * dpr, x - dpr)), 0, 2 * dpr, hh);
  }
  if (peek.hidden) return;
  const wide = scrub.clientWidth, pw = wide < 420 ? 124 : 148, ph = Math.round(pw / film.aspect);
  const box = peek.querySelector('canvas');
  peek.style.width = pw + 'px'; box.style.height = ph + 'px';
  const [bw, bh] = size(box), p = film.near(point * 1000), b = box.getContext('2d');
  b.fillStyle = '#0B0C12'; b.fillRect(0, 0, bw, bh);
  if (p) b.drawImage(p.image, p.x, p.y, p.w, p.h, 0, 0, bw, bh);
  peek.querySelector('span').textContent = clock(point);
  peek.style.left = Math.max(0, Math.min(wide - pw, (point / d) * wide - pw / 2)) + 'px';
}

function startDefault() {
  const o = ui.open;
  if (!o) return;
  if (o.list && o.list.length) { player.start(o.row, o.list[0].index); drawList(); } else player.start(o.row);
}

function drawTime() {
  const stage = root.querySelector('.stage');
  if (!stage || player.phase !== 'ready') return;
  const d = Number.isFinite(media.duration) ? media.duration : 0, at = scrubbing !== null ? scrubbing : media.currentTime;
  let buf = 0;
  for (let i = 0; i < media.buffered.length; i++) if (media.buffered.start(i) <= media.currentTime + 1) buf = Math.max(buf, media.buffered.end(i));
  const p = d ? (at / d) * 100 : 0;
  stage.querySelector('.done').style.width = p + '%';
  stage.querySelector('.knob').style.left = p + '%';
  stage.querySelector('.buf').style.width = (d ? Math.min(100, (buf / d) * 100) : 0) + '%';
  stage.querySelector('.t-at').textContent = clock(at);
  stage.querySelector('.t-dur').textContent = clock(d);
  const rail = stage.querySelector('.scrub');
  rail.setAttribute('aria-valuenow', Math.round(at));
  rail.setAttribute('aria-valuemax', Math.round(d));
  rail.setAttribute('aria-valuetext', clock(at));
  paintFilm();
}

let scrubbing = null;
function scrubber() {
  const el = h('div.scrub', { role: 'slider', tabindex: 0, 'aria-label': t('Position'), 'aria-valuemin': 0 },
    h('canvas.film', { 'aria-hidden': 'true' }),
    h('div.peek', { hidden: true, 'aria-hidden': 'true' }, h('canvas'), h('span.mono', '')),
    h('div.rail', h('span.buf'), h('span.done'), h('span.knob')));
  const at = (e) => {
    const r = el.getBoundingClientRect();
    return Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)) * (media.duration || 0);
  };
  el.addEventListener('pointerdown', (e) => { if (!Number.isFinite(media.duration)) return; el.setPointerCapture(e.pointerId); scrubbing = at(e); drawTime(); e.stopPropagation(); });
  el.addEventListener('pointermove', (e) => {
    if (scrubbing !== null) { scrubbing = at(e); drawTime(); wakeStage(); }
    else if (e.pointerType === 'mouse' && film && film.ready) { hover = at(e); paintFilm(); }
  });
  el.addEventListener('pointerleave', () => { if (hover !== null) { hover = null; paintFilm(); } });
  const done = (e) => { if (scrubbing === null) return; const to = at(e); scrubbing = null; player.seek(to); drawTime(); };
  el.addEventListener('pointerup', done);
  el.addEventListener('pointercancel', () => { scrubbing = null; drawTime(); });
  el.addEventListener('click', (e) => e.stopPropagation());
  el.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowLeft') player.seek(media.currentTime - 10); else if (e.key === 'ArrowRight') player.seek(media.currentTime + 10); else return;
    e.preventDefault(); e.stopPropagation();
  });
  return el;
}

function fullscreen() {
  const stage = root.querySelector('.stage');
  if (document.fullscreenElement) return void document.exitFullscreen();
  if (stage.requestFullscreen) stage.requestFullscreen().catch(() => {});
  else if (media.webkitEnterFullscreen) media.webkitEnterFullscreen();       // an iPhone: its own full-screen player
}

const rate = (bps) => (bps >= 1e6 ? (bps / 1e6).toFixed(1) + ' Mb/s' : Math.round(bps / 1000) + ' kb/s');

function drawAbout() {
  const box = root.querySelector('.about');
  if (!box || !ui.open) return;
  const row = ui.open.row, ep = episodeOf(player.episode), hls = player.info && player.info.hls, ready = player.phase === 'ready';
  const sub = [];
  if (ep) sub.push(row.music ? [ep.title || ep.name, ep.artist].filter(Boolean).join(' · ') : [ep.title, ep.name !== ep.title ? ep.name : ''].filter(Boolean).join(' · ') || ep.name);
  sub.push(row.state === 'ready' ? t('ready on {pc}', { pc: deck.pc.name || 'the PC' }) : stateWord(row));
  const chips = [row.episodes >= 2 ? (row.music ? t('{n} tracks', { n: row.episodes }) : t('{n} episodes', { n: row.episodes })) : '', size(row.size)];
  const sound = ep && ep.sound && ep.sound.codec ? ep.sound : null;
  if (ready) {
    if (hls) chips.push('H.264');
    else if (sound) chips.push([sound.codec.toUpperCase(), sound.rate ? (sound.rate / 1000) + ' kHz' : '', sound.bits ? sound.bits + '-bit' : ''].filter(Boolean).join(' · '));
    if (hls && hls.hdr) chips.push(t('HDR shown as SDR'));
    const subOn = hls && (hls.tracks.subs || []).find((x) => x.id === hls.sid);
    if (subOn) chips.push(t('Subtitles: {name}', { name: trackName(subOn) }));
  }
  // the route card, as the phone's: the PC, the line, this browser; what comes over it
  const direct = deck.via === 'p2p', lv = hls && player.levels.find((l) => String(l.id) === String(player.level));
  const big = !ready ? '' : hls ? (lv ? rate(lv.bps) : '') : sound && sound.bitrate ? sound.bitrate + ' kb/s' : '';
  const small = !ready ? '' : hls ? qualityWord() : sound ? sound.codec.toUpperCase() : '';
  morph(box, h('div.about',
    h('div.about-top', h('h1.sora.grow', row.title),
      h('button.share.soft.tap', { type: 'button', 'aria-label': t('Add to playlist'), onclick: () => askAdd([[row.id, -2]], row.title) }, ico('list', 15, { stroke: 2.2 }), h('span', t('Playlist'))),
      h('button.share.tap', { type: 'button', onclick: share }, ico('share', 15, { stroke: 2.2 }), h('span', t('Share')))),
    h('p', sub.filter(Boolean).join('  ·  ')), h('div.chips', chips.filter(Boolean).map((c) => h('span.glass', c))),
    queueLine(),
    h('div.route' + (direct ? '' : '.relay') + (ready ? '.live' : ''),
      h('div.route-line',
        h('span.node', look(deck.pc.look, 40, 13)), flow(),
        h('span.node.route-me', ico(matchMedia('(pointer: coarse)').matches ? 'phone' : 'laptop', 20, { stroke: 2 }))),
      h('div.route-row',
        h('span.grow', h('b.clip', h('i.dot'), direct ? t('Straight to the PC') : t('Through the relay')),
          h('small.clip', t('From the PC, encrypted'), deck.ms ? h('span.ms.mono', `${deck.ms} ms`) : '')),
        big || small ? h('span.right', h('b.sora', big), h('small', small)) : ''))));
  address();
}

function drawList() {
  const box = root.querySelector('.player-list');
  if (!box || !ui.open) return;
  const { row, list } = ui.open;
  if (!(row.episodes >= 2)) return void morph(box, h('div.player-list', { hidden: true }));
  const rows = (list || []).map((e, i) => {
    const on = e.index === player.episode && player.phase !== 'idle', no = e.no || i + 1;
    const title = row.music ? (e.title || e.name) : (e.title || t('Episode {n}', { n: no }));
    const length = e.me && e.me.d ? e.me.d : e.pc && e.pc.d ? e.pc.d : e.sound && e.sound.length ? e.sound.length : 0;
    const done = !!(e.me && e.me.w), part = !done && started(e.me);
    const sub = [row.music ? e.artist : (e.name && e.name !== title ? e.name : ''), length ? span(length) : size(e.size), part ? left(e.me) : ''].filter(Boolean).join(' · ');
    const id = row.id + ':' + e.index;
    return h('button.ep.tap' + (on ? '.on' : '') + (row.music ? '.track' : ''), { type: 'button', 'aria-current': on ? 'true' : null,
      onclick: () => { ui.queue = null; player.start(row, e.index); drawList(); } },
      h('span.thumb', poster(id, { artOf: row.music ? row.id : id, music: row.music, cover: cover(id, e.art) || cover(row.id, row.cover) }),
        on ? h('span.now', h('i'), h('i'), h('i')) : h('span.no', String(no)),
        part ? h('span.under', h('i', { style: `width:${pct(e.me)}%` })) : ''),
      h('span.grow', h('b.clip', title), h('small.clip', sub)),
      h('span.ep-add', { role: 'button', tabindex: 0, 'aria-label': t('Add to playlist'),
        onclick: (ev) => { ev.stopPropagation(); askAdd([[row.id, e.index]], title); },
        onkeydown: (ev) => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); ev.stopPropagation(); askAdd([[row.id, e.index]], title); } } }, ico('plus', 15, { stroke: 2.3 })),
      done ? ico('check', 15, { stroke: 2.4 }) : e.progress < 1 ? h('span.mono.st', Math.round(e.progress * 100) + '%') : '');
  });
  const seen = (list || []).filter((e) => e.me && e.me.w).length;
  morph(box, h('div.player-list',
    h('div.h2.sora', row.music ? t('Tracks') : t('Episodes'), h('span.grow'),
      h('small', !list ? '' : row.music ? t('{n} tracks', { n: list.length }) : t('{n} of {m} watched', { n: seen, m: list.length }))),
    h('div.list', list === null ? h('div.empty', t('Reading…')) : rows)));
  const cur = box.querySelector('.ep.on');
  // only where the list scrolls by itself (wide screens): on a phone the whole page scrolls, and following the
  // track there would pull the page away from what is being read
  const sc = box.querySelector('.list');
  if (cur && sc && sc.scrollHeight > sc.clientHeight + 1 && getComputedStyle(sc).overflowY === 'auto') cur.scrollIntoView({ block: 'nearest' });
}

function playerScreen() {
  const row = ui.open.row;
  const art = poster(row.id, { music: row.music, album: row.music, cover: cover(row.id, row.cover) });
  art.dataset.id = row.id;
  const sheet = (e) => { e.stopPropagation(); ui.sheet = 'quality'; drawSheet(); };
  const stage = h('div.stage', { onclick: () => { const s = root.querySelector('.stage'); if (s.classList.contains('idle')) wakeStage(); else if (player.playing) s.classList.add('idle'); }, onpointermove: wakeStage },
    media, art, h('div.shade'), row.music ? h('canvas.viz', { 'aria-hidden': 'true' }) : null,
    h('button.back-pill.stage-back.tap' + (row.music ? '.stay' : ''), { type: 'button', 'aria-label': t('Back to the library'), onclick: (e) => { e.stopPropagation(); closePlayer(); } },
      ico('back', 16, { stroke: 2.6 }), h('span', t('Library'))),
    h('div.ui',
      h('div.stage-chips',
        h('button.q-chip.tap.glass', { type: 'button', hidden: true, onclick: sheet }, ico('tune', 13, { stroke: 2.2 }), h('span', '')),
        h('button.q-chip.cc-chip.tap.glass', { type: 'button', hidden: true, 'aria-label': t('Subtitles'), onclick: sheet }, ico('cc', 13, { stroke: 2.2 }), 'CC')),
      h('div.mid'),
      h('div.stage-bottom', { hidden: true, onclick: (e) => e.stopPropagation() },
        scrubber(),
        h('div.stage-row', h('span.mono.t-at', '00:00'), h('span.grow'), h('span.mono.t-dur', '00:00'),
          row.music ? null : h('button.icon-btn.tap', { type: 'button', 'aria-label': t('Full screen'), onclick: fullscreen }, ico('full', 16))))));
  return h('div.screen.player',
    h('div.ambient', { 'aria-hidden': 'true' }, poster(row.id, { music: row.music, cover: cover(row.id, row.cover) })),
    h('div.player-main', stage, h('div.about')),
    h('div.player-list', { hidden: true }));
}
for (const ev of ['play', 'pause', 'playing', 'waiting', 'seeking', 'seeked', 'canplay', 'loadeddata', 'durationchange']) media.addEventListener(ev, () => { if (ui.view === 'player') drawStage(); });
for (const ev of ['timeupdate', 'progress']) media.addEventListener(ev, drawTime);
media.addEventListener('timeupdate', fadeTick);
addEventListener('keydown', (e) => {
  if (ui.view !== 'player' || ui.sheet || e.target.closest('input, button, .scrub')) return;
  if (e.key === ' ' || e.key === 'k') { player.toggle(); e.preventDefault(); } else if (e.key === 'ArrowLeft') player.seek(media.currentTime - 10);
  else if (e.key === 'ArrowRight') player.seek(media.currentTime + 10); else if (e.key === 'f') fullscreen(); else return;
  wakeStage();
});

// ---- sheets ----
function trackName(tr) {
  let lang = tr.lang || '';
  try { if (lang) lang = new Intl.DisplayNames([navigator.language], { type: 'language' }).of(lang) || lang; } catch { /* an odd code: as it is */ }
  return [lang, tr.title && tr.title.toLowerCase() !== lang.toLowerCase() ? tr.title : '', tr.channels ? (tr.channels > 2 ? (tr.channels - 1) + '.1' : tr.channels === 2 ? t('Stereo') : t('Mono')) : '',
    tr.forced ? t('forced') : ''].filter(Boolean).join(' · ') || t('Track {n}', { n: tr.id });
}

function choice(label, on, pick, value) {
  return h('button' + (on ? '.on' : ''), { type: 'button', 'aria-pressed': String(on), onclick: pick },
    h('span.k', label), value ? h('span.v', value) : null, on ? ico('check', 17, { stroke: 2.4 }) : null);
}

function qualitySheet() {
  const hls = player.info && player.info.hls, close = () => { ui.sheet = ''; drawSheet(); };
  const body = [h('div.sheet-head', h('span.grow', h('b.sora', t('Picture and sound'))), h('button.x.tap', { type: 'button', 'aria-label': t('Close'), onclick: close }, ico('close', 15, { stroke: 2.3 })))];
  if (!hls) return body;
  body.push(h('div.group-title', t('Quality')), h('div.group',
    choice(t('Auto'), player.quality === 'auto', () => player.setQuality('auto'), player.quality === 'auto' && player.level ? player.level + 'p' : t('fits your connection')),
    player.levels.map((l) => choice(l.id + 'p', player.quality === l.id, () => player.setQuality(l.id), rate(l.bps)))));
  const { audio, subs } = player.tracks;
  if (audio.length > 1) {
    // aid 0 = the PC's player chose: the track marked default, else the first (as the phone app shows it)
    const aOn = hls.aid || (audio.find((a) => a.default) || audio[0]).id;
    body.push(h('div.group-title', t('Sound')), h('div.group', audio.map((a) => choice(trackName(a), a.id === aOn, () => { close(); player.setTracks({ audio: a.id }); }))));
  }
  if (subs.length) {
    body.push(h('div.group-title', t('Subtitles')), h('div.group',
      choice(t('Off'), !hls.sid, () => { close(); player.setTracks({ sub: -1 }); }),
      subs.map((s) => choice(trackName(s), s.id === hls.sid, () => { close(); player.setTracks({ sub: s.id }); }))),
    h('div.sheet-foot', t('The PC draws the subtitle into the picture: changing it starts the video again at this spot, after a moment.')));
  }
  return body;
}

// ---- the system's media controls (Media Session): the keyboard's media keys, Windows' media panel, a phone's lock
// screen and headset buttons show what plays, with its cover, and can pause, seek and step through episodes ----
const ms = navigator.mediaSession || null;
let msKey = '';
function stepEpisode(d) {
  if (ui.queue) return void queueStep(d);
  const o = ui.open;
  if (!o || !o.list || !o.list.length) return;
  const to = o.list[o.list.findIndex((e) => e.index === player.episode) + d];
  if (!to || to.index === player.episode) return;
  player.start(o.row, to.index, { position: 0 });
  drawList();
}
if (ms) {
  const on = (action, fn) => { try { ms.setActionHandler(action, fn); } catch (e) { /* this browser has no such button */ } };
  const vod = (fn) => (d) => { if (ui.view === 'player' && player.phase === 'ready') fn(d || {}); };
  on('play', vod(() => { if (media.paused) player.toggle(); }));
  on('pause', vod(() => { if (!media.paused) player.toggle(); }));
  on('seekbackward', vod((d) => player.seek(media.currentTime - (d.seekOffset || 10))));
  on('seekforward', vod((d) => player.seek(media.currentTime + (d.seekOffset || 10))));
  on('seekto', vod((d) => { if (typeof d.seekTime === 'number') player.seek(d.seekTime); }));
  on('previoustrack', vod(() => stepEpisode(-1)));
  on('nexttrack', vod(() => stepEpisode(1)));
}
function mediaNow() {
  if (!ms || typeof MediaMetadata === 'undefined') return;
  let meta = null, art = null, key = '';
  const vod = ui.view === 'player' && ui.open && player.phase !== 'idle' && player.phase !== 'error';
  if (vod) {
    const row = ui.open.row, ep = episodeOf(player.episode);
    const id = ep && (row.music || ep.art) ? row.id + ':' + ep.index : row.id;
    meta = ep ? { title: ep.title || ep.name || row.title, artist: row.music ? ep.artist || '' : row.title, album: row.music ? row.title : '' }
      : { title: row.title, artist: deck.pc.name || '', album: '' };
    art = cover(id, id === row.id ? row.cover : ep.art);
    key = id + '|' + meta.title;
  } else if (ui.view === 'live' && ui.room) {
    meta = { title: ui.room.title || ui.room.name || 'Live', artist: 'LIVE · ' + (deck.pc.name || 'PC'), album: '' };
    key = 'live|' + meta.title;
  }
  if (key !== msKey) {
    msKey = key;
    ms.metadata = meta ? new MediaMetadata(meta) : null;
    if (meta && art) Promise.resolve(art).then((url) => { if (url && msKey === key) ms.metadata = new MediaMetadata({ ...meta, artwork: [{ src: url, sizes: '512x512' }] }); });
  }
  ms.playbackState = !meta ? 'none' : vod && media.paused ? 'paused' : 'playing';
  if (vod && player.phase === 'ready' && ms.setPositionState && isFinite(media.duration) && media.duration > 0) {
    try { ms.setPositionState({ duration: media.duration, position: Math.min(Math.max(0, media.currentTime), media.duration), playbackRate: media.playbackRate || 1 }); } catch (e) { /* not ready */ }
  }
}

// ---- the live room (core/live.js): the PC's player leads, this browser takes a seat and watches along ----
const FACE_COLORS = ['#A78BFA', '#7FC8F8', '#8CF0A6', '#F5A98A', '#F2788C', '#FFD27A', '#5EEAD4', '#F0ABFC'];   // = the phone's kFaceColors
if (!(prefs.color >= 0 && prefs.color < FACE_COLORS.length)) setPref('color', Math.floor(Math.random() * FACE_COLORS.length));
const profile = () => ({ name: me().slice(0, 24) || browser().name, face: '', color: prefs.color });
const liveMedia = h('video', { playsinline: true, 'webkit-playsinline': true, autoplay: true, disablepictureinpicture: true });
const seat = new LiveSeat(deck, liveMedia, () => { if (ui.view === 'live') drawLive(); });
const LIVE_ERRORS = () => ({
  full: t('Every seat is taken. Try again when someone leaves.'),
  ended: t('The room is between videos. Try again in a moment.'),
  not_found: t('The room has closed.'),
  lost: t('The line to the room dropped.'),
  failed: t("Couldn't get into the room."),
});

function faceOf(p, size) {
  const el = h('span.lface', { style: `background:${FACE_COLORS[p.color % FACE_COLORS.length] || FACE_COLORS[0]};width:${size}px;height:${size}px;font-size:${Math.round(size * 0.46)}px` },
    p.host ? look(deck.pc.look, size, Math.round(size / 2)) : (p.face || (p.name || p.who || '?')[0].toUpperCase()));
  return el;
}

function liveCard() {
  const r = ui.room;
  if (!r) return null;
  const n = r.watching, v = (ui.videos || []).find((x) => x.id === r.id);
  return h('button.live-card.tap', { type: 'button', onclick: openLive },
    h('span.spin'),
    h('span.in',
      h('span.thumb', h('span.pic', poster(r.id || 'live', { music: !!(v && v.music), cover: v ? cover(v.id, v.cover) : null })), h('i')),
      h('span.grow', h('span.over', 'LIVE NOW'),
        h('span.line', h('b.clip', [...new Set([r.name, r.title].filter(Boolean))].join(' · ') || t('Live room')), h('small', '· ' + (n === 1 ? t('1 watching') : t('{n} watching', { n }))))),
      h('span.live-join', r.full && !r.here ? t('Full') : t('Join'))));
}

function setRoom(room) {
  ui.room = room && room.on === true ? room : null;
  if (ui.view === 'live') {
    if (!ui.room) { closeLive(false, false); return toast(t('The live has ended')); }
    if (ui.room.here) ui.liveHere = true;
    else if (ui.liveHere && seat.phase === 'live') { closeLive(false, false); return toast(t('You were moved out of the room')); }
    drawLive();
  } else if (ui.view === 'library') draw();
}

/** News from the room; false = not the room's. */
function liveEvent(e) {
  if (e.e === 'live') { setRoom(e); return true; }
  if (e.e === 'liveSub') { ui.liveSub = typeof e.text === 'string' ? e.text : ''; drawLiveSub(); return true; }
  if (e.e === 'liveChat') {
    if (ui.view === 'live' && typeof e.text === 'string') { ui.chat.push(e); ui.chat.splice(0, ui.chat.length - 80); addChat(e); }
    return true;
  }
  if (e.e === 'liveHeart') { if (ui.view === 'live') floatHeart(e); return true; }
  return false;
}

function openLive() {
  if (!ui.room) return;
  if (ui.room.full && !ui.room.here) return toast(LIVE_ERRORS().full);
  player.stop();
  ui.view = 'live'; ui.open = null; ui.queue = null; ui.sheet = ''; ui.chat = []; ui.liveHere = false; ui.liveSub = ui.room.sub || '';
  history.pushState({ v: 'live' }, '');
  draw(true);
  seat.join(profile());
}

function closeLive(fromHistory, tellPc = true) {
  if (ui.view !== 'live') return;
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  seat.leave(tellPc);
  ui.view = 'library'; ui.chat = []; ui.liveHere = false;
  if (!fromHistory && history.state && history.state.v === 'live') history.back();
  draw(true);
  refresh();
}

function sayLive(input) {
  const text = input.value.trim().slice(0, 200);
  if (!text) return;
  input.value = '';
  deck.cmd('live.chat', { text }).then((a) => { if (!a.ok) toast(a.err === 'off' ? t('The host turned the chat off') : t("Couldn't send that")); });
}

function addChat(m) {
  const list = root.querySelector('.live-chat');
  if (!list) return;
  const near = list.scrollHeight - list.scrollTop - list.clientHeight < 80;
  const empty = list.querySelector('.empty');
  if (empty) empty.remove();
  list.append(h('div.msg' + (m.mine ? '.mine' : ''), faceOf(m, 30),
    h('span.bubble.glass', h('b', { style: `--tone:${m.host ? '#F2788C' : FACE_COLORS[m.color % FACE_COLORS.length] || FACE_COLORS[0]}` },
      m.host ? (deck.pc.name || t('Host')) : (m.who || ''), m.host ? h('i', t('Host')) : null), m.text)));
  while (list.children.length > 80) list.firstChild.remove();
  if (near || m.mine) list.scrollTop = list.scrollHeight;
}

function floatHeart(e) {
  const box = root.querySelector('.live-hearts');
  if (!box || box.children.length > 24) return;
  const el = ico('heart', 22 + Math.round(Math.random() * 10), { fill: true });
  el.style.color = e.host ? '#FF6B88' : FACE_COLORS[e.color % FACE_COLORS.length] || FACE_COLORS[0];
  el.style.right = (6 + Math.random() * 34) + 'px';
  el.style.setProperty('--sway', (Math.random() * 40 - 20) + 'px');
  box.append(el);
  setTimeout(() => el.remove(), 2600);
}

function drawLiveSub() {
  const el = root.querySelector('.live-sub');
  if (!el) return;
  const on = ui.room && ui.room.subs && prefs.liveSubs !== false && ui.liveSub;
  el.hidden = !on;
  el.textContent = on ? ui.liveSub : '';
}

function drawLive() {
  const stage = root.querySelector('.live-stage'), r = ui.room;
  if (!stage || !r) return;
  const mid = h('div.mid');
  if (seat.phase === 'error') {
    mid.append(h('div.stage-note.err', LIVE_ERRORS()[seat.err] || LIVE_ERRORS().failed,
      h('button.tap', { type: 'button', onclick: (e) => { e.stopPropagation(); ui.liveHere = false; seat.join(profile()); } }, t('Try again'))));
  } else if (seat.phase !== 'live') {
    mid.append(h('div.busy'), h('div.stage-note', t('Taking a seat…')));
  } else if (seat.quiet) {
    mid.append(h('button.sound-on.tap', { type: 'button', onclick: (e) => { e.stopPropagation(); seat.unquiet(); } }, ico('sound', 18, { stroke: 2 }), t('Tap for sound')));
  } else if (r.ended) {
    mid.append(h('div.stage-note.mid-note', t('This video is over. The host picks what is next.')));
  } else if (r.paused) {
    mid.append(h('div.stage-note.mid-note', ico('pause', 22, { fill: true }), t('The host paused')));
  }
  morph(stage.querySelector('.mid'), mid);
  const n = r.watching;
  stage.querySelector('.live-count').lastChild.textContent = String(n);
  const mute = stage.querySelector('.live-mute');
  mute.replaceChildren(ico(seat.muted ? 'mute' : 'sound', 18, { stroke: 2 }));
  mute.setAttribute('aria-label', seat.muted ? t('Sound on') : t('Sound off'));
  mute.setAttribute('aria-pressed', String(seat.muted));
  const cc = stage.querySelector('.live-cc');
  cc.hidden = !(r.subs || r.burned);
  cc.setAttribute('aria-pressed', String(r.burned || prefs.liveSubs !== false));
  const pc = deck.pc.name || 'PC';
  root.querySelector('.live-title').textContent = r.name || r.title || t('Live room');
  root.querySelector('.live-by').textContent = [r.title && r.title !== r.name ? r.title : '', t('hosted by {pc}', { pc })].filter(Boolean).join(' · ');
  // the seats, as the phone's: the host, who is here, the seats still free
  const people = r.people || [];
  morph(root.querySelector('.live-people'), h('div.live-people',
    h('span.person.host', h('span.ring', look(deck.pc.look, 52, 26)), h('small.clip', t('Host'))),
    people.map((p) => h('span.person' + (p.you ? '.you' : ''), h('span.ring', faceOf(p, 52)), h('small.clip', p.you ? t('You') : p.name || ''))),
    Array.from({ length: Math.max(0, (r.seats || 0) - people.length) }, () => h('span.person.free', h('span.ring', ico('plus', 18, { stroke: 2.2 })), h('small.clip', t('Free seat'))))));
  const say = root.querySelector('.live-say');
  say.querySelector('input').disabled = !r.chat;
  say.querySelector('input').placeholder = r.chat ? t('Say something…') : t('The host turned the chat off');
  say.querySelector('.send').disabled = !r.chat;
  say.querySelector('.heart').hidden = !r.hearts;
  drawLiveSub();
  document.title = (r.title || t('Live room')) + ' · LIVE · TMSP Link';
  mediaNow();
}

function liveScreen() {
  const full = () => {
    const stage = root.querySelector('.live-stage');
    if (document.fullscreenElement) return void document.exitFullscreen();
    if (stage.requestFullscreen) stage.requestFullscreen().catch(() => {});
    else if (liveMedia.webkitEnterFullscreen) liveMedia.webkitEnterFullscreen();
  };
  const r = ui.room, v = (ui.videos || []).find((x) => x.id === r.id);
  // two taps on the picture send a heart, and again for every tap that follows fast (the page's
  // `touch-action: manipulation` keeps a phone's browser from zooming on them)
  let tapped = 0;
  const tap = (e) => {
    if (e.target.closest('button, input, a')) return;
    const now = performance.now(), fast = now - tapped < 380;
    tapped = now;
    if (fast) deck.cmd('live.heart');
  };
  const stage = h('div.stage.live-stage', { onclick: tap }, liveMedia, h('div.shade'),
    h('div.live-sub', { hidden: true }), h('div.live-hearts', { 'aria-hidden': 'true' }),
    h('div.ui',
      h('div.stage-top',
        h('button.back-pill.tap', { type: 'button', 'aria-label': t('Leave the room'), onclick: () => closeLive() }, ico('back', 16, { stroke: 2.6 }), h('span', t('Library'))),
        h('span.live-tag', h('i'), 'LIVE'),
        h('span.q-chip.glass.live-count', ico('eye', 13, { stroke: 2.2 }), h('span', '0')),
        h('span.grow'),
        h('button.round.tap.glass.live-cc', { type: 'button', hidden: true, 'aria-label': t('Subtitles'), onclick: () => {
          if (ui.room && ui.room.burned) return toast(t("This subtitle is part of the room's picture: it can't be hidden or restyled here."));
          setPref('liveSubs', prefs.liveSubs === false); drawLive();
        } }, ico('cc', 18, { stroke: 2 })),
        h('button.round.tap.glass.live-mute', { type: 'button', onclick: () => seat.mute(!seat.muted) }),
        h('button.round.tap.glass', { type: 'button', 'aria-label': t('Full screen'), onclick: full }, ico('full', 17))),
      h('div.mid')));
  const input = h('input', { type: 'text', maxlength: 200, enterkeyhint: 'send', autocomplete: 'off', 'aria-label': t('Say something…'),
    onkeydown: (e) => { if (e.key === 'Enter') sayLive(input); } });
  const el = h('div.screen.player.live',
    h('div.ambient', { 'aria-hidden': 'true' }, poster(r.id || 'live', { music: !!(v && v.music), cover: v ? cover(v.id, v.cover) : null })),
    h('div.player-main', stage,
      h('div.live-head', h('b.live-title.sora.clip', ''), h('small.live-by.clip', '')),
      h('div.live-people')),
    h('div.live-side',
      h('div.live-chat', { role: 'log', 'aria-label': t('Chat') }, h('div.empty', t('Say hi: everyone in the room sees it.'))),
      h('div.live-say',
        h('span.say.glass', input,
          h('button.send.tap', { type: 'button', 'aria-label': t('Send'), onclick: () => sayLive(input) }, ico('send', 16, { stroke: 2.2 }))),
        h('button.heart.tap.glass', { type: 'button', 'aria-label': t('Send a heart'), onclick: () => deck.cmd('live.heart') }, ico('heart', 21, { fill: true })))));
  return el;
}

function meSheet() {
  const b = browser(), close = () => { ui.sheet = ''; ui.renaming = false; ui.leaveArmed = false; drawSheet(); };
  const name = me() || t('No name yet');
  const since = deck.member && deck.member.since ? day(deck.member.since) : '';
  const themes = [['system', t('System')], ['light', t('Light')], ['dark', t('Dark')]], pick = prefs.theme || 'system';
  const standalone = matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  const rename = () => {
    const v = root.querySelector('#rename');
    if (v) { setPref('name', v.value.trim().slice(0, 24)); deck.rename(); }
    ui.renaming = false;
    draw(true);
  };
  return [
    h('div.sheet-head', h('span.face', (me() || b.name)[0].toUpperCase()),
      h('span.grow', h('b.sora.clip', name), h('small', t('Link member of {pc}', { pc: deck.pc.name || 'the PC' }) + (since ? ' · ' + t('since {date}', { date: since }) : ''))),
      h('button.x.tap', { type: 'button', 'aria-label': t('Close'), onclick: close }, ico('close', 15, { stroke: 2.3 }))),
    h('div.group',
      ui.renaming
        ? h('div', ico('pen', 17, { stroke: 2 }), h('input#rename', { type: 'text', maxlength: 24, value: prefs.name || '', 'aria-label': t('Your name'), autocomplete: 'nickname',
          onkeydown: (e) => { if (e.key === 'Enter') rename(); }, onblur: rename }))
        : h('button', { type: 'button', onclick: () => { ui.renaming = true; drawSheet(); setTimeout(() => { const i = root.querySelector('#rename'); if (i) i.focus(); }, 0); } },
          ico('pen', 17, { stroke: 2 }), h('span.k', t('Name')), h('span.v', name)),
      h('div', ico('globe', 17, { stroke: 2 }), h('span.k', t('This browser')), h('span.v', [b.name, b.os].filter(Boolean).join(' · '))),
      h('div', ico('shield', 17, { stroke: 2 }), h('span.k', t('What you can do')), h('span.v', t('Watch only'))),
      h('div', ico('telly', 17, { stroke: 2 }), h('span.k', t('The line to the PC')), h('span.v', deck.via === 'p2p' ? t('Straight, encrypted') : t('Through the relay, encrypted'))),
      standalone ? null : h('div', ico('phone', 17, { stroke: 2 }), h('span.k', t('Add to Home Screen')), h('span.v', t("From the browser's Share or ⋮ menu")))),
    h('div.seg', themes.map(([id, label]) => h('button.tap', { type: 'button', 'aria-pressed': String(id === pick), onclick: () => { setPref('theme', id); applyTheme(); drawSheet(); } }, label))),
    h('button.leave.tap', { type: 'button', onclick: () => { if (!ui.leaveArmed) { ui.leaveArmed = true; return drawSheet(); } ui.sheet = ''; ui.leaveArmed = false; player.stop(); deck.leave(); } },
      ui.leaveArmed ? t('Tap again to leave for good') : t('Leave: forget this browser')),
    h('div.sheet-foot', t('Only this browser is the member. To come back after leaving, or in another browser, you need a new invite.')),
    h('div.sheet-foot.mono', 'TMSP Link ' + VERSION),
  ];
}

function drawSheet() {
  for (const el of root.querySelectorAll('.scrim, .sheet')) el.remove();
  if (!ui.sheet || deck.status !== 'online') return;
  const close = () => { ui.sheet = ''; ui.renaming = false; ui.leaveArmed = false; drawSheet(); wakeStage(); };
  const keep = root.dataset.sheet === ui.sheet;
  root.dataset.sheet = ui.sheet;
  const sheet = h('div.sheet.glass', { role: 'dialog', 'aria-label': ui.sheet === 'me' ? t('You') : ui.sheet === 'add' ? t('Add to playlist') : t('Picture and sound') },
    ui.sheet === 'me' ? meSheet() : ui.sheet === 'add' ? addSheet() : qualitySheet());
  if (keep) sheet.style.animation = 'none';
  root.append(h('div.scrim', { onclick: close }), sheet);
}
addEventListener('keydown', (e) => { if (e.key === 'Escape' && ui.sheet) { ui.sheet = ''; ui.add = null; root.dataset.sheet = ''; drawSheet(); } });

// ---- drawing ----
function draw(force) {
  const online = deck.status === 'online';
  const r = ui.room;
  const what = !online ? 'gate:' + deck.status + deck.why : ui.view === 'player' && ui.open ? 'player:' + ui.open.row.id : ui.view === 'live' && r ? 'live'
    : ui.tab === 'lists' ? 'lists:' + JSON.stringify([ui.lists, ui.shared, ui.plist, ui.plRename, ui.plDel, prefs.plShuffle, prefs.plRepeat, prefs.plCrossfade, !!deck.tunnel, !!r, (ui.videos || []).length])
      : 'lib:' + JSON.stringify([ui.videos, ui.search !== null, deck.via, !!deck.tunnel, r && [r.title, r.name, r.watching, r.full, r.here]]);
  if (ui.drag && !force) return;                 // a row is being moved: nothing under the finger changes
  if (!force && what === ui.drawn) return;
  ui.drawn = what;
  if (!ui.sheet) root.dataset.sheet = '';
  const old = root.querySelector('.lib');
  const scroll = old ? old.scrollTop : 0;
  let screen;
  if (!online) screen = gate();
  else if (ui.view === 'player' && ui.open) screen = playerScreen();
  else if (ui.view === 'live' && r) screen = liveScreen();
  else screen = library();
  const focused = document.activeElement && document.activeElement.matches('.gate input') ? [...root.querySelectorAll('.gate input')].indexOf(document.activeElement) : -1;
  const cur = root.querySelector(':scope > .screen');
  // the library is kept and only what changed is touched: it is asked again every few seconds, and building the
  // page anew each time made it blink (pictures loading again, every animation starting over)
  // the library's pages (home, the playlists, one playlist) are built differently: morph only within one
  const same = !!cur && cur.classList.contains('lib') && screen.classList.contains('lib') && (cur.dataset.page || '') === (screen.dataset.page || '');
  if (same) screen = morph(cur, screen);
  else root.replaceChildren(aurora(), screen);
  if (same) screen.scrollTop = scroll;
  if (focused >= 0) { const again = root.querySelectorAll('.gate input')[focused]; if (again) { again.focus(); again.setSelectionRange(again.value.length, again.value.length); } }
  if (screen.classList.contains('live')) { for (const m of ui.chat) addChat(m); drawLive(); }
  else if (screen.classList.contains('player')) { drawStage(); drawList(); }
  drawSheet();
  mediaNow();
  address();
  if (screen.classList.contains('live')) return;
  document.title = online && ui.open ? ui.open.row.title + ' · TMSP Link' : (deck.pc.name ? deck.pc.name + ' · TMSP Link' : 'TMSP Link');
}

deck.on((what, data) => {
  if (what === 'status') {
    if (deck.status === 'online') { setRoom(deck.state.live); refresh(); }
    else if (deck.status !== 'connecting') {
      if (ui.view === 'player' && deck.status !== 'offline') { player.stop(); ui.view = 'library'; ui.open = null; ui.queue = null; }
      if (ui.view === 'live') { seat.leave(false); ui.view = 'library'; }
      ui.room = null;
    }
    // in the room the picture has its own line: it goes on while the line for words comes back
    if (deck.status === 'connecting' && ui.view === 'live') return;
    // a short drop while watching: stay on the player, it goes on when the line is back
    if (deck.status === 'connecting' && ui.view === 'player') return;
    if (deck.status === 'offline' && ui.view === 'player' && deck.member) return;
    draw();
  } else if (what === 'straight') {
    if (ui.view === 'library') draw(); else if (ui.view === 'player') player.resume();
  } else if (what === 'ping') {
    const line = root.querySelector('#line');
    if (line) line.textContent = (deck.via === 'p2p' ? t('Straight to the PC') : t('Through the relay')) + (deck.ms ? ` · ${deck.ms} ms` : '');
    if (ui.view === 'player') drawAbout();
  } else if (what === 'lost') {
    if (ui.view === 'player') { player.gen++; player._set('opening', { note: 'reach' }); }
  } else if (what === 'state') {
    setRoom(data && data.live);
    refresh();
  } else if (what === 'event') {
    if (!liveEvent(data || {})) refresh();
  }
});

setInterval(() => {
  if (document.hidden || deck.status !== 'online' || ui.view !== 'library' || ui.sheet) return;
  refresh();
  if (ui.tab === 'lists' && !ui.drag && !ui.plRename) { if (ui.plist) loadList(ui.plist.id); else loadLists(); }
}, 5000);
document.addEventListener('visibilitychange', () => { if (!document.hidden) { deck.wake(); refresh(); } });
addEventListener('online', () => deck.wake());
addEventListener('pagehide', () => { if (ui.view === 'player') player.stop(); if (ui.view === 'live') seat.leave(); });

draw(true);
deck.start();
