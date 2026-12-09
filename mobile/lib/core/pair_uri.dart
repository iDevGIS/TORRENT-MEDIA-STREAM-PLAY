// The pairing QR the PC shows (app/p2pstream/deck/server.py pair_uri):
//   tmsp://pair?v=1&h=<ip,ip>&p=<port>&c=<6 digits>&n=<PC name>&s=<agent>&m=<home>&k=<16 B base64url>
// `k` masks the token in `paired` and lives only for this pairing (never stored). Adapted from Desktop Deck's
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
  const PairInfo({required this.hosts, required this.port, required this.code, this.name, this.agentId, this.homeId, this.pairKey});

  final List<String> hosts;
  final int port;
  final String code;
  final String? name;
  final String? agentId;
  final String? homeId;

  /// 16 bytes from the QR; null for a typed code.
  final Uint8List? pairKey;
  bool get manual => pairKey == null;

  // never print k or the code
  @override
  String toString() => 'PairInfo(hosts: $hosts, port: $port, name: $name)';
}

final RegExp _code = RegExp(r'^\d{6}$');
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
  if (hosts.isEmpty) throw const FormatException('The code has no address');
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

  return PairInfo(hosts: hosts, port: port, code: code, name: opt('n'), agentId: opt('s'), homeId: opt('m'), pairKey: k);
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
