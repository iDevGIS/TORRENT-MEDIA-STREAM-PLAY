import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/core/crossfade.dart';

void main() {
  test('a song gets ready 4 s before its last 5 s, fades there, and is left alone when it is too late', () {
    expect(fadeStage(100, 200, 5), FadeStage.none);
    expect(fadeStage(190.9, 200, 5), FadeStage.none);
    expect(fadeStage(191, 200, 5), FadeStage.prepare);
    expect(fadeStage(194.9, 200, 5), FadeStage.prepare);
    expect(fadeStage(195, 200, 5), FadeStage.go);
    expect(fadeStage(195.5, 200, 5), FadeStage.go);
    expect(fadeStage(197, 200, 5), FadeStage.late); // a seek into the last seconds: the song just ends
    expect(fadeStage(8, 10, 5), FadeStage.none); // too short to fade
    expect(fadeStage(0, 0, 5), FadeStage.none); // length not known yet
  });

  test('the two songs add up to the same loudness all the way', () {
    expect(gainOut(0, 5), 1);
    expect(gainOut(5, 5), closeTo(0, 1e-9));
    expect(gainIn(0, 5), 0);
    expect(gainIn(5, 5), closeTo(1, 1e-9));
    expect(gainIn(99, 5), 1);
    expect(gainOut(-1, 5), 1);
    for (var t = 0.0; t <= 5; t += 0.25) {
      expect(gainOut(t, 5) * gainOut(t, 5) + gainIn(t, 5) * gainIn(t, 5), closeTo(1, 1e-9));
    }
  });

  test('the length is the listener\'s: 0 is off, a long fade needs a long song, and the PC keeps the song that long', () {
    expect(fadeStage(195, 200, 0), FadeStage.none); // off
    expect(fadeStage(180.9, 200, 15), FadeStage.none);
    expect(fadeStage(181, 200, 15), FadeStage.prepare); // 4 s before the last 15
    expect(fadeStage(185, 200, 15), FadeStage.go);
    expect(fadeStage(186, 200, 15), FadeStage.late);
    expect(fadeStage(197, 200, 2), FadeStage.prepare);
    expect(fadeStage(198, 200, 2), FadeStage.go);
    expect(fadeMinLength(5), 12);
    expect(fadeMinLength(15), 32);
    expect(fadeStage(16, 31, 15), FadeStage.none); // the two fades would meet
    expect(fadeStage(17, 32, 15), FadeStage.go);
    expect(fadeKeep(5), 8);
    expect(fadeKeep(15), 18);
    expect(gainOut(7.5, 15) * gainOut(7.5, 15) + gainIn(7.5, 15) * gainIn(7.5, 15), closeTo(1, 1e-9));
    expect(gainIn(3, 0), 1);
  });

  test('the saved length reads what older versions saved', () {
    expect(fadePref(null), 5); // never set
    expect(fadePref('1'), 5); // "on", from when it was a switch
    expect(fadePref('0'), 0); // "off"
    expect(fadePref('0s'), 0);
    expect(fadePref('1s'), 1);
    expect(fadePref('12s'), 12);
    expect(fadePref('99s'), 15);
    expect(fadePref('junk'), 5);
    expect(fadePrefText(7), '7s');
    expect(fadePrefText(40), '15s');
    expect(fadePref(fadePrefText(1)), 1);
  });

  test("libmpv's volume is cubic: the level asked for is what sounds", () {
    expect(mpvVolume(1), 100);
    expect(mpvVolume(0), 0);
    final v = mpvVolume(0.5);
    expect((v / 100) * (v / 100) * (v / 100), closeTo(0.5, 1e-9));
    expect(mpvVolume(1, 60), 60); // under the listener's own volume
  });
}
