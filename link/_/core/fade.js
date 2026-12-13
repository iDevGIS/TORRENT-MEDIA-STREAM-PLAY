// A crossfade between two songs of a playlist: the numbers. The same shape as the PC's own
// (app/p2pstream/crossfade.py): the song that ends goes down a quarter cosine while the next one comes up a quarter
// sine, so the two add up to the same loudness all the way.
export const SECONDS = 5;        // how long the two songs overlap
export const LEAD = 20;          // the next song is read from the PC this long before the fade (it plays from memory)
export const SHORT = 12;         // a song shorter than this is not faded
export const LATE = 1.5;         // less than this left: too late to begin, the song just ends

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
  if (!Number.isFinite(duration) || !Number.isFinite(position) || duration < SHORT) return '';
  const left = duration - position;
  if (left <= LATE) return '';
  if (left <= seconds) return 'go';
  return left <= seconds + lead ? 'prepare' : '';
}
