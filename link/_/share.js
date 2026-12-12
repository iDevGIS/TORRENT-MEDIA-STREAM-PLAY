// A link to one video, one track, one second: https://<host>/<host key>#/<video>/<track>/<seconds>.
// It sits after the # on purpose: a browser never sends that part to the server, and the video's id says which
// torrent it is. An invite may come first: #i=<invite>/<video>/<track>/<seconds>.

const TARGET = /\/([A-Za-z0-9]{8,64})(?:\/(\d{1,6}))?(?:\/(\d{1,7}))?\/?$/;

/** What a page's # asks for: {id, track (-1: none given), t (seconds, -1: none given)}, or null. */
export function parseTarget(hash) {
  let s = String(hash || '');
  if (!s.startsWith('#')) return null;
  s = s.slice(1).replace(/^i=[A-Za-z0-9_-]{22}(?=\/|$)/, '');
  if (!s.startsWith('/')) return null;
  const m = TARGET.exec(s);
  if (!m || m.index !== 0) return null;
  return { id: m[1], track: m[2] === undefined ? -1 : Number(m[2]), t: m[3] === undefined ? -1 : Number(m[3]) };
}

/** The # for a video (track and seconds only when given: a second needs a track before it, 0 for a single file). */
export function targetHash({ id, track = -1, t = -1 }) {
  const secs = t > 0 ? Math.floor(t) : -1;
  if (secs >= 0) return `#/${id}/${track >= 0 ? track : 0}/${secs}`;
  return track >= 0 ? `#/${id}/${track}` : `#/${id}`;
}

/** The invite in a # (22 characters), or ''. */
export function parseInvite(hash) {
  return (/^#i=([A-Za-z0-9_-]{22})(?=\/|$)/.exec(String(hash || '')) || [])[1] || '';
}
