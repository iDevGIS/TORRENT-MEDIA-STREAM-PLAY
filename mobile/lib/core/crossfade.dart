// Crossfade between two songs of a playlist: when to get ready, when to go, and how loud each song is on the way.
// The same shape as the PC's crossfade.py (quarter sines, so the two add up to the same loudness). No Flutter here.
import 'dart:math';

/// How long two songs overlap.
const kFadeSeconds = 5.0;

/// The ending song's own player is opened this long before the fade.
const kFadeLead = 4.0;

/// `play`'s `keep`: how long the PC lets the ending song be read after the next one was asked for.
const kFadeKeep = 8;

/// A song shorter than this is not faded.
const kFadeMinLength = 12.0;

/// The fade may begin this late after its moment (position events come in steps); later than that the song just ends.
const kFadeSlack = 0.6;

/// Where in a song of [duration] seconds the fade begins.
double fadeStart(double duration, [double seconds = kFadeSeconds]) => duration - seconds;

enum FadeStage { none, prepare, go, late }

/// What a song at [position] of [duration] is due for: nothing yet, opening the ending song's player, the fade
/// itself, or too late for one (a seek landed inside the last seconds).
FadeStage fadeStage(double position, double duration, [double seconds = kFadeSeconds]) {
  if (duration < kFadeMinLength || position < 0) return FadeStage.none;
  final at = fadeStart(duration, seconds);
  if (position < at - kFadeLead) return FadeStage.none;
  if (position < at) return FadeStage.prepare;
  if (position <= at + kFadeSlack) return FadeStage.go;
  return FadeStage.late;
}

/// The ending song's level (1 → 0) [t] seconds into the fade.
double gainOut(double t, [double seconds = kFadeSeconds]) =>
    seconds <= 0 ? 0 : cos((t / seconds).clamp(0.0, 1.0) * pi / 2);

/// The coming song's level (0 → 1) [t] seconds after it began to sound.
double gainIn(double t, [double seconds = kFadeSeconds]) =>
    seconds <= 0 ? 1 : sin((t / seconds).clamp(0.0, 1.0) * pi / 2);

/// libmpv's `volume` (0..[full]) for a level 0..1: its volume is cubic (level = (volume / 100)³), so the cube root.
double mpvVolume(double gain, [double full = 100]) => full * pow(gain.clamp(0.0, 1.0), 1 / 3).toDouble();
