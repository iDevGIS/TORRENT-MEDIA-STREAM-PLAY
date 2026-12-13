import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/core/crossfade.dart';

void main() {
  test('a song gets ready 4 s before its last 5 s, fades there, and is left alone when it is too late', () {
    expect(fadeStage(100, 200), FadeStage.none);
    expect(fadeStage(190.9, 200), FadeStage.none);
    expect(fadeStage(191, 200), FadeStage.prepare);
    expect(fadeStage(194.9, 200), FadeStage.prepare);
    expect(fadeStage(195, 200), FadeStage.go);
    expect(fadeStage(195.5, 200), FadeStage.go);
    expect(fadeStage(197, 200), FadeStage.late); // a seek into the last seconds: the song just ends
    expect(fadeStage(8, 10), FadeStage.none); // too short to fade
    expect(fadeStage(0, 0), FadeStage.none); // length not known yet
  });

  test('the two songs add up to the same loudness all the way', () {
    expect(gainOut(0), 1);
    expect(gainOut(5), closeTo(0, 1e-9));
    expect(gainIn(0), 0);
    expect(gainIn(5), closeTo(1, 1e-9));
    expect(gainIn(99), 1);
    expect(gainOut(-1), 1);
    for (var t = 0.0; t <= 5; t += 0.25) {
      expect(gainOut(t) * gainOut(t) + gainIn(t) * gainIn(t), closeTo(1, 1e-9));
    }
  });

  test("libmpv's volume is cubic: the level asked for is what sounds", () {
    expect(mpvVolume(1), 100);
    expect(mpvVolume(0), 0);
    final v = mpvVolume(0.5);
    expect((v / 100) * (v / 100) * (v / 100), closeTo(0.5, 1e-9));
    expect(mpvVolume(1, 60), 60); // under the listener's own volume
  });
}
