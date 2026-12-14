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

/** Goes between the address and the #. LINE reads it and hands the link to the phone itself, which opens it in
 * TMSP Deck when the app is there: LINE's own browser never would. Every other program takes no heed of it. */
export const OUT = '?openExternalBrowser=1';

/** The same video as a link only the app answers: tmsp://open/<host key>/<video>/<track>/<seconds>. For the page's
 * Open in TMSP Deck button, in a chat program's own browser (those keep https links to themselves). */
export function appLink(key, { id, track = -1, t = -1 }) {
  return 'tmsp://open/' + key + targetHash({ id, track, t }).slice(1);
}

/** True in a chat program's own browser (LINE, Facebook, Instagram, an iPhone or Android web view). */
export function inApp(ua) {
  const s = String(ua || '');
  if (/\bLine\/|FBAN|FBAV|FB_IAB|FBIOS|Instagram|MicroMessenger|KAKAOTALK|TikTok|musical_ly|Snapchat|Twitter/i.test(s)) return true;
  if (/Android/.test(s)) return /; wv\)/.test(s);
  return /iPhone|iPad|iPod/.test(s) && !/Safari\//.test(s);
}

/** The invite in a # (22 characters), or ''. */
export function parseInvite(hash) {
  return (/^#i=([A-Za-z0-9_-]{22})(?=\/|$)/.exec(String(hash || '')) || [])[1] || '';
}
