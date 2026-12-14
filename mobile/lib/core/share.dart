// A link to one video, one track, one second: https://<host>/<host key>#/<video>/<track>/<seconds>, the Link page's
// own (link/_/share.js: keep the two alike). The phone makes it from the PC's Link address (state `share`) and, sent
// one, opens the video here when the link is for a PC it is paired with; any other link is the web page's.
// After the # on purpose: that part never reaches the server, and the video's id says which torrent it is.

final _target = RegExp(r'^/([A-Za-z0-9]{8,64})(?:/(\d{1,6}))?(?:/(\d{1,7}))?/?$');
final _invite = RegExp(r'^i=[A-Za-z0-9_-]{22}(?=/|$)');
final _key = RegExp(r'^[A-Za-z0-9_-]{22}$');

/// What a share link asks for. [track] and [t] (seconds) are -1 when the link gives none.
class ShareTarget {
  const ShareTarget(this.key, this.id, {this.track = -1, this.t = -1});

  /// The PC's host key: the one part of the link's path.
  final String key;
  final String id;
  final int track, t;

  @override
  bool operator ==(Object other) => other is ShareTarget && other.key == key && other.id == id && other.track == track && other.t == t;

  @override
  int get hashCode => Object.hash(key, id, track, t);

  @override
  String toString() => 'ShareTarget($key, $id, $track, $t)';
}

/// The host key of a Link address ("https://host/<22 characters>"), or "".
String shareKey(String address) {
  final u = Uri.tryParse(address);
  if (u == null || !u.hasScheme || u.pathSegments.length != 1) return '';
  return _key.hasMatch(u.pathSegments[0]) ? u.pathSegments[0] : '';
}

/// The video a link points at, or null: a link to a PC's page alone, an invite alone, or not such a link at all.
ShareTarget? parseShare(Uri u) {
  if (u.scheme != 'https' || u.pathSegments.length != 1 || !_key.hasMatch(u.pathSegments[0])) return null;
  final m = _target.firstMatch(u.fragment.replaceFirst(_invite, ''));
  if (m == null) return null;
  return ShareTarget(u.pathSegments[0], m[1]!, track: m[2] == null ? -1 : int.parse(m[2]!), t: m[3] == null ? -1 : int.parse(m[3]!));
}

/// Goes between the address and the # (the page's share.js OUT, the PC's links.SHARE_OUT). LINE reads it and hands
/// the link to the phone itself, which opens it here; LINE's own browser never would. Nothing else heeds it.
const kShareOut = '?openExternalBrowser=1';

/// The link to a video at the PC's Link [address] (a second needs a track before it: 0 for a single file).
String shareUrl(String address, String id, {int track = -1, num t = -1}) {
  final secs = t > 0 ? t.floor() : -1;
  if (secs >= 0) return '$address$kShareOut#/$id/${track >= 0 ? track : 0}/$secs';
  return track >= 0 ? '$address$kShareOut#/$id/$track' : '$address$kShareOut#/$id';
}

/// The page's Open in TMSP Deck link (share.js appLink: `tmsp://open/<host key>/<video>/<track>/<seconds>`) as the
/// share link it stands for, or null when [u] is not one.
Uri? fromAppLink(Uri u) {
  if (u.scheme != 'tmsp' || u.host != 'open') return null;
  final p = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (p.length < 2 || p.length > 4 || !_key.hasMatch(p[0])) return null;
  final link = Uri.parse('https://link.idevgis.com/${p[0]}#/${p.sublist(1).join('/')}');
  return parseShare(link) == null ? null : link;
}
