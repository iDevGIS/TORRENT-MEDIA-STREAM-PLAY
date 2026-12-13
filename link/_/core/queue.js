// The order a playlist plays in. The same rules as the PC's own (app/p2pstream/playlists.py play_order / step):
// change one, change both. A playlist's items are numbered 0…count-1; `order` lists those numbers as they play.
export const REPEAT = ['off', 'all', 'one'];

/**
 * The order a list of `count` items plays in, beginning with `start`: as listed (earlier ones stay behind it, for
 * Previous), or shuffled with `start` first. `rnd` = Math.random, or a test's own.
 */
export function playOrder(count, start, shuffle, rnd = Math.random) {
  if (!(count > 0)) return [];
  start = Math.max(0, Math.min(count - 1, start | 0));
  const all = Array.from({ length: count }, (_, i) => i);
  if (!shuffle) return all;
  const rest = all.filter((i) => i !== start);
  for (let i = rest.length - 1; i > 0; i--) {
    const j = Math.floor(rnd() * (i + 1));
    [rest[i], rest[j]] = [rest[j], rest[i]];
  }
  return [start, ...rest];
}

/** Where to begin in an order made by playOrder(count, start, shuffle): the place of `start`. */
export const startPlace = (start, shuffle) => (shuffle ? 0 : Math.max(0, start | 0));

/**
 * The place in `order` after `at` moved `by` (+1 next, -1 previous), or -1 = the list is over. Repeat "one" only
 * matters when a file ends by itself (the caller plays the same one again); Next still moves on.
 */
export function step(order, at, by, repeat) {
  const n = order.length;
  if (!n) return -1;
  const to = at + by;
  if (to >= 0 && to < n) return to;
  if (repeat === 'all') return ((to % n) + n) % n;
  return by > 0 ? -1 : 0;
}

/**
 * The next place that can play, from `at` moving `by`: places for which `ok(item number)` is false (a video that
 * left the PC) are stepped over. -1 = none. Never goes round more than once.
 */
export function stepPlayable(order, at, by, repeat, ok) {
  let to = at;
  for (let i = 0; i < order.length; i++) {
    const next = step(order, to, by, repeat);
    if (next < 0 || (next === to && by < 0)) return -1;
    to = next;
    if (ok(order[to])) return to;
  }
  return -1;
}
