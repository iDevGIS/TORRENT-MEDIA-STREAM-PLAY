import test from 'node:test';
import assert from 'node:assert/strict';
import { cleanSeconds, gainIn, gainOut, longEnough, stage, MAX, SECONDS, LEAD } from '../_/core/fade.js';

test('the two songs add up to the same loudness all the way', () => {
  assert.equal(gainOut(0), 1);
  assert.equal(gainIn(0), 0);
  assert.ok(gainOut(SECONDS) < 1e-9 && gainIn(SECONDS) === 1);
  assert.ok(gainOut(99) < 1e-9 && gainIn(99) === 1 && gainOut(-1) === 1 && gainIn(-1) === 0);
  for (let t = 0; t <= SECONDS; t += 0.25) {
    assert.ok(Math.abs(gainOut(t) ** 2 + gainIn(t) ** 2 - 1) < 1e-9);       // equal power
  }
  assert.ok(Math.abs(gainOut(SECONDS / 2) - Math.SQRT1_2) < 1e-9);          // -3 dB half way
  assert.equal(gainIn(1, 0), 1);
});

test('when the next song is read and when the fade begins', () => {
  assert.equal(stage(0, 200), '');
  assert.equal(stage(200 - SECONDS - LEAD - 1, 200), '');
  assert.equal(stage(200 - SECONDS - LEAD, 200), 'prepare');
  assert.equal(stage(200 - SECONDS - 0.1, 200), 'prepare');
  assert.equal(stage(200 - SECONDS, 200), 'go');
  assert.equal(stage(197, 200), 'go');
  assert.equal(stage(199, 200), '');                    // too late: it just ends
  assert.equal(stage(5, 10), '');                       // a short one is not faded
  assert.equal(stage(10, NaN), '');
  assert.equal(stage(10, Infinity), '');
});

test('the length is a setting: 0 to 15 seconds, and it was on / off once', () => {
  assert.equal(cleanSeconds(undefined), SECONDS);
  assert.equal(cleanSeconds(true), SECONDS);
  assert.equal(cleanSeconds(false), 0);
  assert.equal(cleanSeconds(0), 0);
  assert.equal(cleanSeconds(8), 8);
  assert.equal(cleanSeconds(99), MAX);
  assert.equal(cleanSeconds(-3), 0);
  assert.equal(cleanSeconds('x'), SECONDS);
  assert.equal(MAX, 15);
});

test('a longer fade begins sooner, reads the next song sooner and needs a longer song', () => {
  assert.equal(stage(200 - 15 - LEAD, 200, 15), 'prepare');
  assert.equal(stage(200 - 15 - LEAD - 1, 200, 15), '');
  assert.equal(stage(200 - 15, 200, 15), 'go');
  assert.equal(stage(200 - 8.1, 200, 8), 'prepare');
  assert.equal(stage(200 - 8, 200, 8), 'go');
  assert.equal(stage(100, 200, 0), '');                 // off
  assert.ok(longEnough(12, 5) && !longEnough(11.9, 5));
  assert.ok(longEnough(32, 15) && !longEnough(31, 15));
  assert.equal(stage(20, 30, 15), '');                  // 30 s is too short for 15 s in and 15 s out
  assert.ok(Math.abs(gainOut(4, 8) - Math.SQRT1_2) < 1e-9);
});
