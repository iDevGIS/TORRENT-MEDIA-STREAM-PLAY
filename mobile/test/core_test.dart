// tmsp/1 on the phone: the same bytes as Desktop Deck's wrapdesk/1 vectors (label swapped), the same frames as the
// PC's Python side (test/data/tmsp1.json, made by app/p2pstream/deck/crypto.py), pairing and auth against a fake PC.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/core/link.dart';
import 'package:tmspdeck/core/pair_uri.dart';
import 'package:tmspdeck/core/session.dart';
import 'package:tmspdeck/core/tmsp_crypto.dart';

Map<String, dynamic> _json(String name) => jsonDecode(File('test/data/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('wrapdesk/1 vectors', () {
    final v = _json('wrapdesk1.json');
    final i = v['inputs'] as Map<String, dynamic>;
    final hs = v['handshake'] as Map<String, dynamic>;
    final ses = v['session'] as Map<String, dynamic>;
    final t = i['token'] as String, n = i['nonce'] as String, c = i['cnonce'] as String;
    expect(computeAuthMac(t, n, c), hs['auth_mac']);
    expect(computeServerMac(t, n, c), hs['smac']);
    expect(unmaskToken(t, b64urlDecode(i['k'] as String), n, c), hs['tokenx']);
    expect(unmaskToken(t, kManualPairKey, n, c), hs['tokenx_manual']);
    final k = deriveSessionKey(t, n, c);
    expect(b64urlEncode(k), ses['K']);
    final (c2s, s2c) = frameKeys(k, label: 'wrapdesk/1');
    expect(b64urlEncode(c2s), ses['key_c2s']);
    expect(b64urlEncode(s2c), ses['key_s2c']);
    for (final f in (v['frames'] as List).cast<Map<String, dynamic>>()) {
      final d = f['dir'] == 'C' ? SealDir.client : SealDir.server;
      final key = d == SealDir.client ? c2s : s2c;
      expect(sealFrame(key, d, f['q'] as int, f['inner'] as String, label: 'wrapdesk/1'), f['x']);
    }
  });

  test('tmsp/1 frames match the PC', () {
    final v = _json('tmsp1.json');
    final i = v['inputs'] as Map<String, dynamic>;
    final k = deriveSessionKey(i['token'] as String, i['nonce'] as String, i['cnonce'] as String);
    final (c2s, s2c) = frameKeys(k);
    expect(b64urlEncode(c2s), v['key_c2s']);
    expect(b64urlEncode(s2c), v['key_s2c']);
    for (final f in (v['frames'] as List).cast<Map<String, dynamic>>()) {
      final d = f['dir'] == 'C' ? SealDir.client : SealDir.server;
      final key = d == SealDir.client ? c2s : s2c;
      expect(sealFrame(key, d, f['q'] as int, f['inner'] as String), f['x']);
      expect(openFrame(key, d, f['q'] as int, f['x'] as String), f['inner']);
      expect(() => openFrame(key, d, f['q'] as int, f['x'] as String, label: 'wrapdesk/1'), throwsA(isA<SealError>()));
    }
  });

  test('a changed or replayed frame does not open', () {
    final k = randomBytes(32);
    final phone = Channel(k);
    final pc = Channel(k, out: SealDir.server);
    final f = jsonDecode(phone.seal('{"t":"ping"}')) as Map<String, dynamic>;
    expect(pc.open(f), '{"t":"ping"}');
    expect(() => pc.open(f), throwsA(isA<SealError>()));
    final g = jsonDecode(Channel(k).seal('{}')) as Map<String, dynamic>;
    final x = g['x'] as String;
    g['x'] = x.substring(0, x.length - 2) + (x[x.length - 2] == 'A' ? 'B' : 'A') + x[x.length - 1];
    expect(() => Channel(k, out: SealDir.server).open(g), throwsA(isA<SealError>()));
  });

  test('pairing codes', () {
    final p = parsePairUri('tmsp://pair?v=1&h=192.168.1.20%2C10.0.0.5&p=47295&c=123456&n=Living%20room%20PC&s=pc-x&m=home-y&k=AAECAwQFBgcICQoLDA0ODw');
    expect(p.hosts, ['192.168.1.20', '10.0.0.5']);
    expect((p.port, p.code, p.name, p.agentId, p.homeId, p.manual), (47295, '123456', 'Living room PC', 'pc-x', 'home-y', false));
    expect(() => parsePairUri('desktopdeck://pair?v=1&h=1.2.3.4&c=123456&k=AAECAwQFBgcICQoLDA0ODw'), throwsFormatException);
    expect(() => parsePairUri('tmsp://pair?v=2&h=1.2.3.4&c=123456&k=AAECAwQFBgcICQoLDA0ODw'), throwsFormatException);
    expect(() => parsePairUri('tmsp://pair?v=1&h=1.2.3.4&c=12345&k=AAECAwQFBgcICQoLDA0ODw'), throwsFormatException);
    expect(manualPairInfo(hosts: '192.168.1.20', port: '', code: '123 456').manual, isTrue);
  });

  test('pair, then auth with the stored token, against a fake PC', () async {
    // the PC's side, as app/p2pstream/deck/session.py does it
    const token = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
    final k = randomBytes(16);
    Future<void> fakePc(MemoryLink pc, {required bool pairing}) async {
      final nonce = b64urlEncode(randomBytes(16));
      pc.send(jsonEncode({'t': 'hello', 'proto': 'tmsp/1', 'agent': 'pc-1', 'home': 'home-1', 'nonce': nonce, 'version': '1.19.0', 'build': 11900}));
      final frames = StreamIterator(pc.incoming);
      await frames.moveNext();
      final m = jsonDecode(frames.current) as Map<String, dynamic>;
      final cn = m['cnonce'] as String;
      if (pairing) {
        expect(m['t'], 'pair');
        pc.send(jsonEncode({'t': 'paired', 'tokenx': unmaskToken(token, k, nonce, cn), 'smac': computeServerMac(token, nonce, cn)}));
      } else {
        expect(m['t'], 'auth');
        expect(macEquals(m['mac'] as String, computeAuthMac(token, nonce, cn)), isTrue);
        pc.send(jsonEncode({'t': 'authed', 'smac': computeServerMac(token, nonce, cn)}));
      }
      final ch = Channel(deriveSessionKey(token, nonce, cn), out: SealDir.server);
      await frames.moveNext();
      final intro = jsonDecode(ch.open(jsonDecode(frames.current) as Map<String, dynamic>)) as Map<String, dynamic>;
      expect((intro['t'], intro['build']), ('intro', 11900));
      pc.send(ch.seal(jsonEncode({'t': 'state', 'role': 'viewer', 'name': 'Test PC'})));
      await frames.moveNext();
      final cmd = jsonDecode(ch.open(jsonDecode(frames.current) as Map<String, dynamic>)) as Map<String, dynamic>;
      pc.send(ch.seal(jsonEncode({'t': 'ack', 'id': cmd['id'], 'ok': false, 'err': 'not_allowed'})));
    }

    const intro = Intro(name: 'Test phone', kind: 'android', app: '1.19.0', build: 11900, model: 'Pixel 9', os: 'Android 16');
    var (phone, pc) = MemoryLink.pair();
    final info = PairInfo(hosts: ['127.0.0.1'], port: 47295, code: '123456', agentId: 'pc-1', pairKey: k);
    final pcDone = fakePc(pc, pairing: true);
    final s = await TmspSession.pair(phone, info: info, deviceId: 'phone-1', intro: intro);
    expect((s.token, s.role, s.homeId), (token, 'viewer', 'home-1'));
    final r = await s.cmd('pauseAll', {'paused': true});
    expect((r.ok, r.err), (false, 'not_allowed'));
    await pcDone;
    await s.close();

    (phone, pc) = MemoryLink.pair();
    final pcDone2 = fakePc(pc, pairing: false);
    final again = await TmspSession.auth(phone, agentId: 'pc-1', deviceId: 'phone-1', token: token, intro: intro);
    expect(again.state['name'], 'Test PC');
    await again.cmd('library');
    await pcDone2;

    (phone, pc) = MemoryLink.pair();
    pc.send(jsonEncode({'t': 'hello', 'proto': 'tmsp/1', 'agent': 'someone-else', 'nonce': b64urlEncode(randomBytes(16))}));
    expect(TmspSession.auth(phone, agentId: 'pc-1', deviceId: 'phone-1', token: token, intro: intro),
        throwsA(isA<TmspError>().having((e) => e.code, 'code', TmspError.untrusted)));
  });
}
