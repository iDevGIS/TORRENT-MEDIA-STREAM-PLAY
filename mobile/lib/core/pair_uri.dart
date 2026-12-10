// The pairing QR the PC shows (app/p2pstream/deck/server.py pair_uri), also sent to a friend as a link:
//   tmsp://pair?v=1&h=<ip,ip>&p=<port>&c=<6 digits>&n=<PC name>&s=<agent>&m=<home>&k=<16 B base64url>[&r=<rid>&w=<relay>]
// `k` masks the token in `paired` and lives only for this pairing (never stored). r/w = the PC is on the relay: the
// phone may pair from anywhere (the PC's owner allows it first) and reaches the PC from outside the home. The link (1.29+)
// has no `h`: the house's addresses stay at home, and the phone pairs through the relay. Adapted from Desktop Deck's
// pair_uri.dart (desktopdeck://), so a Desktop Deck QR is never taken for ours.
import 'dart:typed_data';

import 'tmsp_crypto.dart';

const String kPairScheme = 'tmsp';
const String kPairVersion = '1';
const int kDefaultPort = 47295;

/// The PC moves to one of 47295-47304 when another app holds its port; a phone searches them when its saved port
/// doesn't answer (deck/server.py PORT_SPAN).
const int kPortSpan = 10;

class PairInfo {
  const PairInfo({required this.hosts, required this.port, required this.code, this.name, this.agentId, this.homeId, this.pairKey,
      this.rid, this.relay});

  final List<String> hosts;
  final int port;
  final String code;
  final String? name;
  final String? agentId;
  final String? homeId;

  /// 16 bytes from the QR; null for a typed code.
  final Uint8List? pairKey;
  bool get manual => pairKey == null;

  /// The PC's room on the relay and the relay's host (null = LAN only).
  final String? rid;
  final String? relay;
  Uri? get relayUri => relayUriOf(rid, relay);

  // never print k or the code
  @override
  String toString() => 'PairInfo(hosts: $hosts, port: $port, name: $name)';
}

final RegExp _code = RegExp(r'^\d{6}$');
final RegExp _rid = RegExp(r'^[A-Za-z0-9_-]{22}$');

/// `wss://<relay>/ws/tmsp/<rid>` (a relay given as `ws://host:port` is a test relay); null when either is missing.
Uri? relayUriOf(String? rid, String? relay) {
  if (rid == null || relay == null || !_rid.hasMatch(rid)) return null;
  final origin = relay.contains('://') ? relay : 'wss://$relay';
  final u = Uri.tryParse('$origin/ws/tmsp/$rid');
  return u != null && (u.scheme == 'wss' || u.scheme == 'ws') && u.host.isNotEmpty ? u : null;
}
final RegExp _ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');

bool isIPv4(String s) {
  final m = _ipv4.firstMatch(s);
  if (m == null) return false;
  for (var i = 1; i <= 4; i++) {
    if (int.parse(m.group(i)!) > 255) return false;
  }
  return true;
}

bool isHostLike(String s) =>
    isIPv4(s) ||
    (RegExp(r'^[A-Za-z0-9]([A-Za-z0-9\-\.]{0,251}[A-Za-z0-9])?$').hasMatch(s) && !RegExp(r'^[\d\.]+$').hasMatch(s));

List<String> splitHosts(String raw) {
  final out = <String>[];
  for (final part in raw.split(RegExp(r'[,\s]+'))) {
    final h = part.trim();
    if (h.isNotEmpty && !out.contains(h)) out.add(h);
  }
  return out;
}

/// Throws [FormatException] with a short message on anything that is not one of our codes.
PairInfo parsePairUri(String raw) {
  final Uri uri;
  try {
    uri = Uri.parse(raw.trim());
  } on FormatException {
    throw const FormatException('Not a TMSP pairing code');
  }
  if (uri.scheme.toLowerCase() != kPairScheme || uri.host.toLowerCase() != 'pair') {
    throw const FormatException('Not a TMSP pairing code');
  }
  final q = uri.queryParameters;
  if (q['v'] != kPairVersion) throw const FormatException('This code needs a newer TMSP Deck');
  final hosts = splitHosts(q['h'] ?? '').where(isHostLike).toList();
  final port = int.tryParse(q['p'] ?? '') ?? kDefaultPort;
  if (port < 1 || port > 65535) throw const FormatException('Bad port');
  final code = (q['c'] ?? '').trim();
  if (!_code.hasMatch(code)) throw const FormatException('Bad pairing code');
  final Uint8List k;
  try {
    k = b64urlDecode(q['k'] ?? '');
  } on FormatException {
    throw const FormatException('Bad pairing key');
  }
  if (k.length != kNonceBytes) throw const FormatException('Bad pairing key');
  String? opt(String key) {
    final v = q[key]?.trim();
    return v == null || v.isEmpty ? null : v;
  }

  final rid = opt('r'), relay = opt('w');
  final away = relayUriOf(rid, relay) != null;
  if (hosts.isEmpty && !away) throw const FormatException('The code has no address');
  return PairInfo(hosts: hosts, port: port, code: code, name: opt('n'), agentId: opt('s'), homeId: opt('m'), pairKey: k,
      rid: away ? rid : null, relay: away ? relay : null);
}

/// A typed address and 6-digit code (no camera). LAN only.
PairInfo manualPairInfo({required String hosts, required String port, required String code}) {
  final list = splitHosts(hosts);
  if (list.isEmpty) throw const FormatException('Type the PC address');
  for (final h in list) {
    if (!isHostLike(h)) throw FormatException('Bad address: $h');
  }
  final p = port.trim().isEmpty ? kDefaultPort : int.tryParse(port.trim());
  if (p == null || p < 1 || p > 65535) throw const FormatException('Bad port');
  final c = code.replaceAll(RegExp(r'\s'), '');
  if (!_code.hasMatch(c)) throw const FormatException('The code has 6 digits');
  return PairInfo(hosts: list, port: p, code: c);
}
