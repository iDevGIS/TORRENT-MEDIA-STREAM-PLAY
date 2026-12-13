import test from 'node:test';
import assert from 'node:assert/strict';
import { gainIn, gainOut, stage, SECONDS, LEAD } from '../_/core/fade.js';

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
