// The app's one connection to its PC: pairs, reconnects with the stored token, keeps the PC's state (its name, this
// phone's role) and sends commands. The role comes only from the PC; the PC checks it again on every command.
import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../core/link.dart';
import '../core/pair_uri.dart';
import '../core/session.dart';
import '../version.dart';
import 'store.dart';

enum DeckStatus { starting, unpaired, connecting, online, offline, blocked }

class Deck extends ChangeNotifier {
  Deck({DeckStore? store}) : store = store ?? DeckStore();

  final DeckStore store;
  DeckStatus status = DeckStatus.starting;
  SavedPc? pc;
  TmspSession? session;
  String error = '';

  /// Blocked by the PC: still paired, it turns this phone away until then (null = until the PC unblocks it).
  DateTime? blockedUntil;
  Map<String, dynamic> state = const {};
  String _device = '';
  Intro? _intro;
  Timer? _retry;
  int _tries = 0;
  bool _disposed = false;
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _notices = StreamController<String>.broadcast();

  /// The PC's videos (the `library` command), fetched every few seconds while connected; every screen reads these.
  List<Map<String, dynamic>> videos = const [];
  bool loaded = false;

  /// How long a ping to the PC takes (the "Direct · 18 ms" in the top bar); null until measured.
  Duration? rtt;
  DateTime? connectedAt;
  Timer? _poll;
  int _polls = 0;

  /// The phone's own choices.
  ThemeMode themeMode = ThemeMode.system;
  bool resumePlayback = true;
  bool autoNext = true;

  bool get isRemote => state['role'] == 'remote';
  String get pcName => (state['name'] as String?) ?? pc?.name ?? '';
  String get pcVersion => state['version'] is String ? '${state['version']} (${state['build']})' : '';
  Stream<Map<String, dynamic>> get events => _events.stream;

  /// Short notices for a toast: "role:remote", "role:viewer".
  Stream<String> get notices => _notices.stream;

  /// Covers come from a small HTTP server on the PC, under a key made for this connection.
  String coverUrl(String id) => '${state['covers'] ?? ''}${Uri.encodeComponent(id)}';
  /// An album track's sound bands for the visualizer (`<id>:<file index>`); '' when the PC can't send them.
  String bandsUrl(String id) => (state['bands'] as String? ?? '').isEmpty ? '' : '${state['bands']}${Uri.encodeComponent(id)}';

  Future<void> start() async {
    _device = await store.deviceId();
    _intro = await _makeIntro();
    themeMode = switch (await store.pref('theme')) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system };
    resumePlayback = await store.pref('resume') != '0';
    autoNext = await store.pref('next') != '0';
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    pc = await store.pc();
    if (pc == null) {
      _set(DeckStatus.unpaired);
    } else {
      unawaited(connect());
    }
  }

  static Future<Intro> _makeIntro() async {
    final info = DeviceInfoPlugin();
    var name = 'Phone', model = '', os = '', kind = Platform.isIOS ? 'ios' : 'android';
    try {
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        model = a.model;
        // the name set in the phone's settings ("Redmi Note 10 Pro"), not the model code ("2109119DG")
        name = a.name.isNotEmpty ? a.name : '${a.manufacturer} ${a.model}'.trim();
        os = 'Android ${a.version.release}';
      } else if (Platform.isIOS) {
        final i = await info.iosInfo;
        model = i.modelName;
        name = i.name.isNotEmpty ? i.name : i.modelName;
        os = '${i.systemName} ${i.systemVersion}';
      }
    } on Object {
      // a name is only for the PC's list
    }
    return Intro(name: name, kind: kind, app: kAppVersion, build: kAppBuild, model: model, os: os);
  }

  List<Uri> _uris(List<String> hosts, int port) => [for (final h in hosts) Uri(scheme: 'ws', host: h, port: port)];

  /// Pairs with the PC in [info]; on success the PC is saved and this phone is a Viewer.
  Future<String?> pair(PairInfo info) async {
    _retry?.cancel();
    await session?.close();
    _set(DeckStatus.connecting);
    try {
      final link = await WebSocketLink.connectFirst(_uris(info.hosts, info.port));
      final s = await TmspSession.pair(link, info: info, deviceId: _device, intro: _intro!);
      pc = SavedPc(agentId: s.agentId, homeId: s.homeId, name: (s.state['name'] as String?) ?? info.name ?? '',
          hosts: info.hosts, port: info.port, token: s.token);
      await store.savePc(pc!);
      _attach(s);
      return null;
    } on TmspError catch (e) {
      _set(pc == null ? DeckStatus.unpaired : DeckStatus.offline);
      return e.code;
    } on Object {
      _set(pc == null ? DeckStatus.unpaired : DeckStatus.offline);
      return 'unreachable';
    }
  }

  Future<void> connect() async {
    final p = pc;
    if (p == null || _disposed) return;
    _retry?.cancel();
    if (status != DeckStatus.online && status != DeckStatus.blocked) _set(DeckStatus.connecting);
    try {
      TmspSession s;
      try {
        s = await _authAt(p, p.port);
      } on TmspError catch (e) {
        // `untrusted`: another PC (or another copy of the app) answers on that port now
        if (e.code != TmspError.untrusted) rethrow;
        s = await _search(p, e);
      } on Object catch (e) {
        s = await _search(p, e);
      }
      _tries = 0;
      blockedUntil = null;
      _attach(s);
    } on TmspError catch (e) {
      if (e.code == 'blocked') {
        // still paired: keep the token and try again when the block ends (or now and then, for one with no end)
        blockedUntil = e.until > 0 ? DateTime.fromMillisecondsSinceEpoch(e.until * 1000) : null;
        _set(DeckStatus.blocked);
        final left = blockedUntil?.difference(DateTime.now());
        _retry = Timer(left == null || left > const Duration(minutes: 2) ? const Duration(minutes: 2)
            : left + const Duration(seconds: 2), connect);
        return;
      }
      if (e.code == 'auth_failed') {
        // the PC unpaired this phone: forget it (pairing again is the only way back)
        await forget(local: true);
        error = 'unpaired';
        notifyListeners();
        return;
      }
      _offline();
    } on Object {
      _offline();
    }
  }

  Future<TmspSession> _authAt(SavedPc p, int port) async {
    final link = await WebSocketLink.connectFirst(_uris(p.hosts, port));
    return TmspSession.auth(link, agentId: p.agentId, deviceId: _device, token: p.token, intro: _intro!);
  }

  /// The saved port didn't answer: the PC may have moved to another port of its range because another app took
  /// its own. Tries them all at once; only this PC (its agent id and the token) is accepted, and the port it is
  /// found on is saved. Fails with [first] when it is nowhere.
  Future<TmspSession> _search(SavedPc p, Object first) async {
    final ports = [for (var i = 0; i < kPortSpan; i++) if (kDefaultPort + i != p.port) kDefaultPort + i];
    final found = Completer<(TmspSession, int)>();
    var left = ports.length;
    for (final port in ports) {
      _authAt(p, port).then((s) {
        if (found.isCompleted) {
          unawaited(s.close());
        } else {
          found.complete((s, port));
        }
      }, onError: (Object e) {
        // this PC answered (its agent id matched) but turns us away: blocked, or unpaired. That ends the search
        // as the same reply on the saved port would.
        if (e is TmspError && (e.code == 'blocked' || e.code == 'auth_failed') && !found.isCompleted) {
          found.completeError(e);
        } else if (--left == 0 && !found.isCompleted) {
          found.completeError(first);
        }
      });
    }
    final (s, port) = await found.future;
    pc = p.copyWith(port: port);
    await store.savePc(pc!);
    return s;
  }

  void _offline() {
    _set(DeckStatus.offline);
    _tries++;
    final wait = Duration(seconds: _tries < 3 ? 2 : _tries < 8 ? 5 : 15);
    _retry = Timer(wait, connect);
  }

  void _attach(TmspSession s) {
    session = s;
    state = s.state;
    error = '';
    s.states.listen((st) {
      final was = state['role'];
      state = st;
      if (was != null && st['role'] != null && was != st['role']) _notices.add('role:${st['role']}');
      if (pc != null && st['name'] is String && st['name'] != pc!.name) {
        pc = pc!.copyWith(name: st['name'] as String);
        unawaited(store.savePc(pc!));
      }
      notifyListeners();
    });
    s.events.listen(_events.add);
    s.done.then((_) {
      if (identical(session, s)) {
        session = null;
        if (pc != null && !_disposed) _offline();
      }
    });
    connectedAt = DateTime.now();
    _set(DeckStatus.online);
    unawaited(refresh());
    unawaited(_ping());
  }

  Future<void> _tick() async {
    if (status != DeckStatus.online) return;
    await refresh();
    if (_polls++ % 4 == 0) await _ping();
  }

  Future<void> _ping() async {
    final s = session;
    if (s == null || !s.isOpen) return;
    try {
      rtt = await s.ping();
      notifyListeners();
    } on Object {
      // a slow ping only leaves the old number
    }
  }

  /// Fetches the PC's videos again (screens call it after a command, the timer every 3 s).
  Future<void> refresh() async {
    if (status != DeckStatus.online) return;
    final r = await paged('library', 'videos');
    if (!r.ok || _disposed) return;
    videos = (r.r['videos'] as List? ?? []).cast<Map<String, dynamic>>();
    loaded = true;
    notifyListeners();
  }

  Map<String, dynamic>? video(String id) {
    for (final v in videos) {
      if (v['id'] == id) return v;
    }
    return null;
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode = m;
    notifyListeners();
    await store.setPref('theme', switch (m) { ThemeMode.light => 'light', ThemeMode.dark => 'dark', _ => 'system' });
  }

  Future<void> setResume(bool on) async {
    resumePlayback = on;
    notifyListeners();
    await store.setPref('resume', on ? '1' : '0');
  }

  Future<void> setAutoNext(bool on) async {
    autoNext = on;
    notifyListeners();
    await store.setPref('next', on ? '1' : '0');
  }

  /// A command whose answer is a list in pages (`library`, `video`'s episodes: one frame holds 11 KB): asks again
  /// `from` the answer's `next` until it is -1, and gives one answer with the whole list under [key].
  Future<CmdResult> paged(String action, String key, [Map<String, dynamic> args = const {}]) async {
    final rows = <dynamic>[];
    var from = 0;
    Map<String, dynamic> first = const {};
    for (var pages = 0; pages < 200; pages++) {
      final r = await cmd(action, {...args, if (from > 0) 'from': from});
      if (!r.ok) return r;
      if (pages == 0) first = r.r;
      rows.addAll((r.r[key] as List?) ?? const []);
      final next = (r.r['next'] as num?)?.toInt() ?? -1;
      if (next <= from) break;
      from = next;
    }
    return CmdResult(true, null, {...first, key: rows});
  }

  Future<CmdResult> cmd(String action, [Map<String, dynamic> args = const {}]) async {
    final s = session;
    if (s == null || !s.isOpen) return const CmdResult(false, TmspError.closed);
    return s.cmd(action, args);
  }

  /// Forgets the PC on this phone. The PC still lists it until it is unpaired there.
  Future<void> forget({bool local = false}) async {
    _retry?.cancel();
    final s = session;
    session = null;
    await s?.close();
    await store.forgetPc();
    pc = null;
    state = const {};
    videos = const [];
    loaded = false;
    _set(DeckStatus.unpaired);
  }

  void _set(DeckStatus s) {
    status = s;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _poll?.cancel();
    session?.close();
    _events.close();
    _notices.close();
    super.dispose();
  }
}

/// Words for the PC's error codes (pairing and commands).
String errorText(String code) => switch (code) {
      'bad_code' => 'That code is not the one on the PC. Try again.',
      'expired' => 'The code ran out. Open Pair a phone on the PC for a new one.',
      'unreachable' => "Can't reach the PC. Check the phone is on the same Wi-Fi and the app is open on the PC.",
      'untrusted' => "The PC at that address isn't the one you paired with.",
      'scan_required' => 'Scan the QR code on the PC.',
      'not_allowed' => 'Only a Remote can do that. The PC decides who is a Remote.',
      'not_ready' => 'Still getting the start of the video from peers. Try again in a moment.',
      'not_found' => 'That video is not on the PC any more.',
      'timeout' => 'The PC took too long to answer.',
      'closed' => 'Not connected to the PC.',
      'unpaired' => 'The PC unpaired this phone. Pair again to watch.',
      'blocked' => 'The PC has blocked this phone for now.',
      _ => 'Something went wrong ($code).',
    };
