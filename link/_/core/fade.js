// A crossfade between two songs of a playlist: the numbers. The same shape as the PC's own
// (app/p2pstream/crossfade.py): the song that ends goes down a quarter cosine while the next one comes up a quarter
// sine, so the two add up to the same loudness all the way.
export const SECONDS = 5;        // how long the two songs overlap, unless the listener set another length
export const MAX = 15;           // the longest overlap that can be set (0 = no crossfade)
export const LEAD = 20;          // the next song is read from the PC this long before the fade (it plays from memory)
export const SHORT = 12;         // a song shorter than this is not faded
export const LATE = 1.5;         // less than this left: too late to begin, the song just ends

/** The setting as seconds, 0..MAX. It was on / off once: nothing saved or true = SECONDS, false = 0. */
export function cleanSeconds(v) {
  if (v === false) return 0;
  if (v === undefined || v === null || v === true) return SECONDS;
  const n = Math.round(Number(v));
  return Number.isFinite(n) ? Math.min(MAX, Math.max(0, n)) : SECONDS;
}

/** A song is faded only when it is long enough for a fade in, a fade out and something between. */
export const longEnough = (duration, seconds = SECONDS) => Number.isFinite(duration) && duration >= Math.max(SHORT, 2 * seconds + 2);

const part = (t, seconds) => (seconds > 0 ? Math.min(1, Math.max(0, t / seconds)) : 1);

/** The volume (0..1) of the song that ends, `t` seconds into the fade. */
export const gainOut = (t, seconds = SECONDS) => Math.cos(part(t, seconds) * Math.PI / 2);

/** The volume (0..1) of the song that comes, `t` seconds after it began to sound. */
export const gainIn = (t, seconds = SECONDS) => Math.sin(part(t, seconds) * Math.PI / 2);

/**
 * What to do at `position` of a song `duration` long: '' = nothing yet, 'prepare' = read the next song,
 * 'go' = begin the fade now.
 */
export function stage(position, duration, seconds = SECONDS, lead = LEAD) {
  if (!(seconds > 0) || !Number.isFinite(position) || !longEnough(duration, seconds)) return '';
  const left = duration - position;
  if (left <= LATE) return '';
  if (left <= seconds) return 'go';
  return left <= seconds + lead ? 'prepare' : '';
}
