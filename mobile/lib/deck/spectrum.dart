// The music visualizer's sound. The phone's libmpv comes with a stripped ffmpeg (no astats, bandpass, pan or asplit),
// so it can't measure what it plays. The PC works each finished album track out into 16 bands (40 Hz to 16 kHz),
// 20 frames a second, one byte per band (app/p2pstream/deck/bands.py), and serves it next to the covers; the phone
// downloads it once and plays it along with the track's position.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

const kBandCount = 16;
const kBandFps = 20;

/// The band levels (0..1) at [ms] into a track, between the two nearest frames; empty past the end.
List<double> bandsAt(Uint8List data, double ms) {
  final frames = data.length ~/ kBandCount;
  final f = ms * kBandFps / 1000;
  final i = f.floor();
  if (i < 0 || i >= frames) return const [];
  final k = f - i;
  return [
    for (var b = 0; b < kBandCount; b++)
      () {
        final a = data[i * kBandCount + b] / 255;
        final c = i + 1 < frames ? data[(i + 1) * kBandCount + b] / 255 : a;
        return a + (c - a) * k;
      }(),
  ];
}

/// Runs the spectrum of the track a player plays: [levels] eases towards the PC's bands (up fast, down slow).
class Spectrum extends ChangeNotifier {
  Spectrum(this.player) {
    _subs = [
      player.stream.position.listen((p) {
        _pos = p;
        _at.reset();
      }),
      player.stream.playing.listen((v) => _playing = v),
    ];
  }

  final Player player;
  List<double> levels = List.filled(kBandCount, 0);
  late final List<StreamSubscription<Object?>> _subs;
  final _at = Stopwatch()..start();
  Duration _pos = Duration.zero;
  bool _playing = false;
  Uint8List? _data;
  String _url = '';
  int _gen = 0;
  Timer? _tick, _retry;
  VoidCallback? _missing;

  /// Starts on a track. [url] answers once the PC has its bands (it works them out the first time: a few seconds);
  /// [onMissing] lists the album again, for a track that finished downloading after the PC listed it.
  void load(String url, {VoidCallback? onMissing}) {
    stop();
    if (url.isEmpty) return; // a PC from before the bands
    _url = url;
    _missing = onMissing;
    final gen = _gen;
    unawaited(_fetch(gen, 0));
    _tick = Timer.periodic(const Duration(milliseconds: 33), (_) => _step());
  }

  Future<void> _fetch(int gen, int tries) async {
    Uint8List? got;
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final rs = await (await c.getUrl(Uri.parse(_url))).close();
      if (rs.statusCode == 200) {
        final b = BytesBuilder(copy: false);
        await for (final chunk in rs) {
          b.add(chunk);
        }
        got = b.takeBytes();
      } else {
        await rs.drain<void>();
      }
    } on Object {
      // the PC is away for a moment: ask again
    } finally {
      c.close();
    }
    if (gen != _gen) return;
    if (got != null && got.length >= kBandCount) {
      _data = got;
      return;
    }
    if (tries >= 60) return; // ~3 minutes: a file the PC can't decode
    if (tries % 3 == 2) _missing?.call();
    _retry = Timer(const Duration(seconds: 3), () => _fetch(gen, tries + 1));
  }

  void stop() {
    _gen++;
    _tick?.cancel();
    _retry?.cancel();
    _tick = _retry = null;
    _data = null;
    _url = '';
    if (levels.any((l) => l > 0)) {
      levels = List.filled(kBandCount, 0);
      notifyListeners();
    }
  }

  void _step() {
    final d = _data;
    // the position comes a few times a second: carry it on with the clock between updates
    final got = d != null && _playing ? bandsAt(d, (_pos.inMilliseconds + _at.elapsedMilliseconds.clamp(0, 400)).toDouble()) : const <double>[];
    var moved = false;
    for (var b = 0; b < kBandCount; b++) {
      final target = b < got.length ? got[b] : 0.0;
      final next = target > levels[b] ? levels[b] + (target - levels[b]) * .55 : levels[b] + (target - levels[b]) * .14;
      if ((next - levels[b]).abs() > .002) moved = true;
      levels[b] = next;
    }
    if (moved) notifyListeners();
  }

  @override
  void dispose() {
    _gen++;
    _tick?.cancel();
    _retry?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
