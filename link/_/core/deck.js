// A Link member's connection to its PC: finds the way in (the relay first, then straight to the PC over WebRTC),
// signs in, keeps trying when the line drops, and says what the page should show:
//   connecting | offline (no PC behind the address now) | join (an invite link waits for "Join") | key (an invite
//   key is needed) | gone (this browser is no member any more) | blocked | online
// The phone's twin is mobile/lib/deck/deck.dart. Nothing here touches the page: app.js listens with on().
import { openSocket } from './link.js';
import { RtcPeer } from './p2p.js';
import { readHello, Session, TmspError } from './session.js';

const RETRY_OFFLINE = 4000;       // the PC is away: look again this often
const P2P_FIRST = 600;            // after the relay connects, go straight to the PC this soon,
const P2P_AGAIN = 45000;          // and try again this often while still on the relay
const PING_EVERY = 12000;
export const KEY_TRIES = 3;       // wrong invite keys before this browser must wait
export const KEY_WAIT = 5 * 60;   // seconds

export class Deck {
  /** opts: {rid, relay: ws(s)://host, store: {get(), set(v), clear()}, intro(): {name, browser, os, app, build}, invite?: secret of #i=} */
  constructor(opts) {
    this.rid = opts.rid;
    this.url = opts.relay.replace(/\/+$/, '') + '/ws/tmsp/' + opts.rid;
    this.store = opts.store;
    this.introOf = opts.intro;
    this.invite = opts.invite || '';
    this.member = this.store.get();           // {device, token, agent, pc: {name, look}, since} or null
    this.pc = this.member && this.member.pc ? this.member.pc : { name: '', look: {} };
    this.status = 'connecting';
    this.why = '';                             // key: used | expired | bad | '' ; gone: left | ''
    this.until = 0;
    this.session = null;
    this.peer = null;
    this.ms = 0;
    this._subs = new Set();
    this._gen = 0;                             // every connect has a number: a late one is dropped
    this._timers = new Set();
    this._stopped = false;
    this._backoff = 1000;
  }

  on(fn) { this._subs.add(fn); return () => this._subs.delete(fn); }
  _tell(what = 'status', data) { for (const fn of [...this._subs]) fn(what, data); }
  _set(status, why = '', until = 0) { this.status = status; this.why = why; this.until = until; this._tell(); }

  get via() { return this.session ? this.session.via : ''; }
  get tunnel() { return this.peer && this.session && this.session.via === 'p2p' ? this.peer.tunnel : null; }
  get state() { return this.session ? this.session.state : {}; }

  _later(fn, ms) {
    const t = setTimeout(() => { this._timers.delete(t); fn(); }, ms);
    this._timers.add(t);
    return t;
  }

  _clear() { for (const t of this._timers) clearTimeout(t); this._timers.clear(); }

  start() { this._stopped = false; this._connect(); }

  stop() {
    this._stopped = true;
    this._gen++;
    this._clear();
    this._drop();
  }

  _drop() {
    const s = this.session, p = this.peer;
    this.session = null; this.peer = null;
    if (s) { s.onClose = null; s.close(); }
    if (p) { p.onClosed = null; p.close(); }
  }

  /** The page is in front again (phones close sockets of pages in the back): look now, don't wait. */
  wake() {
    if (this._stopped || this.status === 'online' || this.status === 'gone') return;
    if (this.status === 'join' || this.status === 'key') return;
    this._clear();
    this._connect();
  }

  async _connect() {
    const gen = ++this._gen;
    const live = () => gen === this._gen && !this._stopped;
    if (this.status !== 'offline' && this.status !== 'blocked') this._set('connecting');
    let frames;
    try {
      frames = await openSocket(this.url);
    } catch {
      if (!live()) return;
      this._set('offline');                    // 4404, or no network: the same to the person looking
      return void this._later(() => this._connect(), RETRY_OFFLINE);
    }
    if (!live()) return frames.close();
    try {
      const hello = await readHello(frames);
      if (!live()) return frames.close();
      if (hello.link !== true) throw new TmspError('proto');
      this._seen(hello);
      if (!this.member) {
        frames.close();                        // the PC waits 15 s for an invite: asked for again on "Join"
        return this._set(this.invite ? 'join' : 'key');
      }
      const s = await Session.open(frames, { rid: this.rid, hello, member: this.member, intro: this.introOf() });
      if (!live()) return s.close();
      this._attach(s);
    } catch (e) {
      frames.close();
      if (!live()) return;
      const code = e instanceof TmspError ? e.code : 'protocol';
      if (code === 'auth_failed') {            // removed on the PC (a new address shows as "offline": nobody answers)
        this.store.clear(); this.member = null;
        return this._set(this.invite ? 'join' : 'gone');
      }
      if (code === 'blocked') {
        this._set('blocked');
        return void this._later(() => this._connect(), 30000);
      }
      this._set('offline');
      this._backoff = Math.min(this._backoff * 2, 15000);
      this._later(() => this._connect(), this._backoff);
    }
  }

  _seen(hello) {
    if (typeof hello.name === 'string' && hello.name) {
      this.pc = { name: hello.name.slice(0, 60), look: hello.look && typeof hello.look === 'object' ? hello.look : {} };
    }
  }

  _attach(s) {
    this.session = s;
    this._backoff = 1000;
    const st = s.state;
    if (typeof st.name === 'string' && st.name) this.pc = { name: st.name, look: st.look || this.pc.look || {} };
    if (this.member) { this.member.pc = this.pc; this.store.set(this.member); }
    s.onState = (state) => {
      if (typeof state.name === 'string' && state.name) {
        this.pc = { name: state.name, look: state.look || {} };
        if (this.member) { this.member.pc = this.pc; this.store.set(this.member); }
      }
      this._tell('state', state);
    };
    s.onEvent = (e) => this._tell('event', e);
    s.onClose = () => this._lost(s);
    this._set('online');
    this._pings(s);
    if (s.via === 'relay' && typeof RTCPeerConnection !== 'undefined') this._later(() => this._straight(s), P2P_FIRST);
  }

  _lost(s) {
    if (this.session !== s) return;
    this._gen++;
    this._clear();
    this.session = null;
    const p = this.peer;
    this.peer = null;
    if (p) { p.onClosed = null; p.close(); }
    this.ms = 0;
    if (this._stopped) return;
    this._set('connecting');
    this._tell('lost');
    this._later(() => this._connect(), 300);
  }

  _pings(s) {
    const go = async () => {
      if (this.session !== s) return;
      try { this.ms = Math.round(await s.ping()); this._tell('ping'); } catch { if (this.session === s) return s.close(); }
      if (this.session === s) this._later(go, PING_EVERY);
    };
    go();
  }

  /** From the relay to a line of our own with the PC. The relay stays until the new session is up. */
  async _straight(relay) {
    if (this.session !== relay || !relay.open) return;
    const gen = this._gen;
    const again = () => { if (this.session === relay && gen === this._gen) this._later(() => this._straight(relay), P2P_AGAIN); };
    let peer = null;
    try {
      const ice = await relay.cmd('p2p.ice', {}, 10000);
      if (!ice.ok || this.session !== relay) return again();
      peer = new RtcPeer(Array.isArray(ice.r.ice) ? ice.r.ice : []);
      const sdp = await peer.offer();
      const ans = await relay.cmd('p2p.offer', { sdp }, 30000);
      if (!ans.ok || typeof ans.r.sdp !== 'string') throw new Error(ans.err || 'no answer');
      await peer.accept(ans.r.sdp);
      const s = await Session.open(peer.frames, { rid: this.rid, member: this.member, intro: this.introOf() });
      if (this.session !== relay || gen !== this._gen) { s.close(); peer.close(); return; }
      // swap: the relay's line goes quietly, the new one is the session now
      this._clear();
      relay.onClose = null; relay.onState = null; relay.onEvent = null;
      this.peer = peer;
      peer.onClosed = () => { if (this.session === s) s.close(); };
      this._attach(s);
      relay.close();
      this._tell('straight');
    } catch {
      if (peer) peer.close();
      again();
    }
  }

  /** "Join" on the invite screen, or an invite key typed in. Resolves '' when in, else the reason. */
  async join(kind, secret) {
    const gen = ++this._gen;
    this._clear();
    let frames;
    try { frames = await openSocket(this.url); } catch { return 'offline'; }
    try {
      const s = await Session.open(frames, { rid: this.rid, invite: { kind, secret }, intro: this.introOf() });
      if (gen !== this._gen) { s.close(); return 'closed'; }
      this._seen(s.hello);
      this.member = { device: s.device, token: s.token, agent: s.agent, pc: this.pc, since: Math.floor(Date.now() / 1000) };
      this.store.set(this.member);
      this.invite = '';
      this._attach(s);
      return '';
    } catch (e) {
      const code = e instanceof TmspError ? e.code : 'protocol';
      if (code === 'locked') this.until = e.until;
      if (kind === 'link' && ['used', 'expired', 'bad_invite'].includes(code)) {
        this.invite = '';
        this._set('key', code === 'bad_invite' ? 'bad' : code);
      }
      return code;
    }
  }

  /** Forget this browser's place: only a new invite brings it back. (The PC's list keeps the row until its owner removes it.) */
  leave() {
    this.stop();
    this.store.clear();
    this.member = null;
    this._set('gone', 'left');
  }

  rename() { if (this.session) this.session.intro(this.introOf()); }

  cmd(action, args, ms) {
    return this.session ? this.session.cmd(action, args, ms) : Promise.resolve({ ok: false, err: 'closed', r: {} });
  }

  paged(action, args, field) {
    return this.session ? this.session.paged(action, args, field) : Promise.resolve({ ok: false, err: 'closed', r: {} });
  }
}
