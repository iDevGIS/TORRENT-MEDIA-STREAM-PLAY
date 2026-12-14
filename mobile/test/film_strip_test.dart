// The small pictures along a video (film_strip.dart): which moments are asked
// of the PC, where a picture is in its sheet, and what is kept.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:tmspdeck/deck/film_strip.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _blank(int w, int h) {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint());
  return rec.endRecording().toImage(w, h);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pictures sit in the middle of each step and never past the end', () {
    expect(stripStepFor(60), 1000);
    expect(stripStepFor(1200), 5000);
    expect(stripStepFor(9000), 30000);
    expect(stripCount(1200000, 5000), 240);
    expect(stripCount(12000, 5000), 2); // 2.5 s and 7.5 s; 12.5 s is past the end
    expect(stripCount(900, 1000), 1);
  });

  test('a picture is found in its sheet, five to a row', () {
    expect(stripRect(0, 25, 800, 450), const ui.Rect.fromLTWH(0, 0, 160, 90));
    expect(stripRect(7, 25, 800, 450), const ui.Rect.fromLTWH(320, 90, 160, 90));
    expect(stripRect(2, 3, 480, 90), const ui.Rect.fromLTWH(320, 0, 160, 90));
  });

  test('one sheet for the whole video at once, fine sheets only where asked', () async {
    final asked = <String>[];
    final strip = FilmStrip(
      total: const Duration(minutes: 20),
      fetch: (at, step, n) async {
        asked.add('$at/$step/$n');
        return Uint8List(0);
      },
      decode: (_) => _blank(800, 450),
    );
    expect(strip.ready, isFalse);
    await pumpEventQueue();
    expect(asked, ['30000/60000/20']);
    expect(strip.ready, isTrue);
    expect(strip.aspect, closeTo(160 / 112.5, 1e-9));
    expect(strip.wide(0.52)!.src.left, 0); // picture 10 of 20: first in its row

    // Dragging at 10:02: the wide picture now, the fine sheet (pictures 100 … 124) asked for.
    final first = strip.near(const Duration(minutes: 10, seconds: 2));
    expect(first, isNotNull);
    await pumpEventQueue();
    expect(asked.last, '502500/5000/25');
    final fine = strip.near(const Duration(minutes: 10, seconds: 12))!;
    expect(fine.src, const ui.Rect.fromLTWH(320, 360, 160, 90)); // picture 122 → the 23rd of its sheet
    expect(asked, hasLength(2)); // nothing asked twice

    // The last sheet holds what is left.
    strip.near(const Duration(minutes: 19, seconds: 59));
    await pumpEventQueue();
    expect(asked.last, '1127500/5000/15');

    // Only a few sheets stay.
    for (var m = 0; m < 9; m++) {
      strip.near(Duration(minutes: m * 2 + 1, seconds: 10));
      await pumpEventQueue();
    }
    final before = asked.length;
    strip.near(const Duration(minutes: 19, seconds: 59));
    await pumpEventQueue();
    expect(asked.length, before + 1); // the end's sheet had been let go
    strip.dispose();
    expect(strip.near(Duration.zero), isNull);
  });

  test('a PC that cannot cut pictures is asked once', () async {
    var asked = 0;
    final strip = FilmStrip(
      total: const Duration(minutes: 3),
      fetch: (at, step, n) async {
        asked++;
        throw StateError('no strip');
      },
      decode: (_) => _blank(8, 8),
    );
    await pumpEventQueue();
    expect(strip.dead, isTrue);
    expect(strip.near(const Duration(seconds: 30)), isNull);
    await pumpEventQueue();
    expect(asked, 1);
    strip.dispose();
  });
}
