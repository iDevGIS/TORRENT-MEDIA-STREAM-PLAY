// Small pictures along a video, for the strip over the seek bar and the picture that follows the pointer.
//
// The PC cuts them (app/p2pstream/deck/strip.py, served next to the covers): one sheet of twenty across the whole
// video, asked for once when the video opens, and finer sheets (twenty-five pictures a sheet, a few seconds apart)
// asked for only around where a finger drags or a mouse points. The page says which moments, the PC only cuts.
// Sheets are decoded and kept in memory only, a few at most. The same shape as the phone's deck/film_strip.dart.

/** Pictures in one row of a sheet, and the most a sheet may hold (strip.py COLS, MAX). */
export const COLS = 5, MAX = 25;
/** Pictures in the sheet over the whole video; fine sheets kept decoded. */
export const WIDE = 20, KEEP = 6;
const TAIL = 500;   // a picture is never asked for this close to the end (there may be none)

/** How far apart (ms) the fine pictures are for a video `seconds` long: never more than a few hundred in all. */
export function stepFor(seconds) {
  for (const s of [1, 2, 5, 10, 15, 30, 60, 120]) if (seconds / s <= 400) return s * 1000;
  return 240000;
}

/** How many pictures `step` ms apart a video `total` ms long has: one in the middle of every step that is inside it. */
export function countFor(total, step) {
  const room = total - TAIL - Math.floor(step / 2);
  return room < 0 ? 1 : Math.floor(room / step) + 1;
}

/** Where picture i of n is in a sheet width x height: {x, y, w, h}. */
export function rectOf(i, n, width, height) {
  const cols = Math.min(n, COLS), rows = Math.ceil(n / COLS);
  const w = width / cols, h = height / rows;
  return { x: (i % cols) * w, y: Math.floor(i / cols) * h, w, h };
}

const clamp = (v, a, b) => Math.max(a, Math.min(b, v));

export class FilmStrip {
  /**
   * total: the video's length in ms. fetch(at, step, n) resolves a sheet's bytes or throws; decode(bytes) resolves
   * something with width, height and close?() (an ImageBitmap). onChange is called when there is more to draw.
   */
  constructor(total, fetch, decode, onChange = () => {}) {
    this.total = Math.floor(total);
    this.fetch = fetch; this.decode = decode; this.onChange = onChange;
    this.step = stepFor(this.total / 1000);
    this.count = countFor(this.total, this.step);
    this.wideCount = clamp(Math.floor(this.total / 1000), 1, WIDE);
    this.dead = false;          // the PC has no pictures of this video: nothing more is asked
    this._wide = null; this._sheets = new Map(); this._bad = new Set();
    this._want = null; this._busy = false; this._gone = false;
    this._loadWide();
  }

  get ready() { return !this._gone && !!this._wide; }

  /** How wide a picture is for its height. */
  get aspect() {
    const w = this._wide;
    if (!w) return 16 / 9;
    const r = rectOf(0, this.wideCount, w.width, w.height);
    return r.h > 0 ? r.w / r.h : 16 / 9;
  }

  async _loadWide() {
    const every = Math.floor(this.total / this.wideCount);
    try {
      const img = await this.decode(await this.fetch(Math.floor(every / 2), this.wideCount > 1 ? every : 0, this.wideCount));
      if (this._gone) { if (img.close) img.close(); return; }
      this._wide = img;
      this.onChange();
    } catch { this.dead = true; }
  }

  /** The picture of the whole-video sheet nearest f (0..1): {image, x, y, w, h} or null. */
  wide(f) {
    const w = this._wide;
    if (this._gone || !w) return null;
    const i = clamp(Math.floor(f * this.wideCount), 0, this.wideCount - 1);
    return { image: w, ...rectOf(i, this.wideCount, w.width, w.height) };
  }

  /** The picture nearest `ms`: a fine one when its sheet is here, else the wide one while the fine sheet is asked for. */
  near(ms) {
    if (this._gone) return null;
    ms = clamp(Math.floor(ms), 0, this.total);
    const i = clamp(Math.floor(ms / this.step), 0, this.count - 1), sheet = Math.floor(i / MAX);
    const have = this._sheets.get(sheet);
    if (have) {
      this._sheets.delete(sheet); this._sheets.set(sheet, have);   // used last
      return { image: have, ...rectOf(i - sheet * MAX, this._inSheet(sheet), have.width, have.height) };
    }
    if (!this.dead && !this._bad.has(sheet)) {
      this._want = sheet;
      if (!this._busy) this._pump();
    }
    return this.wide(this.total <= 0 ? 0 : ms / this.total);
  }

  _inSheet(sheet) { return Math.min(MAX, this.count - sheet * MAX); }

  /** One sheet at a time; the one asked for last goes first. */
  async _pump() {
    this._busy = true;
    while (!this._gone && this._want !== null) {
      const sheet = this._want;
      this._want = null;
      if (this._sheets.has(sheet)) continue;
      try {
        const img = await this.decode(await this.fetch(sheet * MAX * this.step + Math.floor(this.step / 2), this.step, this._inSheet(sheet)));
        if (this._gone) { if (img.close) img.close(); break; }
        this._sheets.set(sheet, img);
        while (this._sheets.size > KEEP) {
          const old = this._sheets.keys().next().value, o = this._sheets.get(old);
          this._sheets.delete(old);
          if (o.close) o.close();
        }
        this.onChange();
      } catch { this._bad.add(sheet); }
    }
    this._busy = false;
  }

  stop() {
    if (this._gone) return;
    this._gone = true; this._want = null;
    for (const s of [this._wide, ...this._sheets.values()]) if (s && s.close) s.close();
    this._wide = null; this._sheets.clear();
  }
}
