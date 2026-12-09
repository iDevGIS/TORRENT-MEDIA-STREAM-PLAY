// The phone's side of transcoded playback (app/p2pstream/deck/hls.py). The PC makes 4-second MPEG-TS segments at
// 1080p / 720p / 480p / 360p (or the sound alone) only when they are asked for, and every level cuts at the same
// times, so any segment of one level can follow any segment of another. This proxy sits between the player and the
// PC, on the phone's own loopback: the player reads one plain VOD playlist from it, and for each segment the proxy
// picks the level (Auto: from how fast the last segments came; else the one picked) and fetches it whole from the PC.
// Fetching whole segments itself is what makes the measure honest: the player stops reading when its cache is
// full, which would look like a slow network. It keeps AHEAD segments ready past the one the player asked for.
// Later, the path from outside the home plugs in here too: the player won't know.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

class HlsLevel {
  const HlsLevel(this.id, this.height, this.bps);
  final String id; // "1080" … "360", or "audio"
  final int height;
  final int bps; // picture + sound, bits/s
  bool get audio => id == 'audio';

  /// "720p", "Audio only".
  String get name => audio ? 'Audio only' : '${id}p';
}

String mbps(int bps) => bps >= 1000000 ? '${(bps / 1e6).toStringAsFixed(1)} Mb/s' : '${(bps / 1000).round()} kb/s';

class HlsProxy {
  HlsProxy._(this.base, this.levels, this.seg, this.count, this.duration, this._server, String quality) : _quality = quality {
    _server.listen(_serve, onError: (_) {});
  }

  /// [info] is the PC's `hls` answer to `play`; [quality] "auto" or a level id.
  static Future<HlsProxy> start(Map<String, dynamic> info, String quality) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final levels = [
      for (final l in (info['levels'] as List? ?? const []).cast<Map<String, dynamic>>())
        HlsLevel(l['id'] as String, (l['height'] as num?)?.toInt() ?? 0, (l['bps'] as num?)?.toInt() ?? 0)
    ];
    return HlsProxy._(info['base'] as String, levels, (info['seg'] as num).toDouble(), (info['count'] as num).toInt(),
        (info['duration'] as num).toDouble(), server, quality);
  }

  static const ahead = 3; // segments kept ready past the one the player asked for
  static const netMinBytes = 1024 * 1024; // smaller segments say nothing about the network (see [estimate])
  final String base;
  final List<HlsLevel> levels;
  final double seg;
  final int count;
  final double duration;
  final HttpServer _server;
  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 20);

  String _quality;

  /// Seconds the player itself holds past where it plays (its cache): with the ones ready here, how safe a step up is.
  double Function()? playerBuffer;

  /// The level of the segment the player got last (Auto steps from it). The player reads ~30 s ahead of what is on
  /// screen: the chip shows [levelAt] the playing position instead.
  final level = ValueNotifier<HlsLevel?>(null);
  final _served = <int, HlsLevel>{}; // segment -> the level the player got it at

  /// The level of what is on screen at [seconds] into the video.
  HlsLevel? levelAt(double seconds) {
    final n = seg > 0 ? (seconds / seg).floor().clamp(0, count - 1) : 0;
    return _served[n] ?? level.value;
  }

  /// What the PC can deliver, in bits/s of the levels' own rates: two averages, the lower one used. Each segment gives
  /// the lower of the network (its bytes over the transfer) and the PC (its level's rate x how much faster than real time
  /// it came, whole request). Bytes over the whole request said "slow" for a dark end-credits segment (250 KB of a 6 Mb/s
  /// level in 0.3 s, 13x real time): Auto fell from 1080p on a fast link. The network counts only from segments of
  /// [netMinBytes] or more: 257 KB took 0.2 s on the same Wi-Fi that brought 4.6 MB segments at 90+ Mb/s (a small
  /// body is latency and TCP's ramp, not bandwidth).
  double _fast = 0, _slow = 0, _last = 0;
  int _samples = 0;
  final _ready = <int, _Seg>{};
  int _asked = 0; // the last segment the player asked for
  _Seg? _busy; // the one fetch running ahead (one at a time: the PC encodes in order, the measure stays clean)
  bool _closed = false;

  String get url => 'http://127.0.0.1:${_server.port}/index.m3u8';
  String get quality => _quality;
  List<HlsLevel> get video => levels.where((l) => !l.audio).toList();
  /// The lowest of the two averages and the last segment: a link that just got slow counts at once.
  double get estimate => _samples == 0 ? 0 : math.min(_last, math.min(_fast, _slow));

  /// Another level, or Auto: from the next segment on (the ones already fetched still play).
  set quality(String q) {
    if (q == _quality) return;
    _quality = q;
    _ready.removeWhere((n, s) {
      final drop = n > _asked && s.level.id != q;
      if (drop) s.cancel();
      return drop;
    });
    _pump();
  }

  Future<void> close() async {
    _closed = true;
    _busy?.cancel();
    for (final s in _ready.values) {
      s.cancel();
    }
    _ready.clear();
    _http.close(force: true);
    await _server.close(force: true);
  }

  String playlist() {
    final b = StringBuffer('#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:${seg.ceil()}\n'
        '#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-MEDIA-SEQUENCE:0\n');
    for (var n = 0; n < count; n++) {
      final d = segDuration(n);
      b.write('#EXTINF:${d.toStringAsFixed(6)},\ns/$n.ts\n');
    }
    b.write('#EXT-X-ENDLIST\n');
    return b.toString();
  }

  Future<void> _serve(HttpRequest r) async {
    try {
      final path = r.uri.path;
      if (path == '/index.m3u8') {
        r.response.headers.contentType = ContentType('application', 'vnd.apple.mpegurl');
        r.response.write(playlist());
      } else if (path.startsWith('/s/') && path.endsWith('.ts')) {
        final n = int.tryParse(path.substring(3, path.length - 3)) ?? -1;
        final data = n >= 0 && n < count ? await _get(n) : null;
        if (data == null) {
          r.response.statusCode = HttpStatus.notFound;
        } else {
          r.response.headers.contentType = ContentType('video', 'mp2t');
          r.response.contentLength = data.length;
          r.response.add(data);
        }
      } else {
        r.response.statusCode = HttpStatus.notFound;
      }
      await r.response.close();
    } catch (_) {
      // the player went away (a seek): nothing to do
    }
  }

  Future<Uint8List?> _get(int n) async {
    _asked = n;
    // a seek: what was fetched for elsewhere is no use now
    _ready.removeWhere((k, s) {
      final drop = k < n - 1 || k > n + ahead;
      if (drop) s.cancel();
      return drop;
    });
    if (_busy != null && (_busy!.n < n || _busy!.n > n + ahead)) {
      _busy!.cancel();
      _busy = null;
    }
    var s = _ready[n];
    if (s == null) {
      s = _fetch(n, _pick(n));
      _ready[n] = s;
    }
    var data = await s.done;
    if (data == null && !_closed && !s.cancelled) {
      // it failed (a timeout, a restart on the PC): once more, a level down
      final lower = _lower(s.level);
      final again = _fetch(n, lower);
      _ready[n] = again;
      data = await again.done;
      s = again;
    }
    if (data != null) {
      _served[n] = s.level;
      level.value = s.level;
    }
    _pump();
    return data;
  }

  /// Keep up to [ahead] segments ready past the one asked for, one fetch at a time.
  void _pump() {
    if (_closed || _busy != null) return;
    for (var k = _asked + 1; k <= _asked + ahead && k < count; k++) {
      if (_ready.containsKey(k)) continue;
      final s = _fetch(k, _pick(k));
      _ready[k] = s;
      _busy = s;
      s.done.whenComplete(() {
        if (identical(_busy, s)) _busy = null;
        _pump();
      });
      return;
    }
  }

  /// The level for segment n: the one picked, or Auto's.
  HlsLevel _pick(int n) {
    final fixed = levels.where((l) => l.id == _quality).firstOrNull;
    if (fixed != null) return fixed;
    final vids = video;
    if (vids.isEmpty) return levels.first;
    final now = level.value != null && !level.value!.audio ? level.value! : null;
    if (_samples == 0) {
      // a start: 720p, or the biggest below it
      return vids.firstWhere((l) => l.height <= 720, orElse: () => vids.last);
    }
    // how much is ready past the one playing: little left = careful
    var buffered = ((playerBuffer?.call() ?? 0) / seg).floor();
    for (var k = _asked + 1; k < n; k++) {
      if (_ready[k]?.data != null) buffered++;
    }
    final room = estimate * (buffered >= 2 ? 0.75 : 0.6);
    var best = vids.firstWhere((l) => l.bps <= room, orElse: () => vids.last);
    if (now != null) {
      final i = vids.indexOf(now), j = vids.indexOf(best);
      // up one step at a time, and only with something in hand; down at once
      if (j < i) best = buffered >= 2 ? vids[i - 1] : now;
    }
    return best;
  }

  HlsLevel _lower(HlsLevel l) {
    final vids = video;
    final i = vids.indexOf(l);
    return i >= 0 && i + 1 < vids.length ? vids[i + 1] : l;
  }

  _Seg _fetch(int n, HlsLevel l) {
    final s = _Seg(n, l);
    () async {
      final t = Stopwatch()..start();
      try {
        final req = await _http.getUrl(Uri.parse('$base/${l.id}/$n.ts'));
        s.req = req;
        if (s.cancelled) {
          req.abort();
          return s.finish(null);
        }
        final res = await req.close().timeout(const Duration(seconds: 60));
        final waited = t.elapsedMicroseconds; // the PC made it (or found it) before answering
        if (res.statusCode != 200) {
          await res.drain<void>();
          return s.finish(null);
        }
        final b = BytesBuilder(copy: false);
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          if (s.cancelled) return s.finish(null);
          b.add(chunk);
        }
        final data = b.takeBytes();
        _measure(data.length, waited, t.elapsedMicroseconds, l, n);
        s.finish(data);
      } catch (_) {
        s.finish(null);
      }
    }();
    return s;
  }

  double segDuration(int n) => n < count - 1 ? seg : math.max(0.1, duration - seg * (count - 1));

  void _measure(int bytes, int waitedMicros, int micros, HlsLevel l, int n) {
    if (bytes < 64 * 1024 || micros <= 0 || l.audio) return; // the sound alone, or tiny: says nothing
    final transfer = math.max(1, micros - waitedMicros);
    final net = bytes >= netMinBytes ? bytes * 8 / (transfer / 1e6) : double.infinity;
    final pc = l.bps * segDuration(n) / (micros / 1e6);
    final bps = math.min(net, pc);
    _fast = _samples == 0 ? bps : _fast * 0.5 + bps * 0.5;
    _slow = _samples == 0 ? bps : _slow * 0.85 + bps * 0.15;
    _last = bps;
    _samples++;
  }
}

class _Seg {
  _Seg(this.n, this.level);
  final int n;
  final HlsLevel level;
  final _c = Completer<Uint8List?>();
  HttpClientRequest? req;
  Uint8List? data;
  bool cancelled = false;

  Future<Uint8List?> get done => _c.future;

  void finish(Uint8List? d) {
    data = d;
    if (!_c.isCompleted) _c.complete(d);
  }

  void cancel() {
    cancelled = true;
    req?.abort();
    finish(null);
  }
}
