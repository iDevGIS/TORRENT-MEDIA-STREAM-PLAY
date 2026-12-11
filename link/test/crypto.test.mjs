// node --test link/test   (Node 20+: Web Crypto, fetch and WebSocket are built in)
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import { b64d, b64e, utf8 } from '../_/core/bytes.js';
import { open, poly1305, seal } from '../_/core/chacha.js';
import * as tmsp from '../_/core/tmsp.js';

const data = (name) => JSON.parse(readFileSync(new URL('./data/' + name, import.meta.url), 'utf8'));
const hex = (s) => Uint8Array.from(s.replace(/\s/g, '').match(/../g).map((h) => parseInt(h, 16)));

test('ChaCha20-Poly1305 is RFC 8439 (2.8.2)', () => {
  const key = hex('808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f');
  const nonce = hex('070000004041424344454647');
  const aad = hex('50515253c0c1c2c3c4c5c6c7');
  const plain = utf8("Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.");
  const out = seal(key, nonce, plain, aad);
  assert.equal(b64e(out.subarray(out.length - 16)), b64e(hex('1ae10b594f09e26a7e902ecbd0600691')));
  assert.equal(b64e(out.subarray(0, 16)), b64e(hex('d31a8d34648e60db7b86afbc53ef7ec2')));
  assert.deepEqual(open(key, nonce, out, aad), plain);
  out[3] ^= 1;
  assert.equal(open(key, nonce, out, aad), null);
});

test('Poly1305 is RFC 8439 (2.5.2)', () => {
  const key = hex('85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b');
  assert.equal(b64e(poly1305(key, utf8('Cryptographic Forum Research Group'))), b64e(hex('a8061dc1305136c6c22b8baf0c0127a9')));
});

test('the handshake and frames match wrapdesk/1', async () => {
  const v = data('wrapdesk1.json'), i = v.inputs;
  assert.equal(await tmsp.authMac(i.token, i.nonce, i.cnonce), v.handshake.auth_mac);
  assert.equal(await tmsp.serverMac(i.token, i.nonce, i.cnonce), v.handshake.smac);
  assert.equal(await tmsp.maskToken(i.token, b64d(i.k), i.nonce, i.cnonce), v.handshake.tokenx);
  assert.equal(await tmsp.maskToken(v.handshake.tokenx, b64d(i.k), i.nonce, i.cnonce), i.token);
  const K = await tmsp.sessionKey(i.token, i.nonce, i.cnonce);
  assert.equal(b64e(K), v.session.K);
  const c2s = await tmsp.hkdf(K, utf8(v.protocol), utf8('c2s')), s2c = await tmsp.hkdf(K, utf8(v.protocol), utf8('s2c'));
  assert.equal(b64e(c2s), v.session.key_c2s);
  assert.equal(b64e(s2c), v.session.key_s2c);
  for (const f of v.frames) {
    const key = f.dir === 'C' ? c2s : s2c;
    assert.equal(tmsp.sealFrame(key, f.dir, f.q, f.inner, v.protocol), f.x);
    assert.equal(tmsp.openFrame(key, f.dir, f.q, f.x, v.protocol), f.inner);
  }
});

test('frames match tmsp/1 (the PC and the phone)', async () => {
  const v = data('tmsp1.json'), i = v.inputs;
  const K = await tmsp.sessionKey(i.token, i.nonce, i.cnonce);
  const c2s = await tmsp.hkdf(K, utf8('tmsp/1'), utf8('c2s')), s2c = await tmsp.hkdf(K, utf8('tmsp/1'), utf8('s2c'));
  assert.equal(b64e(c2s), v.key_c2s);
  assert.equal(b64e(s2c), v.key_s2c);
  assert.ok(v.frames.length > 0);
  for (const f of v.frames) {
    const key = f.dir === 'C' ? c2s : s2c;
    assert.equal(tmsp.sealFrame(key, f.dir, f.q, f.inner), f.x);
    assert.equal(tmsp.openFrame(key, f.dir, f.q, f.x), f.inner);
  }
});

test('a channel counts its frames and breaks on a bad one', async () => {
  const k = new Uint8Array(32).fill(7);
  const mine = await tmsp.Channel.make(k);
  const pc = new tmsp.Channel(mine.kin, mine.kout, 'tmsp/1');      // the other end, with our letters swapped
  const first = JSON.parse(mine.seal('{"t":"ping"}'));
  assert.equal(first.q, 0);
  assert.equal(JSON.parse(mine.seal('{"t":"ping"}')).q, 1);
  assert.equal(tmsp.openFrame(mine.kout, 'C', 0, first.x), '{"t":"ping"}');
  const s0 = { t: 's', q: 0, x: tmsp.sealFrame(mine.kin, 'S', 0, '{"t":"pong"}') };
  assert.equal(mine.open(s0), '{"t":"pong"}');
  assert.throws(() => mine.open(s0));                              // the same frame again: out of order
  assert.throws(() => mine.seal('x'));                             // and the channel is done
  assert.ok(pc);
});

test('invites give the id and key the PC works out', async () => {
  const v = data('link1.json');
  for (const c of v.cases) {
    const got = await tmsp.inviteKeys(c.kind, c.secret, v.rid);
    assert.equal(got.id, c.id);
    assert.equal(b64e(got.k), c.k);
  }
  assert.equal(tmsp.cleanKey('k7qm-3xpa'), 'K7QM3XPA');
  assert.equal(tmsp.cleanKey('K7QM-3XP'), '');
  assert.equal(tmsp.cleanKey('K7QM-3XP0'), '');                    // no 0, O, 1 or I in a key
  await assert.rejects(tmsp.inviteKeys('link', 'short', v.rid));
});
