// What the phone keeps about the PC it is paired with. The token is a secret: Keychain (iOS) / Keystore (Android)
// through flutter_secure_storage, never a plain file and never a log line. A phone may be paired with several PCs
// (as PC-WRAP Deck's "Your PCs"); it is connected to one at a time, the current one.
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/tmsp_crypto.dart';

class SavedPc {
  const SavedPc({required this.agentId, required this.homeId, required this.name, required this.hosts, required this.port,
      required this.token, this.icon = '', this.color = '', this.rid = '', this.relay = '', this.share = ''});

  final String agentId;
  final String homeId;
  final String name;
  final List<String> hosts;
  final int port;
  final String token;

  /// The PC's picture and colour (its `state.look`; "" = a PC from before 1.26.0: the app's logo), kept so the PC list
  /// shows every PC's own look, offline ones too.
  final String icon, color;

  /// The PC's room on the relay and the relay's host ("" = LAN only): from the pairing link or the PC's state.
  final String rid, relay;

  /// The PC's Link address (its `state.share`; "" = Link is off there, or a PC from before share links): a link sent
  /// to this phone that starts with it is opened in the app, on this PC.
  final String share;

  SavedPc copyWith({String? name, List<String>? hosts, int? port, String? icon, String? color, String? rid, String? relay, String? share}) =>
      SavedPc(agentId: agentId, homeId: homeId, name: name ?? this.name, hosts: hosts ?? this.hosts, port: port ?? this.port,
          token: token, icon: icon ?? this.icon, color: color ?? this.color, rid: rid ?? this.rid, relay: relay ?? this.relay,
          share: share ?? this.share);

  Map<String, dynamic> toJson() => {'agent': agentId, 'home': homeId, 'name': name, 'hosts': hosts, 'port': port,
        'token': token, if (icon.isNotEmpty) 'icon': icon, if (color.isNotEmpty) 'color': color,
        if (rid.isNotEmpty) 'rid': rid, if (relay.isNotEmpty) 'relay': relay,
        if (share.isNotEmpty) 'share': share};

  static SavedPc? fromJson(Map<String, dynamic> j) {
    try {
      return SavedPc(agentId: j['agent'] as String, homeId: j['home'] as String? ?? '', name: j['name'] as String? ?? '',
          hosts: (j['hosts'] as List).cast<String>(), port: j['port'] as int, token: j['token'] as String,
          icon: j['icon'] as String? ?? '', color: j['color'] as String? ?? '', rid: j['rid'] as String? ?? '',
          relay: j['relay'] as String? ?? '', share: j['share'] as String? ?? '');
    } on Object {
      return null;
    }
  }
}

class DeckStore {
  DeckStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  static const _kDevice = 'tmsp.device';
  static const _kPc = 'tmsp.pc'; // before several PCs: the one PC
  static const _kPcs = 'tmsp.pcs';
  static const _kCurrent = 'tmsp.current';

  /// This phone's id: random, made once.
  Future<String> deviceId() async {
    final have = await _s.read(key: _kDevice);
    if (have != null && have.isNotEmpty) return have;
    final id = 'ph-${b64urlEncode(randomBytes(12))}';
    await _s.write(key: _kDevice, value: id);
    return id;
  }

  /// Every PC this phone is paired with, in the order they were paired. A phone from before several PCs (one
  /// `tmsp.pc`) is moved over on the first read.
  Future<List<SavedPc>> pcs() async {
    final raw = await _s.read(key: _kPcs);
    if (raw != null) {
      try {
        return [for (final j in (jsonDecode(raw) as List).cast<Map<String, dynamic>>()) ?SavedPc.fromJson(j)];
      } on Object {
        return [];
      }
    }
    final old = await _s.read(key: _kPc);
    if (old == null) return [];
    SavedPc? pc;
    try {
      pc = SavedPc.fromJson(jsonDecode(old) as Map<String, dynamic>);
    } on Object {
      pc = null;
    }
    final list = [?pc];
    await savePcs(list);
    if (pc != null) await setCurrent(pc.agentId);
    await _s.delete(key: _kPc);
    return list;
  }

  Future<void> savePcs(List<SavedPc> pcs) => _s.write(key: _kPcs, value: jsonEncode([for (final p in pcs) p.toJson()]));

  /// The PC the app connects to (its agent id): the one picked last.
  Future<String?> current() => _s.read(key: _kCurrent);
  Future<void> setCurrent(String? agentId) =>
      agentId == null ? _s.delete(key: _kCurrent) : _s.write(key: _kCurrent, value: agentId);

  /// The phone's own choices (theme, playback): plain values, kept with the rest.
  Future<String?> pref(String key) => _s.read(key: 'tmsp.pref.$key');
  Future<void> setPref(String key, String value) => _s.write(key: 'tmsp.pref.$key', value: value);
}
