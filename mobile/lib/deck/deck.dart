// The app's connection to its PCs: pairs, reconnects with the stored token, keeps the PC's state (its name, this
// phone's role) and sends commands. The role comes only from the PC; the PC checks it again on every command.
// A phone may be paired with several PCs ("Your PCs", as in PC-WRAP Deck) and is connected to one at a time.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../core/crossfade.dart';
import '../core/link.dart';
import '../core/pair_uri.dart';
import '../core/session.dart';
import '../core/share.dart';
import '../core/sub_style.dart';
import '../version.dart';
import 'p2p.dart';
import 'store.dart';

/// The biggest picture a phone may show in a live room (the PC's live.PIC_MAX).
const kLivePicMax = 6 * 1024;

enum DeckStatus { starting, unpaired, connecting, online, offline, blocked }

class Deck extends ChangeNotifier {
  Deck({DeckStore? store}) : store = store ?? DeckStore();

  final DeckStore store;
  DeckStatus status = DeckStatus.starting;

  /// Every PC this phone is paired with ("Your PCs"); [pc] is the one it is connected to.
  List<SavedPc> pcs = const [];
  SavedPc? pc;

  /// Bumped when the current PC changes (switch, pair, forget): a connect still running for the old one drops its
  /// connection instead of attaching it.
  int _gen = 0;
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

  /// How the phone reaches the PC now: "lan"; from outside the home "p2p" (WebRTC straight to the PC, set up through
  /// the relay: videos play there too, deck/p2p.dart) or "relay" (the library and Remote only, while P2P can't be had).
  String via = 'lan';
  bool get away => via == 'relay';
  RtcPeer? _peer;
  Timer? _p2pTimer;
  bool _p2pNot = false; // the PC has no P2P (before 1.29): stop asking it
  DateTime? connectedAt;
  Timer? _poll;
  int _polls = 0;

  /// The phone's own choices.
  ThemeMode themeMode = ThemeMode.system;
  bool resumePlayback = true;
  bool autoNext = true;

  /// How a playlist plays (the playlist screen and the player set them; kept on the phone): shuffled or in its order,
  /// and what happens at its end ("off" | "all" | "one").
  bool queueShuffle = false;
  String queueRepeat = 'off';

  /// Songs of a playlist fade into each other (pref plCrossfade, on unless switched off). [fadeOk]: this PC keeps
  /// the song that ends readable while the next one starts (`pl.lists` says `keep`); an older PC closes it at once,
  /// so nothing is faded there and the switch is hidden.
  int crossfade = kFadeSeconds; // seconds, 0 = off
  int crossfadeLast = kFadeSeconds; // what the switch goes back to
  bool fadeOk = false;

  /// This phone's own playlists, kept on the PC (pl.* commands): id, name, count, art (cover keys of the first items).
  /// [playlistsOk] is false on a PC from before playlists (it answers unknown_action): the app then hides them.
  List<Map<String, dynamic>> playlists = const [];

  /// The others' playlists (pl.shared: the PC's own, other phones', browsers'), each with `by` = whose it is: to see
  /// and play, never to change. Empty on a PC from before it.
  List<Map<String, dynamic>> sharedLists = const [];
  bool playlistsOk = true;
  int _listPolls = 0;

  /// What the phone asks the PC for (the Quality sheet): "auto" (the PC transcodes, the phone follows its Wi-Fi),
  /// "original" (the file as it is), "1080" / "720" / "480", or "audio" (the sound alone).
  String quality = 'auto';

  /// The sound and subtitle languages picked last (the Sound & subtitles sheet), as the file names them ("tha",
  /// "eng"): the next video starts in them when it has them. slang '' = subtitles off.
  String alang = '', slang = '';

  /// How subtitles look (Subtitle style sheet), and your own presets of it. Sent with `play` too, so a subtitle the PC
  /// draws into the picture looks the same.
  SubStyle subStyle = const SubStyle();
  List<SubPreset> subPresets = const [];

  bool get isRemote => state['role'] == 'remote';

  /// How this phone shows in a live room: its name ('' = the name it paired with), an emoji face ('' = its initial)
  /// and one of 8 colours (live_screen.dart kFaceColors = the PC's Theme.faceColors). Sent with live.join and
  /// live.profile.
  String liveName = '', liveFace = '';
  int liveColor = 0;

  /// This phone's picture in the room: a small JPEG in base64 ('' = none; its emoji or initial shows instead).
  /// It goes with live.profile (not live.join, kept small); others' pictures come once each by key (live.pic).
  String livePic = '';
  Uint8List? _livePicBytes;
  Uint8List? get livePicBytes => livePic.isEmpty ? null : (_livePicBytes ??= base64Decode(livePic));
  final _pics = <String, Uint8List>{};
  final _picAsked = <String>{};

  /// Someone's picture by the key seats, chat and hearts carry: null until it has come (then listeners hear).
  Uint8List? picOf(String key) {
    if (key.isEmpty) return null;
    final got = _pics[key];
    if (got != null || !liveOn || !_picAsked.add(key)) return got;
    unawaited(cmd('live.pic', {'key': key}).then((r) {
      final b = r.ok ? r.r['pic'] : null;
      if (b is String) {
        try {
          _pics[key] = base64Decode(b);
          notifyListeners();
        } on FormatException {
          // not a picture: the face stays
        }
      } else {
        _picAsked.remove(key);
      }
    }));
    return null;
  }

  /// The whole profile with the picture, for live.profile (after joining, and when it changes).
  Map<String, Object> get liveProfileFull => {...liveProfile, 'pic': livePic};

  /// The room's sound off on this phone, and its subtitles (drawn here, in [subStyle]) on or off.
  bool liveMuted = false, liveSubs = true;

  Map<String, Object> get liveProfile => {'name': liveName, 'face': liveFace, 'color': liveColor};

  Future<void> setLiveProfile({String? name, String? face, int? color, String? pic}) async {
    liveName = (name ?? liveName).trim();
    liveFace = face ?? liveFace;
    liveColor = color ?? liveColor;
    if (pic != null && pic != livePic) {
      livePic = pic;
      _livePicBytes = null;
    }
    notifyListeners();
    await store.setPref('liveProfile', jsonEncode(liveProfile));
    await store.setPref('livePic', livePic);
    if (liveOn) unawaited(cmd('live.profile', liveProfileFull));
  }

  Future<void> setLiveMuted(bool v) async {
    liveMuted = v;
    notifyListeners();
    await store.setPref('liveMuted', v ? '1' : '0');
  }

  Future<void> setLiveSubs(bool v) async {
    liveSubs = v;
    notifyListeners();
    await store.setPref('liveSubs', v ? '1' : '0');
  }

  /// The PC's live room as this phone sees it ({} or on: false = none): from the state frame, then its live events.
  Map<String, dynamic> get live => state['live'] is Map ? Map<String, dynamic>.from(state['live'] as Map) : const {};
  bool get liveOn => live['on'] == true;
  String get pcName => (state['name'] as String?) ?? pc?.name ?? '';

  /// The PC's picture and colour, set on the PC like a channel's logo ("" = a PC from before: the app's logo).
  String get pcIcon => _look('icon') ?? pc?.icon ?? '';
  String get pcColor => _look('color') ?? pc?.color ?? '';
  String? _look(String k) => state['look'] is Map ? (state['look'] as Map)[k] as String? : null;
  String get pcVersion => state['version'] is String ? '${state['version']} (${state['build']})' : '';
  Stream<Map<String, dynamic>> get events => _events.stream;

  /// Short notices for a toast: "role:remote", "role:viewer".
  Stream<String> get notices => _notices.stream;

  /// The PC's Link address while this phone is in touch with it ("" = Link is off there: nothing to share by).
  String get shareBase => status == DeckStatus.online ? pc?.share ?? '' : '';

  /// The link to a video of this PC ("" = can't be shared now): opens in this app where it is installed and paired
  /// with the PC, else on the PC's Link page.
  String shareLink(String id, {int track = -1, num t = -1}) =>
      shareBase.isEmpty ? '' : shareUrl(shareBase, id, track: track, t: t);

  /// A share link this phone was sent, waiting for its PC's library (the Shell opens it and sets this back to null).
  ShareTarget? wanted;

  /// A link the phone was asked to open. True = it is a video of a PC this phone is paired with: that PC becomes the
  /// current one and [wanted] says what to open. False = not ours to open (the web page's).
  bool openShared(Uri link) {
    final g = parseShare(link);
    if (g == null) return false;
    final its = pcs.where((p) => shareKey(p.share) == g.key).firstOrNull;
    if (its == null) return false;
    wanted = g;
    // a PC that can't be reached now: the link is not opened out of the blue an hour later
    Timer(const Duration(seconds: 60), () {
      if (identical(wanted, g)) wanted = null;
    });
    if (its.agentId != pc?.agentId) {
      unawaited(select(its.agentId));
    } else {
      notifyListeners();
    }
    return true;
  }

  /// Covers come from a small HTTP server on the PC, under a key made for this connection; on the LAN only ('' from
  /// outside the home: the drawn posters stand in).
  String coverUrl(String id) =>
      (state['covers'] as String? ?? '').isEmpty ? '' : '${state['covers']}${Uri.encodeComponent(id)}';
  /// An album track's sound bands for the visualizer (`<id>:<file index>`); '' when the PC can't send them.
  String bandsUrl(String id) => (state['bands'] as String? ?? '').isEmpty ? '' : '${state['bands']}${Uri.encodeComponent(id)}';

  /// True when the PC cuts small pictures along a video (film_strip.dart): a PC from 1.34, on the LAN or peer to peer.
  bool get stripOk => (state['strip'] as String? ?? '').isNotEmpty;

  /// A sheet of small pictures of a video ([id], or `<id>:<file index>` for an episode): [n] of them, the first at
  /// [at] ms and one every [step] ms after it. Throws when the PC has none (not all of the file is there yet).
  Future<Uint8List> fetchStrip(String id, int at, int step, int n) async {
    final base = state['strip'] as String? ?? '';
    if (base.isEmpty) throw StateError('no strip');
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final rs = await (await c.getUrl(Uri.parse('$base${Uri.encodeComponent(id)}/$at-$step-$n'))).close().timeout(const Duration(seconds: 20));
      if (rs.statusCode != 200) {
        await rs.drain<void>();
        throw StateError('no strip: ${rs.statusCode}');
      }
      final b = BytesBuilder(copy: false);
      await for (final chunk in rs.timeout(const Duration(seconds: 20))) {
        b.add(chunk);
        if (b.length > 1024 * 1024) throw StateError('too big');
      }
      return b.takeBytes();
    } finally {
      c.close(force: true);
    }
  }

  Future<void> start() async {
    _device = await store.deviceId();
    _intro = await _makeIntro();
    themeMode = switch (await store.pref('theme')) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system };
    resumePlayback = await store.pref('resume') != '0';
    autoNext = await store.pref('next') != '0';
    queueShuffle = await store.pref('plShuffle') == '1';
    queueRepeat = switch (await store.pref('plRepeat')) { 'all' => 'all', 'one' => 'one', _ => 'off' };
    crossfade = fadePref(await store.pref('plCrossfade'));
    if (crossfade > 0) crossfadeLast = crossfade;
    quality = await store.pref('quality') ?? 'auto';
    alang = await store.pref('alang') ?? '';
    slang = await store.pref('slang') ?? '';
    subStyle = SubStyle.fromJson(await store.pref('subStyle'));
    subPresets = SubPreset.listFrom(await store.pref('subPresets'));
    try {
      final lp = jsonDecode(await store.pref('liveProfile') ?? '{}');
      if (lp is Map) {
        liveName = lp['name'] is String ? lp['name'] as String : '';
        liveFace = lp['face'] is String ? lp['face'] as String : '';
        liveColor = lp['color'] is int ? lp['color'] as int : 0;
      }
    } on FormatException {
      // kept from an older build: start over
    }
    livePic = await store.pref('livePic') ?? '';
    liveMuted = await store.pref('liveMuted') == '1';
    liveSubs = await store.pref('liveSubs') != '0';
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    pcs = await store.pcs();
    final cur = await store.current();
    pc = pcs.where((p) => p.agentId == cur).firstOrNull ?? pcs.firstOrNull;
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

  /// Opens the LAN, or the relay when the PC is not on this network; the way it went is kept for [_attach].
  String _opened = 'lan';
  Future<FrameLink> _open(List<String> hosts, int port, Uri? relay) async {
    final (link, how) = await openLink(_uris(hosts, port), relay);
    _opened = how;
    return link;
  }

  /// A relay with no PC behind it closes the socket at once: that is "can't reach the PC", not a protocol error.
  static Future<T> _overRelay<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on TmspError catch (e) {
      if (e.code == TmspError.closed || e.code == TmspError.timeout) throw const TmspError('unreachable');
      rethrow;
    }
  }

  /// Pairs with the PC in [info] (a new one, or one paired before: its token is replaced); on success it is saved,
  /// becomes the current PC and this phone is a Viewer there. On failure the app goes back to the PC it had.
  Future<String?> pair(PairInfo info, {void Function(List<String> words)? onAsking}) async {
    _retry?.cancel();
    final gen = ++_gen;
    final old = session;
    session = null;
    await old?.close();
    _set(DeckStatus.connecting);
    try {
      final link = await _open(info.hosts, info.port, info.relayUri);
      final how = _opened;
      final s = await (how == 'relay'
          ? _overRelay(() => TmspSession.pair(link, info: info, deviceId: _device, intro: _intro!, onAsking: onAsking))
          : TmspSession.pair(link, info: info, deviceId: _device, intro: _intro!, onAsking: onAsking));
      _opened = how;
      final look = s.state['look'] is Map ? s.state['look'] as Map : const {};
      final next = _learnRelay(SavedPc(agentId: s.agentId, homeId: s.homeId, name: (s.state['name'] as String?) ?? info.name ?? '',
          hosts: info.hosts, port: info.port, token: s.token, icon: look['icon'] as String? ?? '',
          color: look['color'] as String? ?? '', rid: info.rid ?? '', relay: info.relay ?? ''), s.state);
      if (next.agentId != pc?.agentId) _clear();
      pc = next;
      _tries = 0;
      blockedUntil = null;
      await _keep(next);
      await store.setCurrent(next.agentId);
      if (gen == _gen) {
        _attach(s);
      } else {
        await s.close();
      }
      return null;
    } on TmspError catch (e) {
      _back(gen);
      return e.code;
    } on Object {
      _back(gen);
      return 'unreachable';
    }
  }

  /// A pairing that failed: back to the current PC (if there is one).
  void _back(int gen) {
    if (gen != _gen) return;
    if (pc == null) {
      _set(DeckStatus.unpaired);
    } else {
      unawaited(connect());
    }
  }

  /// Switches to another paired PC: the old connection closes, the new PC's library loads.
  Future<void> select(String agentId) async {
    final next = pcs.where((p) => p.agentId == agentId).firstOrNull;
    if (next == null || next.agentId == pc?.agentId) return;
    _retry?.cancel();
    _gen++;
    final old = session;
    session = null;
    await old?.close();
    pc = next;
    _clear();
    await store.setCurrent(agentId);
    _set(DeckStatus.connecting);
    unawaited(connect());
  }

  /// What belonged to the PC that was current.
  void _clear() {
    state = const {};
    videos = const [];
    loaded = false;
    playlists = const [];
    sharedLists = const [];
    playlistsOk = true;
    fadeOk = false;
    _listPolls = 0;
    rtt = null;
    error = '';
    blockedUntil = null;
    _tries = 0;
  }

  /// Saves [p] into the list of PCs (replacing the one with its agent id).
  Future<void> _keep(SavedPc p) async {
    final i = pcs.indexWhere((x) => x.agentId == p.agentId);
    pcs = [...pcs];
    if (i < 0) {
      pcs.add(p);
    } else {
      pcs[i] = p;
    }
    await store.savePcs(pcs);
  }

  Future<void> connect() async {
    final p = pc;
    if (p == null || _disposed) return;
    _retry?.cancel();
    final gen = _gen;
    if (status != DeckStatus.online && status != DeckStatus.blocked) _set(DeckStatus.connecting);
    try {
      TmspSession s;
      try {
        s = await _authAt(p, p.port);
      } on TmspError catch (e) {
        // `untrusted`: another PC (or another copy of the app) answers on that port now
        if (e.code != TmspError.untrusted) rethrow;
        s = await _search(p, e, gen);
      } on Object catch (e) {
        s = await _search(p, e, gen);
      }
      if (gen != _gen) {
        // the user switched to another PC (or paired one) meanwhile
        await s.close();
        return;
      }
      _tries = 0;
      blockedUntil = null;
      _attach(s);
    } on TmspError catch (e) {
      if (gen != _gen) return;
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
        // the PC unpaired this phone: forget it (pairing again is the only way back); another paired PC takes over
        final name = p.name;
        await forget(local: true);
        error = 'unpaired';
        if (pc != null) _notices.add('unpaired:$name');
        notifyListeners();
        return;
      }
      _offline();
    } on Object {
      if (gen == _gen) _offline();
    }
  }

  /// Dev builds only (--dart-define=TMSP_FORCE_RELAY=true): connect through the relay even at home, to try the way
  /// from outside (relay, then P2P) on the home Wi-Fi.
  static const _forceRelay = bool.fromEnvironment('TMSP_FORCE_RELAY');

  Future<TmspSession> _authAt(SavedPc p, int port, {bool lanOnly = false}) async {
    final relay = lanOnly ? null : relayUriOf(p.rid, p.relay);
    final link = await _open(_forceRelay && relay != null ? const [] : p.hosts, port, relay);
    final how = _opened;
    final s = await (how == 'relay'
        ? _overRelay(() => TmspSession.auth(link, agentId: p.agentId, deviceId: _device, token: p.token, intro: _intro!))
        : TmspSession.auth(link, agentId: p.agentId, deviceId: _device, token: p.token, intro: _intro!));
    _opened = how;
    return s;
  }

  /// The PC tells its relay in its (sealed) state, so a phone paired at home learns the way in from outside; a PC
  /// whose state says how it is reached (1.28+) but names no relay has "Reach from anywhere" off: forget it.
  /// Its Link address comes the same way (`share`; none = Link is off there): share links are made with it.
  SavedPc _learnRelay(SavedPc p, Map<String, dynamic> st) {
    final share = st['share'] is String && shareKey(st['share'] as String).isNotEmpty ? st['share'] as String : '';
    if (share != p.share) p = p.copyWith(share: share);
    final r = st['relay'];
    if (r is Map && r['r'] is String && r['w'] is String && relayUriOf(r['r'] as String, r['w'] as String) != null) {
      return r['r'] == p.rid && r['w'] == p.relay ? p : p.copyWith(rid: r['r'] as String, relay: r['w'] as String);
    }
    if (st.containsKey('via') && !st.containsKey('relay') && p.rid.isNotEmpty) return p.copyWith(rid: '', relay: '');
    return p;
  }

  /// On the relay and a video won't play there: the phone may be home again. Tries the LAN alone and switches to
  /// it when the PC answers; true when it did.
  Future<bool> tryLan() async {
    final p = pc;
    if (p == null || !away) return false;
    final gen = _gen;
    try {
      final s = await _authAt(p, p.port, lanOnly: true);
      if (gen != _gen) {
        await s.close();
        return false;
      }
      final old = session;
      session = null;
      await old?.close();
      _attach(s);
      return true;
    } on Object {
      return false;
    }
  }

  /// The saved port didn't answer: the PC may have moved to another port of its range because another app took
  /// its own. Tries them all at once; only this PC (its agent id and the token) is accepted, and the port it is
  /// found on is saved. Fails with [first] when it is nowhere.
  Future<TmspSession> _search(SavedPc p, Object first, int gen) async {
    final ports = [for (var i = 0; i < kPortSpan; i++) if (kDefaultPort + i != p.port) kDefaultPort + i];
    final found = Completer<(TmspSession, int)>();
    var left = ports.length;
    for (final port in ports) {
      _authAt(p, port, lanOnly: true).then((s) {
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
    final moved = p.copyWith(port: port);
    await _keep(moved);
    if (gen == _gen) pc = moved;
    return s;
  }

  void _offline() {
    _set(DeckStatus.offline);
    _tries++;
    final wait = Duration(seconds: _tries < 3 ? 2 : _tries < 8 ? 5 : 15);
    _retry = Timer(wait, connect);
  }

  /// From the relay, straight to the PC: P2P through the sealed session, then the same sign-in on the new channel.
  /// The relay session closes once the P2P one is up; a P2P session that ends brings the usual reconnect (LAN or
  /// relay, then P2P again). An older PC (no p2p.ice) is left on the relay.
  void _p2pSoon(Duration after) {
    _p2pTimer?.cancel();
    if (_p2pNot || via != 'relay') return;
    _p2pTimer = Timer(after, () => unawaited(_goStraight()));
  }

  Future<bool>? _straight;

  /// One try at a time (the timer, and a video asked for while on the relay); true when the phone is on P2P now.
  Future<bool> _goStraight() => _straight ??= _tryStraight().whenComplete(() => _straight = null);

  Future<bool> _tryStraight() async {
    final s = session, p = pc, gen = _gen;
    if (s == null || p == null || via != 'relay' || _disposed || _p2pNot) return false;
    _p2pTimer?.cancel();
    RtcPeer? peer;
    var switched = false;
    try {
      final ice = await s.cmd('p2p.ice', const {}, const Duration(seconds: 10));
      if (!ice.ok) {
        if (ice.err == 'unknown_action') _p2pNot = true;
        throw StateError('no ice');
      }
      peer = await RtcPeer.create(((ice.r['ice'] as List?) ?? const []).cast<Map<String, dynamic>>());
      final r = await s.cmd('p2p.offer', {'sdp': await peer.offer()}, kP2pSetup);
      if (!r.ok || r.r['sdp'] is! String) throw StateError('no answer');
      final link = await peer.accept(r.r['sdp'] as String);
      final ns = await TmspSession.auth(link, agentId: p.agentId, deviceId: _device, token: p.token, intro: _intro!);
      if (gen != _gen || !identical(session, s) || _disposed) {
        await ns.close();
        throw StateError('switched meanwhile');
      }
      final old = _peer, live = peer;
      _peer = live;
      unawaited(ns.done.then((_) => live.close()));
      unawaited(live.done.then((_) => ns.close()));
      _opened = 'p2p';
      _attach(ns);
      switched = true; // on P2P now: nothing below may close it
      await old?.close();
      await s.close();
      return true;
    } on Object {
      if (switched) return true;
      await peer?.close();
      if (identical(session, s)) _p2pSoon(kP2pAgain);
      return false;
    }
  }

  /// The PC's servers as the P2P tunnel reaches them (http://pc.p2p:… → this phone's loopback).
  T _local<T>(T v) {
    final t = via == 'p2p' ? _peer?.tunnel : null;
    if (t == null) return v;
    Object? fix(Object? o) => switch (o) {
          String s => t.local(s),
          // typed as the frames are (Map<String, dynamic>): an untyped map failed the cast and broke the switch
          Map m => <String, dynamic>{for (final e in m.entries) '${e.key}': fix(e.value)},
          List l => <dynamic>[for (final x in l) fix(x)],
          _ => o,
        };
    return fix(v) as T;
  }

  void _attach(TmspSession s) {
    session = s;
    error = '';
    via = _opened;
    state = _local(s.state);
    _p2pSoon(kP2pFirst);
    if (pc != null) {
      final learnt = _learnRelay(pc!, s.state);
      if (!identical(learnt, pc)) {
        pc = learnt;
        unawaited(_keep(learnt));
      }
    }
    s.states.listen((st) {
      if (!identical(session, s)) return; // a PC switched away from
      st = _local(st);
      final was = state['role'];
      state = st;
      if (was != null && st['role'] != null && was != st['role']) _notices.add('role:${st['role']}');
      if (pc != null && st['name'] is String && st['name'] != pc!.name) {
        pc = pc!.copyWith(name: st['name'] as String);
        unawaited(_keep(pc!));
      }
      final learnt = pc == null ? null : _learnRelay(pc!, st);
      if (learnt != null && !identical(learnt, pc)) {
        pc = learnt;
        unawaited(_keep(learnt));
      }
      final icon = _look('icon'), color = _look('color');
      if (pc != null && icon != null && color != null && (icon != pc!.icon || color != pc!.color)) {
        pc = pc!.copyWith(icon: icon, color: color);
        unawaited(_keep(pc!));
      }
      notifyListeners();
    });
    s.events.listen((e) {
      if (!identical(session, s)) return;
      if (e['e'] == 'live') {
        state = {...state, 'live': {for (final x in e.entries) if (x.key != 't' && x.key != 'e') x.key: x.value}};
        notifyListeners();
      }
      _events.add(e);
    });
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
    // this phone's lists change only from it, the others' now and then: that is enough (a PC without them is asked again every 5 min:
    // it may have been updated)
    if (_listPolls++ % (playlistsOk ? 5 : 100) == 0) unawaited(refreshPlaylists());
  }

  /// Fetches this phone's playlists again (after every change, and now and then with the library).
  Future<void> refreshPlaylists() async {
    if (status != DeckStatus.online) return;
    final was = pc?.agentId;
    final r = await paged('pl.lists', 'lists');
    final theirs = r.ok ? await paged('pl.shared', 'lists') : r;
    if (_disposed || was != pc?.agentId) return; // another PC now: its lists are not these
    if (!r.ok) {
      if (r.err == 'unknown_action') playlistsOk = false; // a PC before playlists
      return;
    }
    playlists = (r.r['lists'] as List? ?? []).cast<Map<String, dynamic>>();
    if (theirs.ok) {
      sharedLists = (theirs.r['lists'] as List? ?? []).cast<Map<String, dynamic>>();
    } else if (theirs.err == 'unknown_action') {
      sharedLists = const []; // a PC from before shared playlists
    }
    fadeOk = ((r.r['keep'] as num?) ?? 0) >= kFadeKeep;
    playlistsOk = true;
    notifyListeners();
  }

  /// A playlist command that changes something (pl.new, pl.rename, pl.delete, pl.add, pl.remove, pl.move): the lists
  /// are read again after it.
  Future<CmdResult> playlistCmd(String action, Map<String, dynamic> args) async {
    final r = await cmd(action, args);
    if (r.ok) unawaited(refreshPlaylists());
    return r;
  }

  /// One playlist with its items (pl.get, every page): r['items'] = [{id, file, title, sub, music, ready, art, length, gone}].
  Future<CmdResult> playlist(String id) => paged('pl.get', 'items', {'id': id});

  Future<void> setQueueShuffle(bool on) async {
    queueShuffle = on;
    notifyListeners();
    await store.setPref('plShuffle', on ? '1' : '0');
  }

  Future<void> setQueueRepeat(String v) async {
    queueRepeat = v;
    notifyListeners();
    await store.setPref('plRepeat', v);
  }

  /// How long songs of a playlist overlap: 0 (off) to [kFadeMax] seconds.
  Future<void> setCrossfade(int seconds) async {
    crossfade = seconds.clamp(0, kFadeMax);
    if (crossfade > 0) crossfadeLast = crossfade;
    notifyListeners();
    await store.setPref('plCrossfade', fadePrefText(crossfade));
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

  Future<void> setQuality(String q) async {
    quality = q;
    notifyListeners();
    await store.setPref('quality', q);
  }

  Future<void> setLangs({String? audio, String? subs}) async {
    if (audio != null) {
      alang = audio;
      await store.setPref('alang', audio);
    }
    if (subs != null) {
      slang = subs;
      await store.setPref('slang', subs);
    }
  }

  Future<void> setSubStyle(SubStyle s) async {
    subStyle = s;
    notifyListeners();
    await store.setPref('subStyle', jsonEncode(s.toJson()));
  }

  /// Keep the style in use as one of your presets (the same name replaces it).
  Future<void> saveSubPreset(String name) async {
    name = name.trim();
    if (name.isEmpty) return;
    subPresets = SubPreset.listFrom(SubPreset.listJson([...subPresets.where((p) => p.name != name), SubPreset(name, subStyle)]));
    notifyListeners();
    await store.setPref('subPresets', SubPreset.listJson(subPresets));
  }

  Future<void> deleteSubPreset(String name) async {
    subPresets = [...subPresets.where((p) => p.name != name)];
    notifyListeners();
    await store.setPref('subPresets', SubPreset.listJson(subPresets));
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
    final r = await s.cmd(action, args);
    // on the relay a video needs the home Wi-Fi or P2P: home again, or straight to the PC now
    if (action == 'play' && r.err == 'away' && (await tryLan() || await _goStraight())) return cmd(action, args);
    return r.ok && via == 'p2p' ? CmdResult(true, null, _local(r.r)) : r;
  }

  /// A Remote adds a .torrent file to the PC's library: sent in pieces that fit a frame (the PC takes 8 MB at most).
  Future<CmdResult> addTorrent(List<int> bytes) async {
    if (bytes.isEmpty) return const CmdResult(false, 'bad_torrent');
    if (bytes.length > kTorrentMax) return const CmdResult(false, 'too_large');
    final up = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    var r = const CmdResult(false, 'bad_torrent');
    for (var at = 0, seq = 0; at < bytes.length; at += kTorrentPart, seq++) {
      final end = at + kTorrentPart < bytes.length ? at + kTorrentPart : bytes.length;
      r = await cmd('addFile', {'up': up, 'seq': seq, 'data': base64.encode(bytes.sublist(at, end)), 'last': end == bytes.length});
      if (!r.ok) return r;
    }
    return r;
  }

  /// Forgets the current PC on this phone (the PC still lists it until it is unpaired there). The next paired PC,
  /// if any, becomes current; with none left the app shows pairing.
  Future<void> forget({bool local = false}) async {
    _retry?.cancel();
    _gen++;
    final s = session;
    session = null;
    await s?.close();
    final gone = pc?.agentId;
    pcs = [for (final p in pcs) if (p.agentId != gone) p];
    await store.savePcs(pcs);
    pc = pcs.firstOrNull;
    _clear();
    await store.setCurrent(pc?.agentId);
    if (pc == null) {
      _set(DeckStatus.unpaired);
    } else {
      _set(DeckStatus.connecting);
      unawaited(connect());
    }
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
    _p2pTimer?.cancel();
    session?.close();
    _peer?.close();
    _events.close();
    _notices.close();
    super.dispose();
  }
}

/// Words for the PC's error codes (pairing and commands).
const kTorrentMax = 8 * 1024 * 1024; // host.py TORRENT_MAX
const kTorrentPart = 6144; // bytes of a .torrent in one frame (11 KB of JSON at most)

String errorText(String code) => switch (code) {
      'not_magnet' || 'empty' => 'That is not a magnet link. It starts with "magnet:".',
      'bad_magnet' => "The PC couldn't read that magnet link.",
      'bad_torrent' => "That file isn't a .torrent the PC can read.",
      'too_large' => 'That .torrent file is too big to send from the phone (8 MB at most).',
      'busy' => 'The PC is already live. End that room first.',
      'off' => 'Link is off on the PC.',
      'too_many' => 'Too many invites are waiting. Cancel one first.',
      'bad_code' => 'That code is not the one on the PC. Try again.',
      'expired' => 'The code ran out. Open Pair a phone on the PC for a new one.',
      'unreachable' => "Can't reach the PC. Check the app is open on the PC, and the phone is on its Wi-Fi or the PC can be reached from anywhere.",
      'untrusted' => "The PC at that address isn't the one you paired with.",
      'scan_required' => 'Scan the QR code on the PC, or open the pairing link.',
      'refused' => 'The PC said no. Ask its owner to pair you again.',
      'away' => "Couldn't reach the PC directly from this network, so videos can't play right now. "
          'The library and Remote still work. Try again in a moment, or on another network.',
      'not_allowed' => 'Only a Remote can do that. The PC decides who is a Remote.',
      'not_ready' => 'Still getting the start of the video from peers. Try again in a moment.',
      'not_found' => 'That video is not on the PC any more.',
      'timeout' => 'The PC took too long to answer.',
      'closed' => 'Not connected to the PC.',
      'unpaired' => 'The PC unpaired this phone. Pair again to watch.',
      'blocked' => 'The PC has blocked this phone for now.',
      'full' => 'No more room: a playlist holds 500 items, and you can keep 50 playlists.',
      'bad_args' => "The PC couldn't do that with this playlist.",
      'unknown_action' => 'The app on the PC is older than this one. Update it there first.',
      _ => 'Something went wrong ($code).',
    };
