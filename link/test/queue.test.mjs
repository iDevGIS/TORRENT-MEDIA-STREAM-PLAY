import assert from 'node:assert/strict';
import { test } from 'node:test';

import { playOrder, startPlace, step, stepPlayable } from '../_/core/queue.js';

test('a list plays as listed from the picked item, or shuffled with it first', () => {
  assert.deepEqual(playOrder(0, 0, false), []);
  assert.deepEqual(playOrder(4, 2, false), [0, 1, 2, 3]);
  assert.equal(startPlace(2, false), 2);
  assert.equal(startPlace(2, true), 0);
  let seed = 7;
  const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  const o = playOrder(6, 4, true, rnd);
  assert.equal(o[0], 4);
  assert.deepEqual([...o].sort(), [0, 1, 2, 3, 4, 5]);
  assert.notDeepEqual(o.slice(1), [0, 1, 2, 3, 5]);
  assert.deepEqual(playOrder(3, 9, true, rnd)[0], 2);          // a start past the end: the last item
});

test('next and previous, the ends of the list, and repeat all', () => {
  const o = [0, 1, 2];
  assert.equal(step([], 0, 1, 'all'), -1);
  assert.equal(step(o, 0, 1, 'off'), 1);
  assert.equal(step(o, 2, 1, 'off'), -1);          // over
  assert.equal(step(o, 2, 1, 'one'), -1);          // repeat one is the caller's; Next still ends the list
  assert.equal(step(o, 2, 1, 'all'), 0);
  assert.equal(step(o, 0, -1, 'off'), 0);          // Previous at the top stays
  assert.equal(step(o, 0, -1, 'all'), 2);
});

test('an item that is gone is stepped over', () => {
  const o = [0, 1, 2, 3], ok = (i) => i !== 1 && i !== 2;
  assert.equal(stepPlayable(o, 0, 1, 'off', ok), 3);
  assert.equal(stepPlayable(o, 3, -1, 'off', ok), 0);
  assert.equal(stepPlayable(o, 3, 1, 'off', ok), -1);
  assert.equal(stepPlayable(o, 3, 1, 'all', ok), 0);
  assert.equal(stepPlayable(o, 0, -1, 'off', ok), -1);       // nothing before the first
  assert.equal(stepPlayable(o, 0, 1, 'all', () => false), -1);
  assert.equal(stepPlayable([0], 0, 1, 'all', () => true), 0);  // a list of one goes round to itself
});
