// ChaCha20-Poly1305 (RFC 8439), the cipher of every tmsp/1 frame. The Web Crypto API has no ChaCha20, so it is
// written here, small and plain: frames are at most 16 KB and a few a second (the video itself rides WebRTC's own
// DTLS, not this). Checked against the RFC's vectors and the project's (link/test/crypto.test.mjs).
// Poly1305 uses BigInt: simple to read and check; it is not constant-time, which matters little for a key that
// lives one connection in the browser's own page.

function rotl(v, n) { return (v << n) | (v >>> (32 - n)); }

function block(key32, counter, nonce32, out) {
  const s = new Uint32Array(16);
  s[0] = 0x61707865; s[1] = 0x3320646e; s[2] = 0x79622d32; s[3] = 0x6b206574;
  s.set(key32, 4);
  s[12] = counter;
  s.set(nonce32, 13);
  const x = new Uint32Array(s);
  const qr = (a, b, c, d) => {
    x[a] += x[b]; x[d] = rotl(x[d] ^ x[a], 16);
    x[c] += x[d]; x[b] = rotl(x[b] ^ x[c], 12);
    x[a] += x[b]; x[d] = rotl(x[d] ^ x[a], 8);
    x[c] += x[d]; x[b] = rotl(x[b] ^ x[c], 7);
  };
  for (let i = 0; i < 10; i++) {
    qr(0, 4, 8, 12); qr(1, 5, 9, 13); qr(2, 6, 10, 14); qr(3, 7, 11, 15);
    qr(0, 5, 10, 15); qr(1, 6, 11, 12); qr(2, 7, 8, 13); qr(3, 4, 9, 14);
  }
  const v = new DataView(out.buffer, out.byteOffset, 64);
  for (let i = 0; i < 16; i++) v.setUint32(i * 4, (x[i] + s[i]) >>> 0, true);
}

function words(bytes) {
  const v = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
  const w = new Uint32Array(bytes.length / 4);
  for (let i = 0; i < w.length; i++) w[i] = v.getUint32(i * 4, true);
  return w;
}

/** XORs `data` with the key stream from block `counter` on. */
export function chacha20(key, nonce, counter, data) {
  const k = words(key), n = words(nonce), out = new Uint8Array(data.length), ks = new Uint8Array(64);
  for (let o = 0; o < data.length; o += 64) {
    block(k, counter++, n, ks);
    const end = Math.min(64, data.length - o);
    for (let i = 0; i < end; i++) out[o + i] = data[o + i] ^ ks[i];
  }
  return out;
}

const P = (1n << 130n) - 5n;

function le(bytes) {
  let v = 0n;
  for (let i = bytes.length - 1; i >= 0; i--) v = (v << 8n) | BigInt(bytes[i]);
  return v;
}

export function poly1305(key, msg) {
  const r = le(key.subarray(0, 16)) & 0x0ffffffc0ffffffc0ffffffc0fffffffn;
  const s = le(key.subarray(16, 32));
  let acc = 0n;
  for (let o = 0; o < msg.length; o += 16) {
    const part = msg.subarray(o, Math.min(o + 16, msg.length));
    acc = ((acc + le(part) + (1n << BigInt(8 * part.length))) * r) % P;
  }
  let t = (acc + s) & ((1n << 128n) - 1n);
  const tag = new Uint8Array(16);
  for (let i = 0; i < 16; i++) { tag[i] = Number(t & 0xffn); t >>= 8n; }
  return tag;
}

function macData(aad, ct) {
  const pad = (n) => (16 - (n % 16)) % 16;
  const m = new Uint8Array(aad.length + pad(aad.length) + ct.length + pad(ct.length) + 16);
  m.set(aad, 0);
  const o = aad.length + pad(aad.length);
  m.set(ct, o);
  const v = new DataView(m.buffer);
  v.setUint32(m.length - 16, aad.length, true);
  v.setUint32(m.length - 8, ct.length, true);
  return m;
}

/** key 32 bytes, nonce 12 bytes -> ciphertext with its 16-byte tag at the end. */
export function seal(key, nonce, plain, aad) {
  const otk = chacha20(key, nonce, 0, new Uint8Array(32));
  const ct = chacha20(key, nonce, 1, plain);
  const out = new Uint8Array(ct.length + 16);
  out.set(ct, 0);
  out.set(poly1305(otk, macData(aad, ct)), ct.length);
  return out;
}

/** The plain bytes, or null when the tag is wrong. */
export function open(key, nonce, sealed, aad) {
  if (sealed.length < 16) return null;
  const ct = sealed.subarray(0, sealed.length - 16), tag = sealed.subarray(sealed.length - 16);
  const otk = chacha20(key, nonce, 0, new Uint8Array(32));
  const want = poly1305(otk, macData(aad, ct));
  let d = 0;
  for (let i = 0; i < 16; i++) d |= want[i] ^ tag[i];
  return d === 0 ? chacha20(key, nonce, 1, ct) : null;
}
