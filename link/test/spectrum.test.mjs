import assert from 'node:assert/strict';
import { test } from 'node:test';

import { BAND_COUNT, BAND_FPS, bandsAt, ease } from '../_/spectrum.js';

test("a track's bands are read at its position, between the two nearest frames", () => {
  const data = new Uint8Array(BAND_COUNT * 3);
  data.fill(0, 0, BAND_COUNT); data.fill(255, BAND_COUNT, BAND_COUNT * 2); data.fill(51, BAND_COUNT * 2);
  const frame = 1000 / BAND_FPS;
  assert.deepEqual(bandsAt(data, 0), new Array(BAND_COUNT).fill(0));
  assert.ok(Math.abs(bandsAt(data, frame / 2)[3] - 0.5) < 1e-9);
  assert.equal(bandsAt(data, frame)[15], 1);
  assert.ok(Math.abs(bandsAt(data, frame * 2.5)[0] - 0.2) < 1e-9);       // the last frame holds
  assert.equal(bandsAt(data, frame * 3), null);                          // past the end
  assert.equal(bandsAt(data, -5), null);
  assert.equal(bandsAt(new Uint8Array(0), 0), null);
});

test('bars rise fast and fall slowly, and never pass their target', () => {
  const up = ease(0, 1, 1 / 60), down = 1 - ease(1, 0, 1 / 60);
  assert.ok(up > down * 3 && up < 1);
  assert.equal(ease(0.4, 0.4, 0.5), 0.4);
  assert.ok(ease(0, 1, 10) <= 1 && ease(1, 0, 10) >= 0);
});
