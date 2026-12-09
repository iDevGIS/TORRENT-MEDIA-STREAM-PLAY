// The phone's HLS proxy (lib/deck/hls_proxy.dart) against a fake PC: the playlist, the start level, whole segments
// fetched ahead, a fixed level, a step down when the PC is slower than real time, and no step down for small segments
// made fast (end credits).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/deck/hls_proxy.dart';

void main() {
  late HttpServer pc;
  final asked = <String>[];
  var delay = Duration.zero;
  var size = 200 * 1024;
  var trickle = Duration.zero; // between the first half of the body and the rest

  setUp(() async {
    asked.clear();
    delay = Duration.zero;
    size = 200 * 1024;
    trickle = Duration.zero;
    pc = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    pc.listen((r) async {
      asked.add(r.uri.path.replaceFirst('/h/tok/', ''));
      await Future<void>.delayed(delay); // the PC making the segment
      if (trickle > Duration.zero) {
        r.response.add(Uint8List(size ~/ 2));
        await r.response.flush();
        await Future<void>.delayed(trickle);
        r.response.add(Uint8List(size - size ~/ 2));
      } else {
        r.response.add(Uint8List(size)); // 200 KB a segment, unless a test says
      }
      await r.response.close();
    });
  });
  tearDown(() => pc.close(force: true));

  Map<String, dynamic> info({double seg = 4.004, double duration = 38.5}) => {
        'base': 'http://127.0.0.1:${pc.port}/h/tok',
        'seg': seg,
        'count': 10,
        'duration': duration,
        'levels': [
          {'id': '1080', 'height': 1080, 'bps': 8128000},
          {'id': '720', 'height': 720, 'bps': 4128000},
          {'id': '480', 'height': 480, 'bps': 1628000},
          {'id': 'audio', 'height': 0, 'bps': 128000},
        ],
      };

  Future<int> get(HlsProxy px, String path) async {
    final c = HttpClient();
    final res = await (await c.getUrl(Uri.parse(px.url.replaceFirst('index.m3u8', path)))).close();
    final n = (await res.fold<List<int>>([], (a, b) => a..addAll(b))).length;
    c.close();
    return res.statusCode == 200 ? n : -res.statusCode;
  }

  test('a VOD playlist the length of the video, 720p first, then up on a fast link', () async {
    final px = await HlsProxy.start(info(), 'auto');
    final c = HttpClient();
    final text = await (await (await c.getUrl(Uri.parse(px.url))).close()).transform(const SystemEncoding().decoder).join();
    c.close();
    expect(RegExp(r'#EXTINF').allMatches(text).length, 10);
    expect(text, contains('#EXTINF:2.464000,'));
    expect(text, contains('#EXT-X-ENDLIST'));
    expect(await get(px, 's/0.ts'), 200 * 1024);
    expect(asked.first, '720/0.ts');
    expect(px.level.value?.id, '720');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(asked.length, 1 + HlsProxy.ahead); // fetched ahead, one at a time
    px.playerBuffer = () => 20;
    for (var n = 1; n <= 4; n++) {
      expect(await get(px, 's/$n.ts'), 200 * 1024);
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(asked.last, startsWith('1080/')); // the loopback is fast: up to the top
    expect(await get(px, 's/99.ts'), -404);
    await px.close();
  });

  test('a fixed level stays put, and a PC slower than real time brings Auto down', () async {
    final px = await HlsProxy.start(info(seg: 0.4, duration: 3.85), '480');
    expect(await get(px, 's/0.ts'), 200 * 1024);
    expect(asked.first, '480/0.ts');
    px.quality = 'auto';
    delay = const Duration(milliseconds: 900); // 0.4 s of video in ~0.9 s: half real time
    for (var n = 1; n <= 4; n++) {
      await get(px, 's/$n.ts'); // 1-3 were fetched ahead while it was fast
    }
    await Future<void>.delayed(const Duration(milliseconds: 3000)); // 5-7 come slowly
    expect(px.estimate, lessThan(3e6));
    expect(await get(px, 's/8.ts'), 200 * 1024);
    expect(px.level.value?.id, '480'); // not even 720p
    await px.close();
  });

  test('small segments made fast keep the level (dark end credits: few bytes, still far faster than real time)', () async {
    final px = await HlsProxy.start(info(), 'auto');
    px.playerBuffer = () => 20;
    size = 250 * 1024; // 250 KB of 4 s in 0.3 s: 6.7 Mb/s by bytes, but 13x real time
    delay = const Duration(milliseconds: 100);
    trickle = const Duration(milliseconds: 200); // and a slow small body: latency, not the link
    for (var n = 0; n <= 8; n++) {
      expect(await get(px, 's/$n.ts'), 250 * 1024);
    }
    expect(px.level.value?.id, '1080');
    expect(asked.where((a) => a.startsWith('480/')), isEmpty);
    // the chip shows what is on screen, not the last segment fetched (the player reads ~30 s ahead)
    expect(px.levelAt(1)?.id, '720');
    expect(px.levelAt(8 * 4.004 + 1)?.id, '1080');
    await px.close();
  });
}
