// Crossfade between two songs of a playlist: when to get ready, when to go, and how loud each song is on the way.
// The same shape as the PC's crossfade.py (quarter sines, so the two add up to the same loudness). No Flutter here.
import 'dart:math';

/// How long two songs overlap unless the listener picked another length, and the longest they may pick (0 = no fade).
const kFadeSeconds = 5;
const kFadeMax = 15;

/// The pref `plCrossfade`: the seconds as `<n>s`. From before the length could be picked it was "1" (on, 5 s) or
/// "0" (off); nothing saved = 5 s.
int fadePref(String? v) {
  if (v == null || v == '1') return kFadeSeconds;
  final n = int.tryParse(v.endsWith('s') ? v.substring(0, v.length - 1) : v);
  return n == null ? kFadeSeconds : n.clamp(0, kFadeMax);
}

String fadePrefText(int seconds) => '${seconds.clamp(0, kFadeMax)}s';

/// The ending song's own player is opened this long before the fade.
const kFadeLead = 4.0;

/// A PC that answers `pl.lists` with `keep` of at least this keeps the ending song readable: it can crossfade.
const kFadeKeep = 8;

/// `play`'s `keep` for a fade of [seconds]: how long the PC lets the ending song be read after the next one was
/// asked for (the fade and a little more).
int fadeKeep(num seconds) => seconds.ceil() + 3;

/// A song shorter than this is not faded: the fade in and the fade out must not meet.
double fadeMinLength(num seconds) => max(12.0, 2.0 * seconds + 2);

/// The fade may begin this late after its moment (position events come in steps); later than that the song just ends.
const kFadeSlack = 0.6;

/// Where in a song of [duration] seconds the fade begins.
double fadeStart(double duration, num seconds) => duration - seconds;

enum FadeStage { none, prepare, go, late }

/// What a song at [position] of [duration] is due for: nothing yet, opening the ending song's player, the fade
/// itself, or too late for one (a seek landed inside the last seconds).
FadeStage fadeStage(double position, double duration, num seconds) {
  if (seconds <= 0 || duration < fadeMinLength(seconds) || position < 0) return FadeStage.none;
  final at = fadeStart(duration, seconds);
  if (position < at - kFadeLead) return FadeStage.none;
  if (position < at) return FadeStage.prepare;
  if (position <= at + kFadeSlack) return FadeStage.go;
  return FadeStage.late;
}

/// The ending song's level (1 → 0) [t] seconds into the fade.
double gainOut(double t, num seconds) =>
    seconds <= 0 ? 0 : cos((t / seconds).clamp(0.0, 1.0) * pi / 2);

/// The coming song's level (0 → 1) [t] seconds after it began to sound.
double gainIn(double t, num seconds) =>
    seconds <= 0 ? 1 : sin((t / seconds).clamp(0.0, 1.0) * pi / 2);

/// libmpv's `volume` (0..[full]) for a level 0..1: its volume is cubic (level = (volume / 100)³), so the cube root.
double mpvVolume(double gain, [double full = 100]) => full * pow(gain.clamp(0.0, 1.0), 1 / 3).toDouble();
