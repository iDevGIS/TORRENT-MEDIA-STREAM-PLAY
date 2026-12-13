// Playing a video or a track of the PC in the page. Everything comes straight from the PC through the "http"
// tunnel of the peer connection (core/p2p.js): nothing is fetched from an address.
//   a video  the PC transcodes it to HLS (app/p2pstream/deck/hls.py: H.264 + AAC in 4-second MPEG-TS segments, every
//            level cut at the same times) and hls.js plays it through Media Source Extensions with a loader that
//            reads the playlists and segments from the tunnel. iPhones need iOS 17.1 (ManagedMediaSource).
//   a track  music is never transcoded: the file is read whole through the tunnel and played from memory.
//   a crossfade (a playlist, song into song): a song plays from memory, so the next one can be asked for and read
//            while this one still plays (preload). At the fade a second <audio> (the tail) takes over this song's
//            last seconds from the same memory and goes down, and the page's own element starts the next one and
//            comes up: the page's element always holds the song that is coming, as the PC's player does
//            (app/p2pstream/crossfade.py). Volumes only: sound through Web Audio stops when a phone's screen locks.
// The PC keeps this browser's place in every video (`position` every 10 s, `stop` on the way out).
import { tunnelled } from './core/p2p.js';
import { gainIn, gainOut, SECONDS } from './core/fade.js';

const HLS_SRC = '/_/vendor/hls.light.min.js';
const TUNNEL_WAIT = 25000;        // going straight to the PC can take this long after the page opens
const SAVE_EVERY = 10000;
const FADE_TICK = 40;

let hlsLib = null;

/** hls.js (vendored, loaded the first time a video plays); null when it can't load. */
function loadHls() {
  if (window.Hls) return Promise.resolve(window.Hls);
  if (!hlsLib) {
    hlsLib = new Promise((resolve) => {
      const s = document.createElement('script');
      s.src = HLS_SRC;
      s.onload = () => resolve(window.Hls || null);
      s.onerror = () => { hlsLib = null; resolve(null); };
      document.head.append(s);
    });
  }
  return hlsLib;
}

/** hls.js's loader, reading from the tunnel instead of the network. */
function tunnelLoader(getTunnel) {
  return class TunnelLoader {
    constructor() {
      this.stats = { aborted: false, loaded: 0, retry: 0, total: 0, chunkCount: 0, bwEstimate: 0,
        loading: { start: 0, first: 0, end: 0 }, parsing: { start: 0, end: 0 }, buffering: { start: 0, first: 0, end: 0 } };
      this.ctl = null; this.callbacks = null; this.context = null;
    }

    load(context, config, callbacks) {
      const s = this.stats, tunnel = getTunnel();
      this.context = context; this.callbacks = callbacks;
      s.loading.start = performance.now();
      if (!tunnel || !tunnelled(context.url)) {
        return void queueMicrotask(() => this.callbacks && callbacks.onError({ code: 0, text: 'no line to the PC' }, context, null, s));
      }
      this.ctl = new AbortController();
      const range = context.rangeEnd ? `bytes=${context.rangeStart || 0}-${context.rangeEnd - 1}` : undefined;
      tunnel.get(context.url, {
        signal: this.ctl.signal, first: true, range,
        onHead: () => { s.loading.first = performance.now(); },
        onProgress: (n, total) => { s.loaded = n; s.total = total; s.chunkCount++; },
      }).then((res) => {
        if (s.aborted || !this.callbacks) return;
        if (res.status < 200 || res.status >= 300) return callbacks.onError({ code: res.status, text: 'HTTP ' + res.status }, context, null, s);
        s.loading.first = s.loading.first || performance.now();
        s.loading.end = performance.now();
        s.loaded = s.total = res.body.length;
        const data = context.responseType === 'arraybuffer' ? res.body.buffer : new TextDecoder().decode(res.body);
        callbacks.onSuccess({ url: context.url, data, code: res.status }, s, context, null);
      }).catch((e) => {
        if (s.aborted || !this.callbacks) return;
        if (e && e.message === 'timeout') callbacks.onTimeout(s, context, null);
        else callbacks.onError({ code: 0, text: String(e && e.message) }, context, null, s);
      });
    }

    abort() { this.stats.aborted = true; if (this.ctl) this.ctl.abort(); }
    destroy() { this.abort(); this.callbacks = null; }
    getCacheAge() { return null; }
    getResponseHeader() { return null; }
  };
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** Can a script set an element's volume here? (Not on iPhones and iPads: always 1.) Without it, no crossfade. */
export const canFade = (() => {
  try {
    const a = document.createElement('audio');
    a.volume = 0.5;
    return a.volume === 0.5;
  } catch { return false; }
})();

export class Player {
  /** media: the page's <video>; tell(): something to redraw changed. */
  constructor(deck, media, tell) {
    this.deck = deck; this.media = media; this.tell = tell;
    this.hls = null; this.blob = '';
    this.gen = 0;
    this.row = null;              // the video (a library row)
    this.episode = -1;            // the file index asked for (-1: the PC picks)
    this.info = null;             // the PC's answer to `play`
    this.phase = 'idle';          // idle | opening | ready | error
    this.note = '';               // while opening: what is going on (a key for the page's words)
    this.pct = 0;                 // a track on its way: 0..1
    this.err = '';                // direct | not_ready | not_found | format | browser | failed
    this.quality = 'auto';        // or a level's id ("720")
    this.levels = [];             // [{id, height, bps}] biggest first, without "audio"
    this.level = '';              // the level on screen now
    this.picks = { audio: 0, sub: 0 };
    this._saver = 0; this._tries = 0;
    this.pre = null;              // the next song, read ahead for a crossfade: {key, row, episode, info, blob} (blob '' = on its way)
    this.crossing = false;        // a crossfade is taking over: the song's end is not the list's business now
    this._fade = null;            // {tail, blob, t0, in0, timer}
    media.addEventListener('ended', () => { if (this.crossing) return; this._save(true); this.tell('ended'); });
    media.addEventListener('pause', () => { if (this._fade && this._fade.in0) this.endFade(); this._save(); });
    media.addEventListener('playing', () => { if (this._fade && !this._fade.in0) this._fade.in0 = performance.now(); });
  }

  get playing() { return this.phase === 'ready' && !this.media.paused; }
  get music() { return !!(this.info && !this.info.hls); }
  get tracks() { return this.info && this.info.hls && this.info.hls.tracks ? this.info.hls.tracks : { audio: [], subs: [] }; }

  _set(phase, more = {}) { this.phase = phase; Object.assign(this, more); this.tell('player'); }

  /** Plays `row` (its file `episode`, or the PC's pick). opts: {position: start there instead of where it was left}. */
  async start(row, episode = -1, opts = {}) {
    const gen = ++this.gen, live = () => gen === this.gen;
    this.endFade();
    const pre = this._takePre(row, episode);
    this._teardown();
    if (pre) {                    // read ahead for a crossfade that didn't happen: it starts at once
      this.row = row; this.episode = pre.episode; this.info = pre.info; this.levels = []; this.level = ''; this.pct = 1;
      this.err = '';
      this.blob = pre.blob; this.media.src = pre.blob;
      return this._ready();
    }
    this.row = row; this.episode = episode; this.info = null; this.levels = []; this.level = ''; this.pct = 0;
    this._set('opening', { note: 'reach', err: '' });
    const until = Date.now() + TUNNEL_WAIT;
    while (!this.deck.tunnel) {
      if (!live()) return;
      if (Date.now() > until || typeof RTCPeerConnection === 'undefined') return this._set('error', { err: 'direct' });
      await sleep(250);
    }
    let r = null;
    for (let i = 0; i < 5 && live(); i++) {
      const args = { id: row.id, episode, quality: row.music ? 'original' : 'auto', audio: this.picks.audio, sub: this.picks.sub };
      r = await this.deck.cmd('play', args, 70000);
      if (!live()) return;
      if (r.ok || !['not_ready', 'away', 'closed', 'timeout'].includes(r.err)) break;
      this._set('opening', { note: r.err === 'not_ready' ? 'getting' : 'reach' });       // the PC is fetching its first pieces
      await sleep(r.err === 'not_ready' ? 1500 : 2500);
      while (live() && !this.deck.tunnel && Date.now() < until + TUNNEL_WAIT) await sleep(250);
    }
    if (!live()) return;
    if (!r || !r.ok) return this._set('error', { err: ['not_ready', 'not_found'].includes(r && r.err) ? r.err : 'failed' });
    this.info = r.r;
    this.episode = Number.isInteger(r.r.episode) ? r.r.episode : episode;
    const at = opts.position !== undefined ? opts.position : (r.r.resume || 0);
    if (r.r.hls) return this._hls(gen, r.r.hls, at);
    if (row.music || String(r.r.mime || '').startsWith('audio/')) return this._track(gen, r.r, at);
    this._set('error', { err: 'format' });                 // a video the PC could not transcode
  }

  async _hls(gen, info, at) {
    const live = () => gen === this.gen;
    this._set('opening', { note: 'starting' });
    const Hls = await loadHls();
    if (!live()) return;
    if (!Hls || !Hls.isSupported()) return this._set('error', { err: 'browser' });
    this.levels = (info.levels || []).filter((l) => l.id !== 'audio').sort((a, b) => b.height - a.height);
    const hls = this.hls = new Hls({
      loader: tunnelLoader(() => this.deck.tunnel),
      startPosition: at > 1 && at < (info.duration || 0) - 5 ? at : -1,
      maxBufferLength: 30, maxMaxBufferLength: 60, backBufferLength: 30,
      // the PC makes a segment when it is asked for: after a jump the first one can take a while
      fragLoadPolicy: { default: { maxTimeToFirstByteMs: 60000, maxLoadTimeMs: 120000,
        timeoutRetry: { maxNumRetry: 2, retryDelayMs: 0, maxRetryDelayMs: 0 },
        errorRetry: { maxNumRetry: 5, retryDelayMs: 800, maxRetryDelayMs: 4000 } } },
    });
    hls.on(Hls.Events.MANIFEST_PARSED, () => {
      if (!live()) return;
      // a start at 720p (or the biggest below it), as the phone does; hls.js lists levels smallest first
      let start = 0;
      hls.levels.forEach((l, i) => { if (l.height <= 720) start = i; });
      hls.startLevel = start;
      this._pick();
      this._ready();
    });
    hls.on(Hls.Events.LEVEL_SWITCHED, (_, d) => {
      const l = hls.levels[d.level];
      if (l && live()) { this.level = String(this._idOf(l)); this.tell('player'); }
    });
    hls.on(Hls.Events.ERROR, (_, d) => {
      if (!d.fatal || !live()) return;
      if (d.type === Hls.ErrorTypes.MEDIA_ERROR && this._tries++ < 3) return hls.recoverMediaError();
      if (d.type === Hls.ErrorTypes.NETWORK_ERROR && this.deck.tunnel && this._tries++ < 3) return hls.startLoad();
      if (!this.deck.tunnel) return;                         // the line went: resume() brings it back
      this._set('error', { err: 'failed' });
    });
    hls.loadSource(info.base.replace(/\/+$/, '') + '/index.m3u8');
    hls.attachMedia(this.media);
  }

  _idOf(level) {
    const m = /(\w+)\.m3u8/.exec(level.url ? (Array.isArray(level.url) ? level.url[0] : level.url) : '');
    return m ? m[1] : level.height;
  }

  _pick() {
    if (!this.hls) return;
    const i = this.quality === 'auto' ? -1 : this.hls.levels.findIndex((l) => String(this._idOf(l)) === this.quality);
    this.hls.nextLevel = i;
    if (i < 0 && this.quality !== 'auto') this.quality = 'auto';
  }

  async _track(gen, info, at) {
    const live = () => gen === this.gen;
    this._set('opening', { note: 'loading', pct: 0 });
    let res;
    try {
      res = await this.deck.tunnel.get(info.url, { first: true, onProgress: (n, total) => {
        const p = total ? n / total : 0;
        if (live() && p - this.pct >= 0.02) { this.pct = p; this.tell('player'); }
      } });
    } catch { res = null; }
    if (!live()) return;
    if (!res || res.status < 200 || res.status >= 300) return this.deck.tunnel ? this._set('error', { err: 'failed' }) : undefined;
    this.blob = URL.createObjectURL(new Blob([res.body], { type: info.mime || 'audio/mpeg' }));
    this.media.src = this.blob;
    if (at > 1) this.media.addEventListener('loadedmetadata', () => { if (live() && at < this.media.duration - 3) this.media.currentTime = at; }, { once: true });
    this._ready();
  }

  // ---- crossfade ----
  static key(row, episode) { return row.id + ':' + episode; }

  /** The read-ahead song if it is this one and all here; any other is thrown away. */
  _takePre(row, episode) {
    const pre = this.pre;
    this.pre = null;
    if (!pre) return null;
    if (row && pre.blob && pre.key === Player.key(row, episode)) return pre;
    if (pre.blob) URL.revokeObjectURL(pre.blob);
    return null;
  }

  dropPre() { this._takePre(null, -1); }

  /**
   * Reads the song that follows while this one plays from memory. The PC is asked for it as for any `play`; this
   * song's place is still saved by its own id. true = it is here (player.pre).
   */
  async preload(row, episode) {
    const key = Player.key(row, episode);
    if (this.pre && this.pre.key === key) return !!this.pre.blob;
    this.dropPre();
    if (!this.deck.tunnel || !this.music || this.phase !== 'ready') return false;
    const pre = this.pre = { key, row, episode, info: null, blob: '' };
    const mine = () => this.pre === pre;
    const r = await this.deck.cmd('play', { id: row.id, episode, quality: 'original', audio: 0, sub: 0 }, 30000);
    if (!mine()) return false;
    if (!r.ok || r.r.hls || !this.deck.tunnel) { this.pre = null; return false; }
    let res;
    try { res = await this.deck.tunnel.get(r.r.url, { first: true }); } catch { res = null; }
    if (!mine()) return false;
    if (!res || res.status < 200 || res.status >= 300) { this.pre = null; return false; }
    pre.info = r.r;
    pre.episode = Number.isInteger(r.r.episode) ? r.r.episode : episode;
    pre.blob = URL.createObjectURL(new Blob([res.body], { type: r.r.mime || 'audio/mpeg' }));
    return true;
  }

  /**
   * Fades this song into the read-ahead one over `seconds`. false = nothing was changed (not read yet, or the
   * browser would not start a second sound): this song plays to its end as ever.
   */
  async crossTo(row, episode, seconds = SECONDS) {
    const pre = this.pre, m = this.media;
    if (this.crossing || this._fade || !canFade || !pre || !pre.blob || pre.key !== Player.key(row, episode)) return false;
    if (this.phase !== 'ready' || !this.music || !this.blob || m.paused) return false;
    const gen = this.gen;
    this.crossing = true;
    const tail = new Audio();
    tail.preload = 'auto';
    const quit = () => { tail.pause(); tail.removeAttribute('src'); };
    try {
      await new Promise((ok, no) => {
        tail.addEventListener('loadedmetadata', ok, { once: true });
        tail.addEventListener('error', no, { once: true });
        setTimeout(no, 1500);
        tail.src = this.blob;
      });
      if (gen !== this.gen || this.pre !== pre || m.paused || m.ended) throw new Error('moved on');
      tail.currentTime = m.currentTime;
      await tail.play();                       // refused without a tap in some browsers: then no crossfade
      if (gen !== this.gen || this.pre !== pre) throw new Error('moved on');
    } catch {
      quit();
      this.crossing = false;
      if (gen === this.gen && m.ended) { this._save(true); this.tell('ended'); }     // it ended while we tried
      return false;
    }
    // the tail sounds: the page's element lets go of this song (its memory is the tail's now) and takes the next
    this._save(true);
    const old = this.blob;
    this.blob = '';
    this.pre = null;
    this.gen++;
    this._teardown();
    this._fade = { tail, blob: old, seconds, t0: performance.now(), in0: 0, timer: 0 };
    this._fade.timer = setInterval(() => this._fadeStep(), FADE_TICK);
    tail.addEventListener('ended', () => { if (this._fade && this._fade.tail === tail) this._fade.out = true; });
    m.volume = 0;
    this.row = row; this.episode = pre.episode; this.info = pre.info; this.levels = []; this.level = ''; this.pct = 1;
    this.err = '';
    this.blob = pre.blob; m.src = pre.blob;
    this.crossing = false;
    this._ready();
    return true;
  }

  _fadeStep() {
    const f = this._fade;
    if (!f) return;
    const now = performance.now(), out = (now - f.t0) / 1000, came = f.in0 ? (now - f.in0) / 1000 : 0;
    try { f.tail.volume = gainOut(out, f.seconds); this.media.volume = gainIn(came, f.seconds); } catch { /* */ }
    if ((out >= f.seconds || f.out) && came >= f.seconds) this.endFade();
    else if (out >= f.seconds && !f.out) { f.out = true; f.tail.pause(); }
  }

  /** The fade is over, or is called off: the tail goes quiet and this element is at full volume again. */
  endFade() {
    const f = this._fade;
    this._fade = null;
    try { this.media.volume = 1; } catch { /* */ }
    if (!f) return;
    clearInterval(f.timer);
    f.tail.pause();
    f.tail.removeAttribute('src');
    try { f.tail.load(); } catch { /* */ }
    URL.revokeObjectURL(f.blob);
  }

  _ready() {
    this._tries = 0;
    this._set('ready', { note: '' });
    this.media.play().catch(() => this.tell('player'));     // no tap to stand on: the big Play button is there
    clearInterval(this._saver);
    this._saver = setInterval(() => { if (this.playing) this._save(); }, SAVE_EVERY);
  }

  /** The line to the PC dropped and is back (or will be): go on from where the picture was. */
  resume() {
    if (!this.row || this.phase === 'idle') return;
    const at = this.media.currentTime || (this.info && this.info.resume) || 0;
    return this.start(this.row, this.episode, { position: at });
  }

  setQuality(q) { this.quality = q; this._pick(); this.tell('player'); }

  /** Another sound track, or a subtitle (burned into the picture by the PC; -1 = none): the PC starts over there. */
  setTracks(picks) {
    Object.assign(this.picks, picks);
    if (this.row && this.info && this.info.hls) this.start(this.row, this.episode, { position: this.media.currentTime || 0 });
  }

  toggle() {
    if (this.phase !== 'ready') return;
    if (this.media.paused) this.media.play().catch(() => {}); else this.media.pause();
  }

  seek(seconds) {
    if (this.phase !== 'ready' || !Number.isFinite(this.media.duration)) return;
    this.media.currentTime = Math.max(0, Math.min(seconds, this.media.duration - 0.5));
  }

  _save(end = false) {
    const m = this.media;
    if (!this.row || this.phase !== 'ready' || !Number.isFinite(m.duration) || m.duration <= 0) return;
    const position = end ? m.duration : m.currentTime;
    if (position < 1) return;
    this.deck.cmd('position', { id: this.row.id, episode: this.episode, position, duration: m.duration }, 8000);
  }

  _teardown() {
    clearInterval(this._saver);
    if (this.hls) { try { this.hls.destroy(); } catch { /* */ } this.hls = null; }
    this.media.pause();
    this.media.removeAttribute('src');
    try { this.media.load(); } catch { /* */ }
    if (this.blob) { URL.revokeObjectURL(this.blob); this.blob = ''; }
  }

  /** Leaving the player: the PC stops making segments and keeps the place. */
  stop() {
    const m = this.media, row = this.row;
    const had = this.phase === 'ready' && Number.isFinite(m.duration) && m.currentTime >= 1;
    const args = row ? { id: row.id, ...(had ? { position: m.currentTime, duration: m.duration } : {}) } : null;
    if (had) this._save();
    this.gen++;
    this.endFade();
    this.dropPre();
    this._teardown();
    this.row = null; this.info = null; this.picks = { audio: 0, sub: 0 };
    this.phase = 'idle';
    if (args) this.deck.cmd('stop', args, 8000);
  }
}
