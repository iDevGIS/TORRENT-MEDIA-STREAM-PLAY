// The phone's side of one tmsp/1 connection (the PC's side: app/p2pstream/deck/session.py). Adapted from Desktop
// Deck's DeckSession without its confirm and stream parts: TMSP Deck sends commands and gets acks, the PC's state
// and events. The role is in the state and **the PC checks it on every command**; this side only redraws.
import 'dart:async';
import 'dart:convert';

import 'link.dart';
import 'pair_uri.dart';
import 'tmsp_crypto.dart';
import 'words.dart';

/// Why a connection could not be opened: a code from the PC (bad_code, expired, auth_failed, …) or a local one.
class TmspError implements Exception {
  const TmspError(this.code, {this.until = 0});
  final String code;

  /// For `blocked`: when the PC lets this phone back in (epoch seconds); 0 = when the PC unblocks it.
  final int until;

  /// The PC could not prove it knows our token. Keep the token: this may be another machine at that address.
  static const untrusted = 'untrusted';
  static const timeout = 'timeout';
  static const closed = 'closed';
  static const protocol = 'protocol';

  @override
  String toString() => 'TmspError($code)';
}

class CmdResult {
  const CmdResult(this.ok, [this.err, this.data]);
  final bool ok;
  final String? err;
  final Map<String, dynamic>? data;
  Map<String, dynamic> get r => data ?? const {};
}

/// What the phone says about itself (the PC's Phones page shows it).
class Intro {
  const Intro({required this.name, required this.kind, required this.app, required this.build, this.model = '', this.os = ''});
  final String name;
  final String kind; // android | ios
  final String app;
  final int build;
  final String model;
  final String os;
  Map<String, dynamic> toJson() =>
      {'t': 'intro', 'name': name, 'kind': kind, 'app': app, 'build': build, 'model': model, 'os': os};
}

class TmspSession {
  TmspSession._(this._link, this._ch, this.agentId, this.homeId, this.token, this.hello);

  final FrameLink _link;
  final Channel _ch;
  final String agentId;
  final String homeId;

  /// Store in secure storage after [pair]; never log it.
  final String token;

  /// The PC's hello (version, build): read before anything is proven, for display only.
  final Map<String, dynamic> hello;

  /// How this connection reaches the PC: "lan" or "relay" (from outside the home).
  String get via => hello['via'] == 'relay' ? 'relay' : 'lan';

  final _states = StreamController<Map<String, dynamic>>.broadcast();
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _done = Completer<void>();
  Completer<void>? _firstState = Completer<void>();
  Map<String, dynamic> _state = const {};
  final Map<int, Completer<CmdResult>> _out = {};
  int _nextId = 1;
  Completer<void>? _pong;

  Map<String, dynamic> get state => _state;
  Stream<Map<String, dynamic>> get states => _states.stream;
  Stream<Map<String, dynamic>> get events => _events.stream;
  Future<void> get done => _done.future;
  bool get isOpen => !_done.isCompleted;
  String get role => _state['role'] as String? ?? 'viewer';

  /// Over the relay the PC's owner allows the phone first: [onAsking] gets the words both screens show meanwhile.
  static Future<TmspSession> pair(FrameLink link, {required PairInfo info, required String deviceId, required Intro intro,
          Duration timeout = const Duration(seconds: 20), void Function(List<String> words)? onAsking}) =>
      _open(link, deviceId: deviceId, intro: intro, timeout: timeout, expectAgent: info.agentId, pair: info,
          onAsking: onAsking);

  static Future<TmspSession> auth(FrameLink link, {required String agentId, required String deviceId, required String token,
          required Intro intro, Duration timeout = const Duration(seconds: 15)}) =>
      _open(link, deviceId: deviceId, intro: intro, timeout: timeout, expectAgent: agentId, token: token);

  static Future<TmspSession> _open(FrameLink link, {required String deviceId, required Intro intro, required Duration timeout,
      String? expectAgent, PairInfo? pair, String? token, void Function(List<String> words)? onAsking}) async {
    final frames = StreamIterator(link.incoming);
    Future<Map<String, dynamic>> next([Duration? wait]) async {
      if (!await frames.moveNext().timeout(wait ?? timeout, onTimeout: () => throw const TmspError(TmspError.timeout))) {
        throw const TmspError(TmspError.closed);
      }
      final raw = frames.current;
      if (raw.length > kMaxFrameBytes) throw const TmspError(TmspError.protocol);
      final j = jsonDecode(raw);
      if (j is! Map<String, dynamic>) throw const TmspError(TmspError.protocol);
      if (j['t'] == 'error') throw TmspError('${j['code']}', until: j['until'] is int ? j['until'] as int : 0);
      return j;
    }

    try {
      final hello = await next();
      final nonce = hello['nonce'];
      final agent = hello['agent'];
      final home = hello['home'];
      if (hello['t'] != 'hello' || hello['proto'] != kProtocol) throw const TmspError('proto');
      if (nonce is! String || agent is! String) throw const TmspError(TmspError.protocol);
      if (expectAgent != null && agent != expectAgent) throw const TmspError(TmspError.untrusted);
      final cnonce = b64urlEncode(randomBytes(kNonceBytes));
      String tok;
      if (pair != null) {
        final me = intro.toJson()..remove('t');
        link.send(jsonEncode(
            {'t': 'pair', 'code': pair.code, 'device': deviceId, 'cnonce': cnonce, if (pair.manual) 'manual': true, ...me}));
        var r = await next();
        if (r['t'] == 'asking') {
          // through the relay: the PC's owner looks at this phone's name and the words (the PC waits 120 s)
          if (pair.pairKey != null) onAsking?.call(checkWords(pair.pairKey!, nonce, cnonce));
          r = await next(const Duration(seconds: 130));
        }
        final tokenx = r['tokenx'];
        if (r['t'] != 'paired' || tokenx is! String || r['smac'] is! String) throw const TmspError(TmspError.protocol);
        tok = unmaskToken(tokenx, pair.pairKey ?? kManualPairKey, nonce, cnonce);
        if (!macEquals(computeServerMac(tok, nonce, cnonce), r['smac'] as String)) {
          throw const TmspError(TmspError.untrusted);
        }
      } else {
        tok = token!;
        link.send(jsonEncode({'t': 'auth', 'device': deviceId, 'cnonce': cnonce, 'mac': computeAuthMac(tok, nonce, cnonce)}));
        final r = await next();
        if (r['t'] != 'authed' || r['smac'] is! String) throw const TmspError(TmspError.protocol);
        if (!macEquals(computeServerMac(tok, nonce, cnonce), r['smac'] as String)) {
          throw const TmspError(TmspError.untrusted);
        }
      }
      final s = TmspSession._(link, Channel(deriveSessionKey(tok, nonce, cnonce)), agent, home is String ? home : '', tok, hello);
      s._listen(frames);
      s._send(intro.toJson());
      await s._firstState!.future.timeout(timeout, onTimeout: () => throw const TmspError(TmspError.timeout));
      return s;
    } on TmspError {
      await link.close();
      rethrow;
    } on Object {
      await link.close();
      throw const TmspError(TmspError.protocol);
    }
  }

  void _listen(StreamIterator<String> frames) {
    Future<void> pump() async {
      try {
        while (await frames.moveNext()) {
          if (!_onFrame(frames.current)) break;
        }
      } on Object {
        // closes below
      }
      await close();
    }

    unawaited(pump());
  }

  bool _onFrame(String raw) {
    if (raw.length > kMaxFrameBytes) return false;
    final Map<String, dynamic> m;
    try {
      final j = jsonDecode(_ch.open(jsonDecode(raw) as Map<String, dynamic>));
      if (j is! Map<String, dynamic>) return false;
      m = j;
    } on Object {
      return false; // a bad frame: drop the connection
    }
    switch (m['t']) {
      case 'state':
        _state = Map.of(m)..remove('t');
        _states.add(_state);
        _firstState?.complete();
        _firstState = null;
      case 'ack':
        final o = _out.remove(m['id']);
        final r = m['r'];
        o?.complete(CmdResult(m['ok'] == true, m['err'] as String?, r is Map<String, dynamic> ? r : null));
      case 'event':
        _events.add(m);
      case 'pong':
        _pong?.complete();
        _pong = null;
      default:
        break; // a newer PC: ignore what we don't know
    }
    return true;
  }

  void _send(Map<String, dynamic> m) {
    if (!isOpen) return;
    try {
      _link.send(_ch.seal(jsonEncode(m)));
    } on Object {
      close();
    }
  }

  /// Sends a command and waits for its ack.
  Future<CmdResult> cmd(String action, [Map<String, dynamic> args = const {}, Duration timeout = const Duration(seconds: 40)]) {
    if (!isOpen) return Future.value(const CmdResult(false, TmspError.closed));
    final id = _nextId++;
    final text = jsonEncode({'t': 'cmd', 'id': id, 'a': action, 'v': args});
    if (utf8.encode(text).length > kMaxInnerBytes) return Future.value(const CmdResult(false, 'too_large'));
    final done = Completer<CmdResult>();
    _out[id] = done;
    try {
      _link.send(_ch.seal(text));
    } on Object {
      _out.remove(id);
      close();
      return Future.value(const CmdResult(false, TmspError.closed));
    }
    return done.future.timeout(timeout, onTimeout: () {
      _out.remove(id);
      return const CmdResult(false, TmspError.timeout);
    });
  }

  Future<Duration> ping({Duration timeout = const Duration(seconds: 5)}) async {
    final sw = Stopwatch()..start();
    _pong ??= Completer<void>();
    final p = _pong!;
    _send({'t': 'ping'});
    await p.future.timeout(timeout);
    return sw.elapsed;
  }

  Future<void> close() async {
    if (_done.isCompleted) return;
    _done.complete();
    for (final o in _out.values) {
      if (!o.isCompleted) o.complete(const CmdResult(false, TmspError.closed));
    }
    _out.clear();
    _firstState?.completeError(const TmspError(TmspError.closed));
    _firstState = null;
    await _states.close();
    await _events.close();
    await _link.close();
  }
}
