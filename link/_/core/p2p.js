// Straight to the PC (the PC's side: app/p2pstream/deck/p2p.py; the phone's twin: mobile/lib/deck/p2p.dart).
// One RTCPeerConnection, set up through the sealed relay session (p2p.ice, then p2p.offer), the browser making the
// offer and two ordered, reliable data channels:
//   "deck"  the same sealed tmsp/1 frames as the relay (the browser signs in again with its token)
//   "http"  a tunnel to the PC's own servers: the PC names them http://pc.p2p:<port>/..., and Tunnel.get() reads them
// No tracks, no getUserMedia: no permissions. Candidates go into the SDP (no trickle). The SDP and the TURN login
// are never logged.
import { Frames } from './link.js';

const GATHER = 6000;          // gathering waits at most this long,
const LAST_CANDIDATE = 250;   // and only this much more once the TURN candidate is in
const SETUP = 25000;          // from the offer to both channels open
export const P2P_ORIGIN = 'http://pc.p2p:';

export class RtcPeer {
  constructor(ice) {
    this.pc = new RTCPeerConnection({ iceServers: ice, bundlePolicy: 'max-bundle' });
    this.closed = false;
    this.onClosed = null;
    this.tunnel = null;
    this.frames = null;
    this.pc.onconnectionstatechange = () => {
      if (['failed', 'closed', 'disconnected'].includes(this.pc.connectionState)) this.close();
    };
  }

  /** Makes both channels and the offer with its candidates. */
  async offer() {
    const pc = this.pc;
    const deck = pc.createDataChannel('deck', { ordered: true });
    const http = pc.createDataChannel('http', { ordered: true });
    http.binaryType = 'arraybuffer';
    this.frames = new Frames((t) => deck.send(t), () => this.close());
    this.tunnel = new Tunnel(http);
    deck.onmessage = (e) => { if (typeof e.data === 'string') this.frames.got(e.data); };
    http.onmessage = (e) => this.tunnel.got(e.data);
    this._opened = Promise.all([deck, http].map((ch) => new Promise((resolve, reject) => {
      ch.onopen = resolve;
      ch.onclose = () => { reject(new Error('closed')); this.close(); };
    })));
    this._opened.catch(() => {});
    const gathered = new Promise((resolve) => {
      let relayed = false;
      pc.onicegatheringstatechange = () => { if (pc.iceGatheringState === 'complete') resolve(); };
      // "complete" can take seconds after the useful candidates are in; the TURN one comes last of those
      pc.onicecandidate = (e) => {
        if (!e.candidate) return resolve();
        if (!relayed && e.candidate.candidate.includes(' typ relay')) { relayed = true; setTimeout(resolve, LAST_CANDIDATE); }
      };
      setTimeout(resolve, GATHER);
    });
    await pc.setLocalDescription(await pc.createOffer());
    await gathered;
    const sdp = pc.localDescription ? pc.localDescription.sdp : '';
    if (!sdp.startsWith('v=0')) throw new Error('no usable sdp');
    return sdp;
  }

  /** The PC's answer; resolves once both channels are open. */
  async accept(sdp) {
    await this.pc.setRemoteDescription({ type: 'answer', sdp });
    let timer;
    const late = new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('timeout')), SETUP); });
    try { await Promise.race([this._opened, late]); } finally { clearTimeout(timer); }
  }

  close() {
    if (this.closed) return;
    this.closed = true;
    if (this.tunnel) this.tunnel.close();
    if (this.frames) this.frames.ended(0);
    try { this.pc.close(); } catch { /* gone already */ }
    if (this.onClosed) this.onClosed();
  }
}

/** A URL the PC gave: is it one of its own servers behind the tunnel? */
export const tunnelled = (url) => typeof url === 'string' && url.startsWith(P2P_ORIGIN);

/**
 * The "http" channel: GET http://pc.p2p:<port>/<path> goes to the PC as {"i","p","u","r"?} and comes back as a head
 * {"i","s","h"}, binary chunks (<i: 4 bytes BE><bytes>) and an end {"i","e":1}; {"i","x":1} cancels.
 * The PC keeps at most 8 open (the rest get 429): at most LIMIT run here, the player's ahead of covers.
 */
export class Tunnel {
  static LIMIT = 6;

  constructor(channel) {
    this.ch = channel;
    this.closed = false;
    this._open = new Map();
    this._next = 1;
    this._running = 0;
    this._queue = [];
    this.received = 0;             // bytes, for the "x Mb/s" in the player
  }

  got(data) {
    if (typeof data !== 'string') {
      const b = new Uint8Array(data);
      if (b.length < 4) return;
      const r = this._open.get(new DataView(b.buffer, b.byteOffset, 4).getUint32(0));
      if (r) { this.received += b.length - 4; r.chunk(b.subarray(4)); }
      return;
    }
    let m;
    try { m = JSON.parse(data); } catch { return; }
    const r = m && this._open.get(m.i);
    if (!r) return;
    if (Number.isInteger(m.s)) r.head(m.s, m.h && typeof m.h === 'object' ? m.h : {});
    if (m.e === 1) r.end();
  }

  /**
   * Reads a URL whole. opts: {range?: "bytes=a-b", signal?, first?: true puts it ahead of the queue,
   * onHead?(status, headers), onProgress?(bytes so far, total or 0)}.
   * Resolves {status, headers, body: Uint8Array}; rejects on a cancel, a closed channel or no answer in 60 s.
   */
  get(url, opts = {}) {
    return new Promise((resolve, reject) => {
      const m = /^http:\/\/pc\.p2p:(\d+)(\/.*)?$/.exec(url);
      if (!m || this.closed) return reject(new Error(this.closed ? 'closed' : 'not a tunnel url'));
      if (opts.signal && opts.signal.aborted) return reject(new Error('aborted'));
      const job = { port: +m[1], path: m[2] || '/', opts, resolve, reject, started: false, dropped: false };
      if (opts.signal) {
        opts.signal.addEventListener('abort', () => {
          if (job.started) return job.cancel && job.cancel();
          job.dropped = true;
          reject(new Error('aborted'));
        }, { once: true });
      }
      if (opts.first) this._queue.unshift(job); else this._queue.push(job);
      this._pump();
    });
  }

  _pump() {
    while (this._running < Tunnel.LIMIT && this._queue.length) {
      const job = this._queue.shift();
      if (!job.dropped) this._start(job);
    }
  }

  _start(job) {
    const i = this._next++;
    const parts = [];
    let size = 0, status = 0, headers = {}, total = 0, done = false;
    this._running++;
    job.started = true;
    const finish = (err) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      this._open.delete(i);
      this._running--;
      if (err) job.reject(err);
      else {
        const body = new Uint8Array(size);
        let o = 0;
        for (const p of parts) { body.set(p, o); o += p.length; }
        job.resolve({ status, headers, body });
      }
      this._pump();
    };
    let timer = setTimeout(() => { this._tell({ i, x: 1 }); finish(new Error('timeout')); }, 60000);
    job.cancel = () => { this._tell({ i, x: 1 }); finish(new Error('aborted')); };
    this._open.set(i, {
      head: (s, h) => {
        status = s; headers = h; total = parseInt(h['content-length'], 10) || 0;
        clearTimeout(timer);
        timer = setTimeout(() => { this._tell({ i, x: 1 }); finish(new Error('timeout')); }, 120000);
        if (job.opts.onHead) job.opts.onHead(s, h);
      },
      // a copy: the message's buffer belongs to the channel
      chunk: (b) => { parts.push(b.slice()); size += b.length; if (job.opts.onProgress) job.opts.onProgress(size, total); },
      end: () => finish(status ? null : new Error('no head')),
      fail: (e) => finish(e),
    });
    const ask = { i, p: job.port, u: job.path };
    if (job.opts.range) ask.r = job.opts.range;
    this._tell(ask);
  }

  _tell(m) {
    if (this.closed) return;
    try { this.ch.send(JSON.stringify(m)); } catch { /* the channel went: close() follows */ }
  }

  close() {
    if (this.closed) return;
    this.closed = true;
    for (const j of this._queue.splice(0)) if (!j.dropped) j.reject(new Error('closed'));
    for (const r of [...this._open.values()]) r.fail(new Error('closed'));
  }
}
