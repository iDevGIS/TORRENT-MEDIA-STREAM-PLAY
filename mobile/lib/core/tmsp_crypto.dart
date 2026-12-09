// Crypto of protocol tmsp/1, the phone's side. Adapted from Desktop Deck's desk_core (deck_crypto.dart and
// desk_seal.dart, wrapdesk/1 = its ADR-0002, 2026-12): the same formulas with the label "tmsp/1", so a Desktop Deck
// phone and a TMSP phone never open each other's frames. The PC side is app/p2pstream/deck/crypto.py; both are
// checked against wrapdesk/1's published vectors (test/core_test.dart, app/tests/test_deck.py).
//
//   mac     = HMAC(token, "auth"    ‖ nonce ‖ cnonce)        phone proves it has the token
//   smac    = HMAC(token, "srv"     ‖ nonce ‖ cnonce)        PC proves it has the token
//   K       = HMAC(token, "session" ‖ nonce ‖ cnonce)        never sent
//   tokenx  = token XOR HMAC(k, "pair" ‖ nonce ‖ cnonce)     k = 16 B from the QR, 16 zero bytes for a typed code
//   key_c2s = HKDF-SHA256(K, salt=label, info="c2s")         phone → PC
//   key_s2c = HKDF-SHA256(K, salt=label, info="s2c")         PC → phone
//   frame   = {"t":"s","q":<int>,"x":b64(ChaCha20-Poly1305(key, 0000‖u64be(q), utf8(inner), label‖d‖ascii(q)))}
//
// Never log a token, k, the code, a MAC, K, frame keys or an inner frame.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart' show Mac, SecretBox, SecretBoxAuthenticationError, SecretKeyData;
import 'package:cryptography/dart.dart';

const String kProtocol = 'tmsp/1';
const int kTokenBytes = 32;
const int kNonceBytes = 16;
const int kMaxInnerBytes = 11 * 1024;
const int kMaxFrameBytes = 16 * 1024;
const int _tagBytes = 16;

String b64urlEncode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List b64urlDecode(String s) {
  var t = s.trim().replaceAll('=', '');
  final rem = t.length % 4;
  if (rem == 1) throw const FormatException('bad base64url length');
  if (rem != 0) t = t + '=' * (4 - rem);
  return base64Url.decode(t);
}

final Random _rnd = Random.secure();

Uint8List randomBytes(int n) => Uint8List.fromList(List<int>.generate(n, (_) => _rnd.nextInt(256)));

/// A typed 6-digit code (no QR) masks the token with 16 zero bytes; LAN only.
final Uint8List kManualPairKey = Uint8List(kNonceBytes);

Uint8List _hmac(List<int> key, List<List<int>> parts) {
  final b = BytesBuilder(copy: false);
  for (final p in parts) {
    b.add(p);
  }
  return Uint8List.fromList(c.Hmac(c.sha256, key).convert(b.takeBytes()).bytes);
}

Uint8List _token(String t) {
  final b = b64urlDecode(t);
  if (b.length != kTokenBytes) throw const FormatException('token must be 32 bytes');
  return b;
}

Uint8List _n(String s) {
  final b = b64urlDecode(s);
  if (b.isEmpty) throw const FormatException('empty nonce');
  return b;
}

List<int> _a(String s) => ascii.encode(s);

String computeAuthMac(String token, String nonce, String cnonce) =>
    b64urlEncode(_hmac(_token(token), [_a('auth'), _n(nonce), _n(cnonce)]));

String computeServerMac(String token, String nonce, String cnonce) =>
    b64urlEncode(_hmac(_token(token), [_a('srv'), _n(nonce), _n(cnonce)]));

Uint8List deriveSessionKey(String token, String nonce, String cnonce) =>
    _hmac(_token(token), [_a('session'), _n(nonce), _n(cnonce)]);

/// tokenx → token (and back: XOR).
String unmaskToken(String tokenx, List<int> k, String nonce, String cnonce) {
  final x = b64urlDecode(tokenx);
  if (x.length != kTokenBytes) throw const FormatException('tokenx must be 32 bytes');
  final pad = _hmac(k, [_a('pair'), _n(nonce), _n(cnonce)]);
  return b64urlEncode(List<int>.generate(kTokenBytes, (i) => x[i] ^ pad[i]));
}

bool macEquals(String a, String b) {
  final List<int> x, y;
  try {
    x = b64urlDecode(a);
    y = b64urlDecode(b);
  } on FormatException {
    return false;
  }
  if (x.length != y.length || x.isEmpty) return false;
  var d = 0;
  for (var i = 0; i < x.length; i++) {
    d |= x[i] ^ y[i];
  }
  return d == 0;
}

Uint8List hkdfSha256(List<int> ikm, List<int> salt, List<int> info, int length) {
  final prk = c.Hmac(c.sha256, salt).convert(ikm).bytes;
  final out = BytesBuilder(copy: false);
  var t = <int>[];
  for (var i = 1; out.length < length; i++) {
    t = c.Hmac(c.sha256, prk).convert([...t, ...info, i]).bytes;
    out.add(t);
  }
  return Uint8List.sublistView(out.takeBytes(), 0, length);
}

enum SealDir {
  client(0x43), // phone → PC ('C')
  server(0x53); // PC → phone ('S')

  const SealDir(this.byte);
  final int byte;
}

class SealError implements Exception {
  const SealError(this.reason);
  final String reason;
  @override
  String toString() => 'SealError($reason)';
}

/// (key_c2s, key_s2c) from the session key.
(Uint8List, Uint8List) frameKeys(List<int> k, {String label = kProtocol}) => (
  hkdfSha256(k, ascii.encode(label), ascii.encode('c2s'), 32),
  hkdfSha256(k, ascii.encode(label), ascii.encode('s2c'), 32),
);

Uint8List _nonce(int q) {
  final n = Uint8List(12);
  ByteData.sublistView(n).setUint64(4, q, Endian.big);
  return n;
}

Uint8List _aad(String label, SealDir d, int q) => Uint8List.fromList([...ascii.encode(label), d.byte, ...ascii.encode('$q')]);

// Pure-Dart ChaCha20-Poly1305 (package:cryptography). Desktop Deck found pointycastle's opened tampered frames
// without an error: never swap the AEAD without the tamper test passing.
const _aead = DartChacha20.poly1305Aead();

String sealFrame(List<int> key, SealDir d, int q, String inner, {String label = kProtocol}) {
  final pt = utf8.encode(inner);
  if (pt.length > kMaxInnerBytes) throw ArgumentError('inner frame too big');
  final box = _aead.encryptSync(pt, secretKey: SecretKeyData(key), nonce: _nonce(q), aad: _aad(label, d, q));
  return b64urlEncode([...box.cipherText, ...box.mac.bytes]);
}

String openFrame(List<int> key, SealDir d, int q, String x, {String label = kProtocol}) {
  final Uint8List ct;
  try {
    ct = b64urlDecode(x);
  } on FormatException {
    throw const SealError('malformed');
  }
  if (ct.length < _tagBytes) throw const SealError('malformed');
  final n = ct.length - _tagBytes;
  try {
    final box = SecretBox(ct.sublist(0, n), nonce: _nonce(q), mac: Mac(ct.sublist(n)));
    return utf8.decode(_aead.decryptSync(box, secretKey: SecretKeyData(key), aad: _aad(label, d, q)));
  } on SecretBoxAuthenticationError {
    throw const SealError('aead');
  } on FormatException {
    throw const SealError('utf8');
  }
}

/// One connection's sealed channel, the phone's side by default.
class Channel {
  Channel(List<int> sessionKey, {this.out = SealDir.client, this.label = kProtocol}) {
    final (c2s, s2c) = frameKeys(sessionKey, label: label);
    _kOut = out == SealDir.client ? c2s : s2c;
    _kIn = out == SealDir.client ? s2c : c2s;
  }

  final SealDir out;
  final String label;
  late final Uint8List _kOut;
  late final Uint8List _kIn;
  SealDir get inDir => out == SealDir.client ? SealDir.server : SealDir.client;
  int _tx = 0;
  int _rx = 0;
  bool _broken = false;

  String seal(String inner) {
    if (_broken) throw const SealError('closed');
    final q = _tx;
    final x = sealFrame(_kOut, out, q, inner, label: label);
    _tx++;
    return jsonEncode({'t': 's', 'q': q, 'x': x});
  }

  String open(Map<String, dynamic> outer) {
    if (_broken) throw const SealError('closed');
    try {
      final q = outer['q'];
      final x = outer['x'];
      if (outer['t'] != 's' || q is! int || x is! String) throw const SealError('malformed');
      if (q != _rx) throw const SealError('sequence');
      final inner = openFrame(_kIn, inDir, q, x, label: label);
      _rx++;
      return inner;
    } on SealError {
      _broken = true;
      rethrow;
    }
  }
}
