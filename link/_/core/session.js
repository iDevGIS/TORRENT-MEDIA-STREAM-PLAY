// A Link member's side of one tmsp/1 connection (the PC's side: app/p2pstream/deck/links.py LinkSession over
// deck/session.py; the phone's twin: mobile/lib/core/session.dart). A browser gets in with an invite (`join`) once,
// then with the token that gave it (`auth`). After that every frame is sealed: commands and acks, the PC's state
// and events. A Link member is always a Viewer, and the PC checks that on every command.
import { b64e, randomBytes, utf8 } from './bytes.js';
import * as tmsp from './tmsp.js';

/** Why a connection could not be opened: the PC's code (bad_invite, used, expired, full, locked, blocked,
 * auth_failed) or one of ours (untrusted, timeout, closed, protocol, proto). */
export class TmspError extends Error {
  constructor(code, until = 0) { super(code); this.code = code; this.until = until; }
}

async function plain(frames, ms) {
  let raw;
  try { raw = await frames.next(ms); } catch { throw new TmspError('timeout'); }
  if (raw === null) throw new TmspError('closed');
  if (raw.length > tmsp.MAX_FRAME_BYTES) throw new TmspError('protocol');
  let j;
  try { j = JSON.parse(raw); } catch { throw new TmspError('protocol'); }
  if (!j || typeof j !== 'object') throw new TmspError('protocol');
  if (j.t === 'error') throw new TmspError(String(j.code), Number.isFinite(j.until) ? j.until : 0);
  return j;
}

/** The PC's first words on a line: who it is, before anything is proven (shown on the invite screen only). */
export async function readHello(frames, ms = 12000) {
  const hello = await plain(frames, ms);
  if (hello.t !== 'hello' || hello.proto !== tmsp.PROTOCOL) throw new TmspError('proto');
  if (typeof hello.nonce !== 'string' || typeof hello.agent !== 'string') throw new TmspError('protocol');
  return hello;
}

export class Session {
  /**
   * Signs in on `frames`. opts: {rid, intro, hello?, member?: {device, token, agent}, invite?: {kind, secret}}.
   * With `invite` the browser becomes a member: read .device and .token afterwards and keep them.
   */
  static async open(frames, opts, ms = 15000) {
    try {
      const hello = opts.hello || await readHello(frames, ms);
      const { member, invite, intro } = opts;
      if (member && member.agent && member.agent !== hello.agent) throw new TmspError('untrusted');
      const cnonce = b64e(randomBytes(tmsp.NONCE_BYTES));
      let token, device;
      if (member) {
        ({ token, device } = member);
        frames.send(JSON.stringify({ t: 'auth', device, cnonce, mac: await tmsp.authMac(token, hello.nonce, cnonce) }));
        const r = await plain(frames, ms);
        if (r.t !== 'authed' || typeof r.smac !== 'string') throw new TmspError('protocol');
        if (!tmsp.macEquals(await tmsp.serverMac(token, hello.nonce, cnonce), r.smac)) throw new TmspError('untrusted');
      } else {
        const { id, k } = await tmsp.inviteKeys(invite.kind, invite.secret, opts.rid);
        frames.send(JSON.stringify({ t: 'join', invite: id, cnonce, ...intro }));
        const r = await plain(frames, ms);
        if (r.t !== 'joined' || typeof r.tokenx !== 'string' || typeof r.smac !== 'string' || typeof r.device !== 'string') {
          throw new TmspError('protocol');
        }
        device = r.device;
        try { token = await tmsp.maskToken(r.tokenx, k, hello.nonce, cnonce); } catch { throw new TmspError('protocol'); }
        if (!tmsp.macEquals(await tmsp.serverMac(token, hello.nonce, cnonce), r.smac)) throw new TmspError('untrusted');
      }
      const ch = await tmsp.Channel.make(await tmsp.sessionKey(token, hello.nonce, cnonce));
      const s = new Session(frames, ch, hello, device, token);
      const first = new Promise((resolve, reject) => { s._first = { resolve, reject }; });
      frames.onClosed = () => s.close();
      frames.listen((raw) => { if (!s._onFrame(raw)) s.close(); });
      s._send({ t: 'intro', ...intro });
      const timer = setTimeout(() => s._first && s._first.reject(new TmspError('timeout')), ms);
      try { await first; } finally { clearTimeout(timer); }
      return s;
    } catch (e) {
      frames.close();
      throw e instanceof TmspError ? e : new TmspError('protocol');
    }
  }

  constructor(frames, ch, hello, device, token) {
    this.frames = frames; this.ch = ch; this.hello = hello; this.device = device; this.token = token;
    this.agent = hello.agent;
    this.via = hello.via === 'p2p' ? 'p2p' : 'relay';
    this.state = {};
    this.open = true;
    this.onState = null; this.onEvent = null; this.onClose = null;
    this._out = new Map(); this._id = 1; this._pong = null; this._first = null;
  }

  _onFrame(raw) {
    if (raw.length > tmsp.MAX_FRAME_BYTES) return false;
    let m;
    try { m = JSON.parse(this.ch.open(JSON.parse(raw))); } catch { return false; }     // a bad frame: drop the line
    if (!m || typeof m !== 'object') return false;
    if (m.t === 'state') {
      const { t, ...state } = m;
      this.state = state;
      if (this._first) { this._first.resolve(); this._first = null; }
      if (this.onState) this.onState(state);
    } else if (m.t === 'ack') {
      const o = this._out.get(m.id);
      if (o) { this._out.delete(m.id); o({ ok: m.ok === true, err: m.err || null, r: m.r && typeof m.r === 'object' ? m.r : {} }); }
    } else if (m.t === 'event') {
      if (this.onEvent) this.onEvent(m);
    } else if (m.t === 'pong') {
      if (this._pong) { this._pong(); this._pong = null; }
    }
    return true;                                   // anything else: a newer PC, ignored
  }

  _send(m) {
    if (!this.open) return;
    try { this.frames.send(this.ch.seal(JSON.stringify(m))); } catch { this.close(); }
  }

  /** Sends a command; resolves {ok, err, r} (never rejects). */
  cmd(action, args = {}, ms = 40000) {
    if (!this.open) return Promise.resolve({ ok: false, err: 'closed', r: {} });
    const id = this._id++;
    const body = JSON.stringify({ t: 'cmd', id, a: action, v: args });
    if (utf8(body).length > tmsp.MAX_INNER_BYTES) return Promise.resolve({ ok: false, err: 'too_large', r: {} });
    return new Promise((resolve) => {
      const timer = setTimeout(() => { this._out.delete(id); resolve({ ok: false, err: 'timeout', r: {} }); }, ms);
      this._out.set(id, (r) => { clearTimeout(timer); resolve(r); });
      try { this.frames.send(this.ch.seal(body)); } catch { this.close(); }
    });
  }

  /** Every page of an answer that comes in pages (`library`: videos, `video`: list). */
  async paged(action, args, field) {
    let from = 0, first = null;
    const rows = [];
    for (let i = 0; i < 200; i++) {
      const a = await this.cmd(action, { ...args, from });
      if (!a.ok) return a;
      if (!first) first = a.r;
      rows.push(...(Array.isArray(a.r[field]) ? a.r[field] : []));
      if (!(a.r.next > 0)) break;
      from = a.r.next;
    }
    return { ok: true, err: null, r: { ...first, [field]: rows } };
  }

  /** Milliseconds there and back; rejects when no answer comes. */
  ping(ms = 5000) {
    const t0 = performance.now();
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => { this._pong = null; reject(new Error('timeout')); }, ms);
      this._pong = () => { clearTimeout(timer); resolve(performance.now() - t0); };
      this._send({ t: 'ping' });
    });
  }

  /** The browser's name changed: the PC's Link page shows it. */
  intro(intro) { this._send({ t: 'intro', ...intro }); }

  close() {
    if (!this.open) return;
    this.open = false;
    for (const o of this._out.values()) o({ ok: false, err: 'closed', r: {} });
    this._out.clear();
    if (this._first) { this._first.reject(new TmspError('closed')); this._first = null; }
    this.frames.close();
    if (this.onClose) this.onClose();
  }
}
