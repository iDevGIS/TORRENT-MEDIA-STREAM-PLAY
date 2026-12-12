// The music visualizer. A page can't measure what it plays without sending the sound through Web Audio (a phone's
// browser then stops it when the screen locks), so it does what the phone app does: the PC works each finished
// track out into 16 bands (40 Hz to 16 kHz), 20 frames a second, one byte per band (app/p2pstream/deck/bands.py),
// and the page plays that along with the track's position. Same look as the phone (mobile/lib/ui/player_screen.dart
// _SpectrumPainter): the bands mirrored from the middle (bass in the centre), soft bars rising from the bottom.
export const BAND_COUNT = 16;
export const BAND_FPS = 20;
const RETRY = 3000, TRIES = 60;       // the PC works a track out the first time it is asked (~5 s); ~3 min at most

/** The band levels (0..1) at `ms` into a track, between the two nearest frames; null past the end. */
export function bandsAt(data, ms) {
  const frames = Math.floor(data.length / BAND_COUNT);
  const f = ms * BAND_FPS / 1000, i = Math.floor(f);
  if (!(i >= 0) || i >= frames) return null;
  const k = f - i, out = new Array(BAND_COUNT);
  for (let b = 0; b < BAND_COUNT; b++) {
    const a = data[i * BAND_COUNT + b] / 255;
    const c = i + 1 < frames ? data[(i + 1) * BAND_COUNT + b] / 255 : a;
    out[b] = a + (c - a) * k;
  }
  return out;
}

/** One step of a bar towards its target over `dt` seconds: up fast, down slowly. */
export function ease(level, target, dt) {
  const k = 1 - Math.exp(-dt * (target > level ? 26 : 5));
  return level + (target - level) * k;
}

export class Spectrum {
  /**
   * canvas: where to draw; media: the playing element; fetch(): a promise of the track's bands (a Uint8Array, or
   * null while the PC has none yet); onMissing(): the PC may not know the track is whole yet, list the album again.
   */
  constructor(canvas, media, fetch, onMissing) {
    this.canvas = canvas; this.media = media;
    this.levels = new Array(BAND_COUNT).fill(0);
    this.data = null; this.dead = false; this.last = 0; this.still = false; this.size = '';
    this._timer = 0;
    this._get(fetch, onMissing, 0);
    this._frame = requestAnimationFrame((now) => this._step(now));
  }

  async _get(fetch, onMissing, tries) {
    let got = null;
    try { got = await fetch(); } catch (e) { /* the PC is away for a moment: ask again */ }
    if (this.dead) return;
    if (got && got.length >= BAND_COUNT) { this.data = got; return; }
    if (tries >= TRIES) return;
    if (tries % 3 === 2 && onMissing) onMissing();
    this._timer = setTimeout(() => this._get(fetch, onMissing, tries + 1), RETRY);
  }

  stop() {
    this.dead = true;
    clearTimeout(this._timer);
    cancelAnimationFrame(this._frame);
    const c = this.canvas.getContext('2d');
    if (c) c.clearRect(0, 0, this.canvas.width, this.canvas.height);
  }

  _step(now) {
    if (this.dead) return;
    if (!this.canvas.isConnected) return void this.stop();
    this._frame = requestAnimationFrame((n) => this._step(n));
    const dt = Math.min(0.1, (now - (this.last || now)) / 1000);
    this.last = now;
    const m = this.media, playing = !m.paused && !m.ended;
    const got = this.data && playing ? bandsAt(this.data, m.currentTime * 1000) : null;
    let moved = false;
    for (let b = 0; b < BAND_COUNT; b++) {
      const next = ease(this.levels[b], got ? got[b] : 0, dt);
      if (Math.abs(next - this.levels[b]) > 0.0015) moved = true;
      this.levels[b] = next;
    }
    const box = this.canvas.clientWidth + 'x' + this.canvas.clientHeight;
    if (!moved && this.still && box === this.size) return;        // silence: nothing to paint
    this.still = !moved; this.size = box;
    this._paint();
  }

  _paint() {
    const cv = this.canvas, w = cv.clientWidth, hgt = cv.clientHeight;
    if (!w || !hgt) return;
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(hgt * dpr)) { cv.width = Math.round(w * dpr); cv.height = Math.round(hgt * dpr); }
    const c = cv.getContext('2d');
    c.setTransform(dpr, 0, 0, dpr, 0, 0);
    c.clearRect(0, 0, w, hgt);
    const n = BAND_COUNT, bars = n * 2, gap = w < 520 ? 3 : 5;
    const bw = (w - gap * (bars - 1)) / bars, r = Math.min(bw / 2, 6);
    const g = c.createLinearGradient(0, hgt, 0, 0);
    g.addColorStop(0, 'rgba(155,140,242,0)'); g.addColorStop(0.4, 'rgba(155,140,242,.78)'); g.addColorStop(1, 'rgba(160,226,238,.95)');
    c.fillStyle = g;
    c.beginPath();
    for (let k = 0; k < bars; k++) {
      const band = k < n ? n - 1 - k : k - n;                    // bass in the middle, treble at the edges
      const bh = Math.max(2, this.levels[band] * hgt * 0.95), x = k * (bw + gap), y = hgt - bh;
      c.moveTo(x, hgt); c.lineTo(x, y + r);
      c.arcTo(x, y, x + r, y, r); c.arcTo(x + bw, y, x + bw, y + r, r);
      c.lineTo(x + bw, hgt); c.closePath();
    }
    c.fill();
  }
}
