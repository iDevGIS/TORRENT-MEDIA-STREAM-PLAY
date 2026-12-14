// The small pictures along a video (strip.js): which moments are asked of the PC, where a picture is in its
// sheet, and what is kept. The same cases as the phone's test/film_strip_test.dart.
import test from 'node:test';
import assert from 'node:assert/strict';
import { FilmStrip, stepFor, countFor, rectOf } from '../_/strip.js';

const tick = () => new Promise((r) => setTimeout(r, 0));
const sheet = () => ({ width: 800, height: 450 });

test('pictures sit in the middle of each step and never past the end', () => {
  assert.equal(stepFor(60), 1000);
  assert.equal(stepFor(1200), 5000);
  assert.equal(stepFor(9000), 30000);
  assert.equal(countFor(1200000, 5000), 240);
  assert.equal(countFor(12000, 5000), 2);
  assert.equal(countFor(900, 1000), 1);
});

test('a picture is found in its sheet, five to a row', () => {
  assert.deepEqual(rectOf(0, 25, 800, 450), { x: 0, y: 0, w: 160, h: 90 });
  assert.deepEqual(rectOf(7, 25, 800, 450), { x: 320, y: 90, w: 160, h: 90 });
  assert.deepEqual(rectOf(2, 3, 480, 90), { x: 320, y: 0, w: 160, h: 90 });
});

test('one sheet for the whole video at once, fine sheets only where asked', async () => {
  const asked = [];
  let changes = 0;
  const strip = new FilmStrip(20 * 60000, async (at, step, n) => { asked.push(`${at}/${step}/${n}`); return new Uint8Array(0); },
    async () => sheet(), () => changes++);
  assert.equal(strip.ready, false);
  await tick();
  assert.deepEqual(asked, ['30000/60000/20']);
  assert.equal(strip.ready, true);
  assert.equal(changes, 1);
  assert.ok(Math.abs(strip.aspect - 160 / 112.5) < 1e-9);
  assert.equal(strip.wide(0.52).x, 0);            // picture 10 of 20: first in its row

  assert.ok(strip.near(602000));                   // 10:02: the wide picture now, the fine sheet asked for
  await tick();
  assert.equal(asked.at(-1), '502500/5000/25');
  const fine = strip.near(612000);
  assert.deepEqual([fine.x, fine.y, fine.w, fine.h], [320, 360, 160, 90]);   // picture 122: the 23rd of its sheet
  assert.equal(asked.length, 2);                   // nothing asked twice

  strip.near(1199000);                             // the last sheet holds what is left
  await tick();
  assert.equal(asked.at(-1), '1127500/5000/15');

  for (let m = 0; m < 9; m++) { strip.near((m * 2 + 1) * 60000 + 10000); await tick(); }
  const before = asked.length;
  strip.near(1199000);
  await tick();
  assert.equal(asked.length, before + 1);          // the end's sheet had been let go
  strip.stop();
  assert.equal(strip.near(0), null);
});

test('a PC that cannot cut pictures is asked once', async () => {
  let asked = 0;
  const strip = new FilmStrip(180000, async () => { asked++; throw new Error('404'); }, async () => sheet());
  await tick();
  assert.equal(strip.dead, true);
  assert.equal(strip.ready, false);
  assert.equal(strip.near(60000), null);
  await tick();
  assert.equal(asked, 1);
});

test('sheets that are let go are closed', async () => {
  let open = 0;
  const strip = new FilmStrip(20 * 60000, async () => new Uint8Array(0), async () => { open++; return { ...sheet(), close: () => open-- }; });
  await tick();
  for (let m = 0; m < 10; m++) { strip.near(m * 120000 + 1000); await tick(); }
  assert.equal(open, 7);                           // the wide one and six fine ones
  strip.stop();
  assert.equal(open, 0);
});
