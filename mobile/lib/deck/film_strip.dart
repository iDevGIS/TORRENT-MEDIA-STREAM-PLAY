// Small pictures along a video, for the strip over the seek bar and the picture that follows the finger.
//
// The PC cuts them (app/p2pstream/deck/strip.py, served next to the covers): one sheet of twenty across the whole
// video, asked for once when the video opens, and finer sheets (twenty-five pictures a sheet, a few seconds apart)
// asked for only around where a finger is dragging. The phone says which moments, the PC only cuts.
// The pictures are decoded and kept in memory only, a few sheets at most. The same shape as Desktop Deck's.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Pictures in one row of a sheet, and the most a sheet may hold (strip.py COLS, MAX).
const int kStripCols = 5;
const int kStripMax = 25;

/// Pictures in the sheet that covers the whole video.
const int kStripWide = 20;

/// Fine sheets kept decoded.
const int kStripKeep = 6;

/// A picture is never asked for this close to the end (there may be none).
const int _kTail = 500;

/// How far apart the pictures of the fine sheets are for a video [seconds] long: close together in a short one,
/// never more than a few hundred in all.
int stripStepFor(double seconds) {
  for (final s in const [1, 2, 5, 10, 15, 30, 60, 120]) {
    if (seconds / s <= 400) return s * 1000;
  }
  return 240000;
}

/// How many pictures [step] ms apart a video [total] ms long has: one in the middle of every [step], as long as
/// that middle is inside the video.
int stripCount(int total, int step) {
  final room = total - _kTail - step ~/ 2;
  return room < 0 ? 1 : room ~/ step + 1;
}

/// One picture of a sheet: the sheet and where in it.
class StripTile {
  const StripTile(this.image, this.src);
  final ui.Image image;
  final ui.Rect src;
}

/// Where picture [i] of [n] is in a sheet [width] × [height].
ui.Rect stripRect(int i, int n, int width, int height) {
  final cols = n < kStripCols ? n : kStripCols;
  final rows = (n / kStripCols).ceil();
  final w = width / cols, h = height / rows;
  return ui.Rect.fromLTWH((i % cols) * w, (i ~/ cols) * h, w, h);
}

/// Fetches a sheet: [n] pictures, the first at [at] ms and one every [step] ms after it. Throws when there is none.
typedef StripFetch = Future<Uint8List> Function(int at, int step, int n);
typedef StripDecode = Future<ui.Image> Function(Uint8List jpeg);

Future<ui.Image> _decode(Uint8List jpeg) async {
  final codec = await ui.instantiateImageCodec(jpeg);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

class FilmStrip extends ChangeNotifier {
  FilmStrip({required Duration total, required this.fetch, StripDecode? decode})
      : total = total.inMilliseconds,
        _decodeSheet = decode ?? _decode {
    step = stripStepFor(this.total / 1000);
    count = stripCount(this.total, step);
    final wide = this.total ~/ 1000;
    wideCount = wide < 1 ? 1 : (wide > kStripWide ? kStripWide : wide);
    unawaited(_loadWide());
  }

  /// The video's length, ms.
  final int total;
  final StripFetch fetch;
  final StripDecode _decodeSheet;

  /// The fine pictures: [count] of them, [step] ms apart.
  late final int step;
  late final int count;

  /// Pictures in the sheet over the whole video.
  late final int wideCount;

  ui.Image? _wide;
  final _sheets = <int, ui.Image>{};
  final _bad = <int>{};
  int? _want;
  bool _busy = false;
  bool _gone = false;

  /// The PC could not make pictures of this video (not all of it is there yet, or it has no picture): nothing more
  /// is asked.
  bool dead = false;

  /// The strip has something to draw.
  bool get ready => !_gone && _wide != null;

  /// How wide a picture is for its height.
  double get aspect {
    final w = _wide;
    if (w == null) return 16 / 9;
    final r = stripRect(0, wideCount, w.width, w.height);
    return r.height <= 0 ? 16 / 9 : r.width / r.height;
  }

  Future<void> _loadWide() async {
    final every = total ~/ wideCount;
    try {
      final img = await _decodeSheet(await fetch(every ~/ 2, wideCount > 1 ? every : 0, wideCount));
      if (_gone) return img.dispose();
      _wide = img;
      notifyListeners();
    } on Object {
      dead = true;
    }
  }

  /// The picture of the whole-video sheet nearest [f] (0 … 1).
  StripTile? wide(double f) {
    final w = _wide;
    if (_gone || w == null) return null;
    final i = (f * wideCount).floor().clamp(0, wideCount - 1);
    return StripTile(w, stripRect(i, wideCount, w.width, w.height));
  }

  /// The picture nearest [at]: a fine one when its sheet is here, else the one from the whole-video sheet, and the
  /// fine sheet is asked for.
  StripTile? near(Duration at) {
    if (_gone) return null;
    final ms = at.inMilliseconds.clamp(0, total);
    final i = (ms ~/ step).clamp(0, count - 1);
    final sheet = i ~/ kStripMax;
    final have = _sheets.remove(sheet);
    if (have != null) {
      _sheets[sheet] = have; // used last
      final n = _inSheet(sheet);
      return StripTile(have, stripRect(i - sheet * kStripMax, n, have.width, have.height));
    }
    if (!dead && !_bad.contains(sheet)) {
      _want = sheet;
      if (!_busy) unawaited(_pump());
    }
    return wide(total <= 0 ? 0 : ms / total);
  }

  int _inSheet(int sheet) {
    final left = count - sheet * kStripMax;
    return left > kStripMax ? kStripMax : left;
  }

  /// One sheet at a time; the one asked for last goes first.
  Future<void> _pump() async {
    _busy = true;
    while (!_gone && _want != null) {
      final sheet = _want!;
      _want = null;
      if (_sheets.containsKey(sheet)) continue;
      try {
        final jpeg = await fetch(sheet * kStripMax * step + step ~/ 2, step, _inSheet(sheet));
        final img = await _decodeSheet(jpeg);
        if (_gone) {
          img.dispose();
          break;
        }
        _sheets[sheet] = img;
        while (_sheets.length > kStripKeep) {
          _sheets.remove(_sheets.keys.first)?.dispose();
        }
        notifyListeners();
      } on Object {
        _bad.add(sheet);
      }
    }
    _busy = false;
  }

  @override
  void dispose() {
    if (_gone) return;
    _gone = true;
    _want = null;
    _wide?.dispose();
    _wide = null;
    for (final s in _sheets.values) {
      s.dispose();
    }
    _sheets.clear();
    super.dispose();
  }
}
