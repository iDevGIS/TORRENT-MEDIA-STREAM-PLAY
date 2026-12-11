// tmsp/1 as a Link member's browser speaks it (the PC's side: app/p2pstream/deck/crypto.py and deck/links.py; the
// phone's: mobile/lib/core/tmsp_crypto.dart). Change one, change all three: link/test/crypto.test.mjs holds the
// vectors. Never log a token, an invite, a key or an inner frame.
import { b64d, b64e, concat, sameBytes, text, utf8 } from './bytes.js';
import { open, seal } from './chacha.js';

export const PROTOCOL = 'tmsp/1';
export const MAX_INNER_BYTES = 11 * 1024;
export const MAX_FRAME_BYTES = 16 * 1024;
export const NONCE_BYTES = 16;
export const KEY_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const KEY_LEN = 8;
const KEY_ROUNDS = 200000;
const SALT = 'tmsp-link/1:';

async function hmac(key, ...parts) {
  const k = await crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', k, concat(...parts)));
}

function token32(token) {
  const t = b64d(token);
  if (t.length !== 32) throw new Error('token must be 32 bytes');
  return t;
}

export const authMac = async (token, nonce, cnonce) => b64e(await hmac(token32(token), utf8('auth'), b64d(nonce), b64d(cnonce)));
export const serverMac = async (token, nonce, cnonce) => b64e(await hmac(token32(token), utf8('srv'), b64d(nonce), b64d(cnonce)));
export const sessionKey = (token, nonce, cnonce) => hmac(token32(token), utf8('session'), b64d(nonce), b64d(cnonce));

/** tokenx <-> token (XOR with a pad only the invite's holder can make). */
export async function maskToken(token, k, nonce, cnonce) {
  const x = token32(token);
  const pad = await hmac(k, utf8('pair'), b64d(nonce), b64d(cnonce));
  return b64e(x.map((v, i) => v ^ pad[i]));
}

export function macEquals(a, b) {
  try { return sameBytes(b64d(a), b64d(b)); } catch { return false; }
}

export async function hkdf(ikm, salt, info, n = 32) {
  const prk = await hmac(salt, ikm);
  let out = new Uint8Array(0), t = new Uint8Array(0);
  for (let i = 1; out.length < n; i++) {
    t = await hmac(prk, t, info, Uint8Array.of(i));
    out = concat(out, t);
  }
  return out.subarray(0, n);
}

/** An invite key as typed ("k7qm 3xpa") -> "K7QM3XPA", or "" when it can't be one. */
export function cleanKey(typed) {
  const k = String(typed || '').toUpperCase().replace(/[\s-]/g, '');
  return k.length === KEY_LEN && [...k].every((c) => KEY_ALPHABET.includes(c)) ? k : '';
}

/** {id: what the browser sends, k: what unmasks the token} of an invite link's secret or an invite key. */
export async function inviteKeys(kind, secret, rid) {
  const salt = utf8(SALT + rid);
  let ikm;
  if (kind === 'key') {
    const key = cleanKey(secret);
    if (!key) throw new Error('not an invite key');
    const base = await crypto.subtle.importKey('raw', utf8(key), 'PBKDF2', false, ['deriveBits']);
    ikm = new Uint8Array(await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations: KEY_ROUNDS }, base, 256));
  } else {
    ikm = b64d(secret);
    if (ikm.length !== 16) throw new Error('not an invite link');
  }
  return { id: b64e(await hkdf(ikm, salt, utf8('id'), 12)), k: await hkdf(ikm, salt, utf8('k'), 16) };
}

function nonceOf(q) {
  const n = new Uint8Array(12);
  new DataView(n.buffer).setBigUint64(4, BigInt(q), false);
  return n;
}

export function sealFrame(key, dir, q, inner, label = PROTOCOL) {
  const pt = utf8(inner);
  if (pt.length > MAX_INNER_BYTES) throw new Error('inner frame too big');
  return b64e(seal(key, nonceOf(q), pt, utf8(label + dir + q)));
}

export function openFrame(key, dir, q, x, label = PROTOCOL) {
  const pt = open(key, nonceOf(q), b64d(x), utf8(label + dir + q));
  if (pt === null) throw new Error('aead');
  return text(pt);
}

/** One connection's sealed channel, the browser's end: seals as C, opens S. A frame that fails ends it. */
export class Channel {
  static async make(k, label = PROTOCOL) {
    const s = utf8(label);
    return new Channel(await hkdf(k, s, utf8('c2s')), await hkdf(k, s, utf8('s2c')), label);
  }

  constructor(kout, kin, label) {
    this.kout = kout; this.kin = kin; this.label = label;
    this.tx = 0; this.rx = 0; this.broken = false;
  }

  seal(inner) {
    if (this.broken) throw new Error('closed');
    const q = this.tx;
    const x = sealFrame(this.kout, 'C', q, inner, this.label);
    this.tx++;
    return JSON.stringify({ t: 's', q, x });
  }

  open(outer) {
    if (this.broken) throw new Error('closed');
    try {
      if (!outer || outer.t !== 's' || !Number.isInteger(outer.q) || typeof outer.x !== 'string') throw new Error('malformed');
      if (outer.q !== this.rx) throw new Error('sequence');
      const inner = openFrame(this.kin, 'S', outer.q, outer.x, this.label);
      this.rx++;
      return inner;
    } catch (e) {
      this.broken = true;
      throw e;
    }
  }
}
