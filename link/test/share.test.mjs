import test from 'node:test';
import assert from 'node:assert/strict';
import { parseTarget, targetHash, parseInvite } from '../_/share.js';
import { spread } from '../_/spectrum.js';

const ID = 'a'.repeat(40), INV = 'AbCdEfGhIjKlMnOpQrSt_-';

test('a share link names a video, a track and a second', () => {
  assert.deepEqual(parseTarget('#/' + ID), { id: ID, track: -1, t: -1 });
  assert.deepEqual(parseTarget('#/' + ID + '/3'), { id: ID, track: 3, t: -1 });
  assert.deepEqual(parseTarget('#/' + ID + '/3/125'), { id: ID, track: 3, t: 125 });
  assert.deepEqual(parseTarget('#/' + ID + '/3/125/'), { id: ID, track: 3, t: 125 });
  assert.deepEqual(parseTarget('#i=' + INV + '/' + ID + '/0/9'), { id: ID, track: 0, t: 9 });
  for (const bad of ['', '#', '#i=' + INV, '#/x', '#/' + ID + '/a', '#/' + ID + '/1/2/3', '#/<script>', '/' + ID])
    assert.equal(parseTarget(bad), null, bad);
});

test('a link made is the link read', () => {
  for (const x of [{ id: ID, track: -1, t: -1 }, { id: ID, track: 4, t: -1 }, { id: ID, track: 4, t: 77 }])
    assert.deepEqual(parseTarget(targetHash(x)), x);
  assert.equal(targetHash({ id: ID, t: 12.9 }), '#/' + ID + '/0/12');
  assert.equal(targetHash({ id: ID, track: 2, t: 0 }), '#/' + ID + '/2');
});

test('an invite is read with or without a video after it', () => {
  assert.equal(parseInvite('#i=' + INV), INV);
  assert.equal(parseInvite('#i=' + INV + '/' + ID), INV);
  assert.equal(parseInvite('#i=' + INV + 'x'), '');
  assert.equal(parseInvite('#/' + ID), '');
});

test('the bars mirror the bands: treble at the edges, bass in the middle', () => {
  const bars = spread(Array.from({ length: 16 }, (_, i) => i / 15), 72);
  assert.equal(bars.length, 72);
  assert.ok(bars[0] > 0.95 && bars[71] > 0.95);
  assert.ok(bars[35] < 0.05 && bars[36] < 0.05);
  for (let i = 0; i < 36; i++) assert.ok(Math.abs(bars[i] - bars[71 - i]) < 1e-9);
});
