// TMSP Deck from outside the home: the pairing link's relay fields, the words both screens show, a pairing the PC's
// owner allows first, and LAN-before-relay. The PC's side: app/tests/test_relay.py.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/core/link.dart';
import 'package:tmspdeck/core/pair_uri.dart';
import 'package:tmspdeck/core/session.dart';
import 'package:tmspdeck/core/tmsp_crypto.dart';
import 'package:tmspdeck/core/words.dart';

Uint8List _bytes(int from) => Uint8List.fromList(List.generate(16, (i) => from + i));

void main() {
  test('the check words match the PC', () {
    // app/tests/test_relay.py test_the_check_words_match_the_phones
    expect(kCheckWords.length, 256);
    expect(kCheckWords.toSet().length, 256);
    expect(checkWords(_bytes(0xa0), 'AAECAwQFBgcICQoLDA0ODw', 'EBESExQVFhcYGRobHB0eHw'), ['clover', 'quartz', 'star']);
  });

  test('a pairing link carries the way in through the relay', () {
    const base = 'tmsp://pair?v=1&h=192.168.1.20&p=47295&c=123456&n=PC&s=pc-x&m=home-y&k=AAECAwQFBgcICQoLDA0ODw';
    final p = parsePairUri('$base&r=uveYYyoGzSF8xEj-QA4GFQ&w=link.desktop-deck.com');
    expect(p.relayUri.toString(), 'wss://link.desktop-deck.com/ws/tmsp/uveYYyoGzSF8xEj-QA4GFQ');
    expect(parsePairUri(base).relayUri, isNull);
    expect(parsePairUri('$base&r=short&w=link.desktop-deck.com').relayUri, isNull); // a bad room is ignored
    expect(relayUriOf('uveYYyoGzSF8xEj-QA4GFQ', 'ws://127.0.0.1:8797').toString(), 'ws://127.0.0.1:8797/ws/tmsp/uveYYyoGzSF8xEj-QA4GFQ');
    expect(relayUriOf('uveYYyoGzSF8xEj-QA4GFQ', 'https://evil.example'), isNull);
  });

  test("a friend's link has no addresses of the house: it pairs through the relay", () {
    const link = 'tmsp://pair?v=1&p=47295&c=123456&n=PC&s=pc-x&m=home-y&k=AAECAwQFBgcICQoLDA0ODw';
    final p = parsePairUri('$link&r=uveYYyoGzSF8xEj-QA4GFQ&w=link.desktop-deck.com');
    expect(p.hosts, isEmpty);
    expect(p.relayUri, isNotNull);
    expect(() => parsePairUri(link), throwsFormatException); // no address and no relay: nowhere to go
  });

  test('through the relay the PC asks its owner first, and both show the same words', () async {
    const token = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
    final k = randomBytes(16);
    final (phone, pc) = MemoryLink.pair();
    final pcWords = Completer<List<String>>();
    Future<void> fakePc() async {
      final nonce = b64urlEncode(randomBytes(16));
      pc.send(jsonEncode({'t': 'hello', 'proto': 'tmsp/1', 'agent': 'pc-1', 'nonce': nonce, 'via': 'relay'}));
      final frames = StreamIterator(pc.incoming);
      await frames.moveNext();
      final m = jsonDecode(frames.current) as Map<String, dynamic>;
      expect((m['t'], m['name'], m['kind']), ('pair', 'Ken phone', 'ios')); // the owner sees who asks
      final cn = m['cnonce'] as String;
      pc.send(jsonEncode({'t': 'asking'}));
      pcWords.complete(checkWords(k, nonce, cn));
      await Future<void>.delayed(const Duration(milliseconds: 50)); // the owner reads, then allows
      pc.send(jsonEncode({'t': 'paired', 'tokenx': unmaskToken(token, k, nonce, cn), 'smac': computeServerMac(token, nonce, cn)}));
      final ch = Channel(deriveSessionKey(token, nonce, cn), out: SealDir.server);
      await frames.moveNext();
      pc.send(ch.seal(jsonEncode({'t': 'state', 'role': 'viewer', 'name': 'Test PC', 'via': 'relay'})));
    }

    const intro = Intro(name: 'Ken phone', kind: 'ios', app: '1.28.0', build: 12800);
    final info = PairInfo(hosts: ['192.168.1.20'], port: 47295, code: '123456', agentId: 'pc-1', pairKey: k);
    List<String>? shown;
    final done = fakePc();
    final s = await TmspSession.pair(phone, info: info, deviceId: 'phone-1', intro: intro, onAsking: (w) => shown = w);
    expect(shown, await pcWords.future);
    expect((s.token, s.via), (token, 'relay'));
    await done;
    await s.close();
  });

  test('a refusal ends the pairing', () async {
    final (phone, pc) = MemoryLink.pair();
    unawaited(() async {
      pc.send(jsonEncode({'t': 'hello', 'proto': 'tmsp/1', 'agent': 'pc-1', 'nonce': b64urlEncode(randomBytes(16))}));
      final frames = StreamIterator(pc.incoming);
      await frames.moveNext();
      pc.send(jsonEncode({'t': 'asking'}));
      pc.send(jsonEncode({'t': 'error', 'code': 'refused'}));
    }());
    const intro = Intro(name: 'p', kind: 'android', app: '1', build: 1);
    final info = PairInfo(hosts: ['1.2.3.4'], port: 47295, code: '123456', pairKey: randomBytes(16));
    expect(TmspSession.pair(phone, info: info, deviceId: 'phone-1', intro: intro),
        throwsA(isA<TmspError>().having((e) => e.code, 'code', 'refused')));
  });

  group('LAN first, then the relay', () {
    final lan = [Uri.parse('ws://192.168.1.20:47295')];
    final relay = Uri.parse('wss://link.desktop-deck.com/ws/tmsp/uveYYyoGzSF8xEj-QA4GFQ');

    test('home: the LAN answers and the relay is never tried', () async {
      var relayTried = false;
      final (link, via) = await openLink(lan, relay, viaLan: (_) async => MemoryLink.pair().$1, viaRelay: (_) async {
        relayTried = true;
        return MemoryLink.pair().$1;
      });
      expect(via, 'lan');
      expect(relayTried, isFalse);
      await link.close();
    });

    test('away: the LAN hangs, the relay joins after the head start and wins', () async {
      final hang = Completer<FrameLink>();
      final (link, via) = await openLink(lan, relay,
          headStart: const Duration(milliseconds: 20), viaLan: (_) => hang.future, viaRelay: (_) async => MemoryLink.pair().$1);
      expect(via, 'relay');
      await link.close();
    });

    test('a LAN that fails at once starts the relay at once; both failing fails', () async {
      final sw = Stopwatch()..start();
      final (link, via) = await openLink(lan, relay,
          headStart: const Duration(seconds: 5), viaLan: (_) async => throw StateError('no route'), viaRelay: (_) async => MemoryLink.pair().$1);
      expect((via, sw.elapsed < const Duration(seconds: 2)), ('relay', true));
      await link.close();
      expect(openLink(lan, relay, viaLan: (_) async => throw StateError('a'), viaRelay: (_) async => throw StateError('b')),
          throwsA(isA<StateError>()));
      expect(openLink(lan, null, viaLan: (_) async => throw StateError('lan only')), throwsA(isA<StateError>()));
    });
  });
}
