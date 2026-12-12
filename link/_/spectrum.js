// The music visualizer. A page can't measure what it plays without sending the sound through Web Audio (a phone's
// browser then stops it when the screen locks), so it does what the phone app does: the PC works each finished
// track out into 16 bands (40 Hz to 16 kHz), 20 frames a second, one byte per band (app/p2pstream/deck/bands.py),
// and the page plays that along with the track's position. The bands are mirrored from the middle (bass in the
// centre) and smoothed into BARS thin bars that glow, each with a cap that hangs and falls; two soft waves of the
// same shape drift behind them, and the cover breathes with the bass (the stage's --beat, used by app.css).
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

const BARS = 72;                      // across the stage: the 16 bands mirrored (32 points), smoothed

/** `n` values along the mirrored bands, treble - bass - treble, eased between neighbours. */
export function spread(levels, n) {
  const m = levels.length, pts = m * 2, out = new Array(n);
  const at = (k) => levels[k < m ? m - 1 - k : k - m];
  for (let i = 0; i < n; i++) {
    const f = i * (pts - 1) / (n - 1), a = Math.floor(f), b = Math.min(pts - 1, a + 1);
    const k = (1 - Math.cos((f - a) * Math.PI)) / 2;
    out[i] = at(a) + (at(b) - at(a)) * k;
  }
  return out;
}

export class Spectrum {
  /**
   * canvas: where to draw; media: the playing element; fetch(): a promise of the track's bands (a Uint8Array, or
   * null while the PC has none yet); onMissing(): the PC may not know the track is whole yet, list the album again.
   */
  constructor(canvas, media, fetch, onMissing) {
    this.canvas = canvas; this.media = media;
    this.levels = new Array(BAND_COUNT).fill(0);
    this.caps = new Array(BARS).fill(0); this.hang = new Array(BARS).fill(0);
    this.beat = 0; this.clock = 0;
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
    if (this.canvas.parentElement) this.canvas.parentElement.style.removeProperty('--beat');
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
    const bars = spread(this.levels, BARS);
    for (let i = 0; i < BARS; i++) {                     // a cap rests on its bar's top for a moment, then falls
      if (bars[i] >= this.caps[i]) { this.caps[i] = bars[i]; this.hang[i] = 0.28; } else if ((this.hang[i] -= dt) <= 0) {
        this.caps[i] = Math.max(bars[i], this.caps[i] - dt * (0.5 - this.hang[i] * 1.6));
        if (this.caps[i] > 0.004) moved = true;
      } else moved = true;
    }
    const box = this.canvas.clientWidth + 'x' + this.canvas.clientHeight;
    if (!moved && this.still && box === this.size) return;        // silence: nothing to paint
    this.still = !moved; this.size = box;
    this.clock += dt;
    const bass = (this.levels[0] + this.levels[1] + this.levels[2]) / 3;
    this.beat = ease(this.beat, bass, dt);
    if (this.canvas.parentElement) this.canvas.parentElement.style.setProperty('--beat', this.beat.toFixed(3));
    this._paint(bars);
  }

  _paint(bars) {
    const cv = this.canvas, w = cv.clientWidth, hgt = cv.clientHeight;
    if (!w || !hgt) return;
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(hgt * dpr)) { cv.width = Math.round(w * dpr); cv.height = Math.round(hgt * dpr); }
    const c = cv.getContext('2d');
    c.setTransform(dpr, 0, 0, dpr, 0, 0);
    c.globalCompositeOperation = 'source-over'; c.shadowBlur = 0; c.globalAlpha = 1;
    c.clearRect(0, 0, w, hgt);
    const n = bars.length, step = w / n, gap = Math.max(1.5, step * 0.34), bw = step - gap, r = Math.min(bw / 2, 4), top = hgt * 0.92;
    // across: warm where the bass is (the middle), cool at the edges
    const hue = c.createLinearGradient(0, 0, w, 0);
    hue.addColorStop(0, '#7FE3F2'); hue.addColorStop(0.28, '#9B8CF2'); hue.addColorStop(0.5, '#F5A0C8'); hue.addColorStop(0.72, '#9B8CF2'); hue.addColorStop(1, '#7FE3F2');

    // two soft waves of the same shape, drifting, behind the bars
    c.globalCompositeOperation = 'lighter';
    const wave = (gain, drift, alpha) => {
      c.beginPath(); c.moveTo(0, hgt);
      for (let i = 0; i < n; i++) {
        const sway = 1 + 0.1 * Math.sin(this.clock * drift + i * 0.42);
        c.lineTo(i * step + step / 2, hgt - Math.min(hgt, bars[i] * top * gain * sway));
      }
      c.lineTo(w, hgt); c.closePath();
      c.globalAlpha = alpha; c.fillStyle = hue; c.fill();
    };
    wave(1.22, 1.7, 0.14); wave(0.78, -2.3, 0.16);

    // the bars: one path, so the glow is one pass
    c.globalAlpha = 0.95; c.fillStyle = hue;
    c.shadowColor = 'rgba(170,150,255,.75)'; c.shadowBlur = 14;
    c.beginPath();
    for (let i = 0; i < n; i++) {
      const bh = Math.max(2, bars[i] * top), x = i * step + gap / 2, y = hgt - bh;
      c.moveTo(x, hgt); c.lineTo(x, y + r);
      c.arcTo(x, y, x + r, y, r); c.arcTo(x + bw, y, x + bw, y + r, r);
      c.lineTo(x + bw, hgt); c.closePath();
    }
    c.fill();
    c.shadowBlur = 0;

    // the caps
    c.globalAlpha = 0.9; c.fillStyle = '#fff';
    c.beginPath();
    for (let i = 0; i < n; i++) {
      if (this.caps[i] < 0.01) continue;
      c.rect(i * step + gap / 2, hgt - this.caps[i] * top - 4, bw, 2);
    }
    c.fill();

    // everything sinks into the bottom edge instead of ending on a hard line
    c.globalCompositeOperation = 'destination-in'; c.globalAlpha = 1;
    const fade = c.createLinearGradient(0, 0, 0, hgt);
    fade.addColorStop(0, 'rgba(0,0,0,1)'); fade.addColorStop(0.55, 'rgba(0,0,0,.92)'); fade.addColorStop(1, 'rgba(0,0,0,.18)');
    c.fillStyle = fade; c.fillRect(0, 0, w, hgt);
    c.globalCompositeOperation = 'source-over';
  }
}
