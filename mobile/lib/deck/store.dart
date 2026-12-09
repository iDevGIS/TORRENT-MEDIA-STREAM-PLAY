// What the phone keeps about the PC it is paired with. The token is a secret: Keychain (iOS) / Keystore (Android)
// through flutter_secure_storage, never a plain file and never a log line. One PC (one home) for now.
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/tmsp_crypto.dart';

class SavedPc {
  const SavedPc({required this.agentId, required this.homeId, required this.name, required this.hosts, required this.port,
      required this.token});

  final String agentId;
  final String homeId;
  final String name;
  final List<String> hosts;
  final int port;
  final String token;

  SavedPc copyWith({String? name, List<String>? hosts, int? port}) => SavedPc(
      agentId: agentId, homeId: homeId, name: name ?? this.name, hosts: hosts ?? this.hosts, port: port ?? this.port,
      token: token);

  Map<String, dynamic> toJson() =>
      {'agent': agentId, 'home': homeId, 'name': name, 'hosts': hosts, 'port': port, 'token': token};

  static SavedPc? fromJson(Map<String, dynamic> j) {
    try {
      return SavedPc(agentId: j['agent'] as String, homeId: j['home'] as String? ?? '', name: j['name'] as String? ?? '',
          hosts: (j['hosts'] as List).cast<String>(), port: j['port'] as int, token: j['token'] as String);
    } on Object {
      return null;
    }
  }
}

class DeckStore {
  DeckStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  static const _kDevice = 'tmsp.device';
  static const _kPc = 'tmsp.pc';

  /// This phone's id: random, made once.
  Future<String> deviceId() async {
    final have = await _s.read(key: _kDevice);
    if (have != null && have.isNotEmpty) return have;
    final id = 'ph-${b64urlEncode(randomBytes(12))}';
    await _s.write(key: _kDevice, value: id);
    return id;
  }

  Future<SavedPc?> pc() async {
    final raw = await _s.read(key: _kPc);
    if (raw == null) return null;
    try {
      return SavedPc.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<void> savePc(SavedPc pc) => _s.write(key: _kPc, value: jsonEncode(pc.toJson()));

  Future<void> forgetPc() => _s.delete(key: _kPc);

  /// The phone's own choices (theme, playback): plain values, kept with the rest.
  Future<String?> pref(String key) => _s.read(key: 'tmsp.pref.$key');
  Future<void> setPref(String key, String value) => _s.write(key: 'tmsp.pref.$key', value: value);
}
