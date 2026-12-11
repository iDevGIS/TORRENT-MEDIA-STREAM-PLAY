// A line of text frames to the PC: the relay's WebSocket, or the "deck" data channel of a peer connection.
// Both look the same to a Session: send(text), next(ms) -> the next frame (null = closed), close().

export class Frames {
  constructor(sendFn, closeFn) {
    this._send = sendFn; this._close = closeFn;
    this._queue = []; this._wait = null; this.closed = false;
    this.code = 0;                 // a WebSocket's close code (4404 = the PC is not there)
    this.onFrame = null;           // once a Session listens, frames go here instead of the queue
    this.onClosed = null;
  }

  got(textFrame) {
    if (this.closed) return;
    if (this.onFrame) return this.onFrame(textFrame);
    if (this._wait) { const w = this._wait; this._wait = null; w(textFrame); } else this._queue.push(textFrame);
  }

  ended(code = 0) {
    if (this.closed) return;
    this.closed = true; this.code = code;
    if (this._wait) { const w = this._wait; this._wait = null; w(null); }
    if (this.onClosed) this.onClosed(code);
  }

  /** The next frame; null when the line closed; rejects 'timeout' after ms. */
  next(ms) {
    if (this._queue.length) return Promise.resolve(this._queue.shift());
    if (this.closed) return Promise.resolve(null);
    return new Promise((resolve, reject) => {
      const t = setTimeout(() => { this._wait = null; reject(new Error('timeout')); }, ms);
      this._wait = (v) => { clearTimeout(t); resolve(v); };
    });
  }

  /** Hands every frame to fn from now on (the ones already waiting first). */
  listen(fn) {
    this.onFrame = fn;
    while (this._queue.length && !this.closed) fn(this._queue.shift());
  }

  send(textFrame) {
    if (this.closed) return;
    try { this._send(textFrame); } catch { this.close(); }
  }

  close() {
    if (this.closed) return;
    try { this._close(); } catch { /* gone already */ }
    this.ended(0);
  }
}

/** Opens the relay's room of a PC. Rejects with {code} when it can't (4404: no PC behind this address now). */
export function openSocket(url, ms = 10000) {
  return new Promise((resolve, reject) => {
    let ws, done = false;
    try { ws = new WebSocket(url); } catch { return reject(Object.assign(new Error('socket'), { code: 0 })); }
    const frames = new Frames((t) => ws.send(t), () => ws.close(1000));
    const timer = setTimeout(() => { if (!done) { done = true; try { ws.close(); } catch { /* */ } reject(Object.assign(new Error('timeout'), { code: 0 })); } }, ms);
    ws.onopen = () => { if (!done) { done = true; clearTimeout(timer); resolve(frames); } };
    ws.onmessage = (e) => { if (typeof e.data === 'string') frames.got(e.data); };
    ws.onclose = (e) => {
      clearTimeout(timer);
      if (!done) { done = true; reject(Object.assign(new Error('closed'), { code: e.code })); } else frames.ended(e.code);
    };
    ws.onerror = () => { /* onclose follows */ };
  });
}
