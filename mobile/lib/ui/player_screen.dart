// Watching a video from the PC (design 04a). `play` answers with a URL on the PC's LAN address (a random one-time
// path); the PC rushes the pieces the player asks for, so the video plays while it downloads. libmpv (media_kit)
// plays MKV, HEVC and the rest on both Android and iOS. The phone's own watch position goes back to the PC every
// 10 s and when it leaves. Above: the picture with its controls (tap to show or hide; ⤢ for full screen); below:
// the title, how it gets here, Up next (the next episodes of a series, else other videos) and more from the PC.
// Quality (the chip on the picture): Auto and the sizes come through deck/hls_proxy.dart, made by the PC around where
// the phone watches; Original is the file as it is, as before.
// A playlist ([PlayerScreen.queue], core/queue.dart): Next, Previous and the end of a file step through its items,
// whichever videos they are from, in this same player; picking another video, episode or track by hand ends it.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/crossfade.dart';
import '../core/queue.dart';
import '../deck/deck.dart';
import '../deck/film_strip.dart';
import '../deck/hls_proxy.dart';
import '../deck/playback.dart';
import '../deck/spectrum.dart';
import 'cards.dart';
import 'details_screen.dart';
import 'kit.dart';
import 'playlists_screen.dart';
import 'quality_sheet.dart';
import 'sub_style_sheet.dart';
import 'tracks_sheet.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.deck, required this.id, this.episode = -1, this.fromStart = false, this.start = true, this.queue, this.at});
  final Deck deck;
  final String id;
  final int episode;
  final bool fromStart;
  /// Start at this second (a share link's), whatever was watched before.
  final double? at;

  /// false: an album opened from the library: its page shows, and nothing plays until a track or Play is tapped.
  final bool start;

  /// A playlist to play through, standing on the item [id] / [episode] (playlists_screen.dart playQueue).
  final PlayQueue? queue;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  /// The player page that asked the PC to play last. The PC's `stop` ends whatever this phone plays, so a page
  /// that closes after another one has started (a share link opened over an open player: the old page is disposed
  /// once it has slid away) must not send it, or the new page's stream is cut and its picture stays black.
  static _PlayerScreenState? _last;
  late final player = Player();
  late final controller = VideoController(player);
  late final spectrum = Spectrum(player);
  String phase = 'asking'; // idle | asking | waiting | playing | error
  String error = '';
  int episode = -1;
  late String id = widget.id;
  FilmStrip? _film; // small pictures along the video that plays, for the seek bar
  String _filmOf = '';
  bool fromStart = false;
  List<Map<String, dynamic>> eps = const [];
  Timer? _save;
  Timer? _hide;
  int _tries = 0;
  bool controls = true;
  bool full = false;
  bool _seeking = false;
  double _seekTo = 0;
  Duration pos = Duration.zero, dur = Duration.zero, buf = Duration.zero;
  bool playing = false, buffering = false;
  int height = 0;
  final _subs = <StreamSubscription<Object?>>[];
  late String quality = widget.deck.quality; // what this viewing asks for (the Quality sheet)
  HlsProxy? hls; // the transcoded segments, when the PC made them
  double? _startAt; // open again here (a quality that needs a new stream)
  String _original = ''; // "4K", "1080p": the original file, once it played
  // Sound & subtitles (tracks_sheet.dart)
  List<Map<String, dynamic>> _subFiles = const []; // the torrent's subtitle files, from the play answer
  Map<String, dynamic>? _hlsInfo; // Auto / a size: what the PC made (its tracks, the sound and subtitle it used)
  int _aid = 0, _sid = 0; // asked of the PC for Auto / a size: a sound track, a subtitle to burn in (-1 = none)
  String _fileSub = ''; // the subtitle file shown over the picture ('f<k>'), '' none
  late PlayQueue? queue = widget.queue; // the playlist that plays; null once something else was picked by hand
  // Crossfade (core/crossfade.dart): song into song in a playlist. This player always holds the song that is coming;
  // the last seconds of the one that ends play in a player of their own (the tail), from the same address, which the
  // PC keeps open a little longer (`play`'s `keep`).
  String _url = ''; // what the player has open (the original file's address)
  Player? _tail;
  bool _tailReady = false, _tailGoing = false;
  StreamSubscription<Duration>? _tailSub;
  Timer? _tailTimer, _inTimer;
  bool _fadeIn = false; // the next song starts silent and comes up
  int _keep = 0; // the next `play` asks the PC to keep what played readable this long

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    episode = widget.episode;
    fromStart = widget.fromStart;
    _startAt = widget.at;
    _subs.addAll([
      player.stream.position.listen((p) {
        _fadeTick(p);
        if (p.inMilliseconds ~/ 250 != pos.inMilliseconds ~/ 250) setState(() => pos = p);
      }),
      player.stream.duration.listen((d) {
        setState(() => dur = d);
        _nowPlaying();
      }),
      player.stream.buffer.listen((b) => setState(() => buf = b)),
      player.stream.playing.listen((p) {
        setState(() => playing = p);
        _arm();
      }),
      player.stream.buffering.listen((b) => setState(() => buffering = b)),
      player.stream.height.listen((h) => setState(() {
            height = h ?? 0;
            if (hls == null && height > 0) _original = _quality;
          })),
      player.stream.completed.listen((c) {
        if (c) _ended();
      }),
    ]);
    if (widget.start) {
      _start();
    } else {
      phase = 'idle';
      _loadEpisodes();
    }
  }

  /// The next or the previous episode (or track), from the notification, the lock screen or a headset.
  void _step(int by) {
    if (!mounted) return;
    _fadeCancel(); // a step by hand is a plain one
    if (queue != null) return _queueStep(by);
    final i = eps.indexWhere((e) => e['index'] == episode);
    if (i < 0 || i + by < 0 || i + by >= eps.length) {
      if (by < 0) player.seek(Duration.zero);
      return;
    }
    _switch(id, (eps[i + by]['index'] as num).toInt());
  }

  /// A step through the playlist: the next or the previous item that can play (gone ones are stepped over). At its
  /// end nothing happens (Previous at the first item starts it again). [ended]: the file ended by itself, so Repeat
  /// one plays it again.
  void _queueStep(int by, {bool ended = false, bool fade = false}) {
    final q = queue;
    if (q == null || !mounted) return;
    if (ended && deck.queueRepeat == 'one') {
      _switch(id, episode, keep: true, restart: true);
      return;
    }
    final was = q.pos;
    final to = q.move(by, deck.queueRepeat);
    if (to < 0) return; // the list is over: what played stays on the page
    if (to == was) {
      // the same item: a list of one going round, or Previous at the first
      if (ended) {
        _switch(id, episode, keep: true, restart: true);
      } else {
        player.seek(Duration.zero);
      }
      return;
    }
    _switch(q.now.id, q.now.file, keep: true, restart: _same(q.now), fade: fade);
  }

  /// A row of the playing playlist was picked.
  void _queueJump(int index) {
    final q = queue;
    if (q == null || !q.jump(index)) return;
    _fadeCancel();
    _switch(q.now.id, q.now.file, keep: true, restart: _same(q.now));
  }

  /// The item is the file that plays now (the same song twice in a list).
  bool _same(QueueItem it) => it.id == id && (it.file < 0 || it.file == episode);

  bool _canStep(int by) => (queue?.peek(by, deck.queueRepeat) ?? -1) >= 0;

  // -- crossfade ------------------------------------------------------------------------------------------------------
  /// The song that plays may fade into the next: a playlist, a song after a song (not Repeat one, not the same item
  /// again), the original file playing, and a PC that keeps the ending song readable.
  bool get _canFade {
    final q = queue;
    if (q == null || deck.crossfade <= 0 || !deck.fadeOk || deck.queueRepeat == 'one') return false;
    if (phase != 'playing' || !playing || hls != null || _url.isEmpty || _fadeIn) return false;
    if (!q.now.music || !_same(q.now)) return false;
    final to = q.peek(1, deck.queueRepeat);
    return to >= 0 && to != q.pos && q.items[q.order[to]].music;
  }

  /// Called with every position of the player: opens the tail a few seconds before the fade, and begins the fade.
  void _fadeTick(Duration p) {
    if (_tailGoing) return;
    final at = p.inMilliseconds / 1000, d = dur.inMilliseconds / 1000;
    final secs = deck.crossfade;
    final stage = _canFade ? fadeStage(at, d, secs) : FadeStage.none;
    switch (stage) {
      case FadeStage.prepare:
        if (_tail == null) {
          _tailSecs = secs;
          _tailOpen(fadeStart(d, secs));
        } else if (_tailSecs != secs) {
          _tailDrop(); // the length was changed while it waited: opened again at the new place
        }
      case FadeStage.go:
        if (_tail != null && _tailReady && _tailSecs == secs) {
          _fadeGo();
        } else if (_tail == null) {
          return; // nothing was opened in time: the song ends as it is
        }
      case FadeStage.none || FadeStage.late:
        _tailDrop(); // paused, a seek away, or something else plays
    }
  }

  /// The ending song's own player: the same file, paused where the fade begins. Sound only, and not the one the
  /// system's media controls know.
  Future<void> _tailOpen(double start) async {
    final t = Player();
    _tail = t;
    _tailReady = false;
    try {
      final np = t.platform as NativePlayer;
      await np.setProperty('vid', 'no');
      await np.setProperty('sid', 'no');
      await np.setProperty('start', start.toStringAsFixed(3));
      final aid = player.state.track.audio.id;
      if (aid != 'auto' && aid != 'no') await np.setProperty('aid', aid);
      await t.setVolume(player.state.volume);
      _tailSub = t.stream.duration.listen((d) {
        if (d > Duration.zero && identical(_tail, t)) _tailReady = true;
      });
      await t.open(Media(_url), play: false);
    } catch (_) {
      if (identical(_tail, t)) _tailDrop();
    }
  }

  void _tailDrop() {
    final t = _tail;
    if (t == null) return;
    _tail = null;
    _tailReady = _tailGoing = false;
    _tailSub?.cancel();
    _tailSub = null;
    _tailTimer?.cancel();
    _tailTimer = null;
    unawaited(t.dispose());
  }

  /// The fade: the tail sounds on and goes down while the playlist steps on; the next song comes up in [_start].
  void _fadeGo() {
    final t = _tail;
    if (t == null) return;
    _tailGoing = true;
    final secs = _fadeSecs = _tailSecs;
    final full = player.state.volume;
    final clock = Stopwatch()..start();
    unawaited(t.play());
    unawaited(player.setVolume(0)); // the same seconds would sound twice until the next song is open
    _tailTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      final s = clock.elapsedMilliseconds / 1000;
      if (s >= secs || !identical(_tail, t)) {
        if (identical(_tail, t)) _tailDrop();
        return;
      }
      unawaited(t.setVolume(mpvVolume(gainOut(s, secs), full)));
    });
    _fadeIn = true;
    _fadeFull = full;
    _keep = fadeKeep(secs);
    final was = queue?.pos;
    _queueStep(1, ended: true, fade: true);
    if (queue?.pos == was) _fadeCancel(); // nowhere to go after all
  }

  double _fadeFull = 100;
  int _tailSecs = kFadeSeconds, _fadeSecs = kFadeSeconds; // the length the tail was opened for / this fade runs at

  /// The next song is open: up from silence along the other quarter sine.
  void _fadeUp() {
    final clock = Stopwatch()..start();
    _inTimer?.cancel();
    _inTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      final s = clock.elapsedMilliseconds / 1000;
      if (s >= _fadeSecs) return _fadeDone();
      unawaited(player.setVolume(mpvVolume(gainIn(s, _fadeSecs), _fadeFull)));
    });
  }

  /// The player back at its own volume, whatever the fade was doing.
  void _fadeDone() {
    _inTimer?.cancel();
    _inTimer = null;
    if (_fadeIn) unawaited(player.setVolume(_fadeFull));
    _fadeIn = false;
    _keep = 0;
  }

  /// A step by hand, a pick, an error, the page closing: no fade is left half done.
  void _fadeCancel() {
    _tailDrop();
    _fadeDone();
  }

  /// Tell the system what plays (its notification and lock screen): an album track's title and artist, else the video.
  void _nowPlaying() {
    if (!mounted) return;
    final v = deck.video(id) ?? const <String, dynamic>{};
    final ep = eps.where((e) => e['index'] == episode).firstOrNull;
    final track = v['music'] == true && ep != null && ((ep['title'] as String?) ?? '').isNotEmpty;
    // an album track shows its own cover (as in the list): an album without a folder cover had none at all
    final art = v['music'] == true && ep != null ? trackCoverOf(deck, id, ep) : '';
    Playback.it?.show(
      id: '$id:$episode',
      title: track ? ep['title'] as String : ep != null && eps.length > 1 ? '${titleOf(v)} · ${ep['no']}' : titleOf(v),
      artist: track ? ep['artist'] as String? ?? '' : deck.pcName,
      album: titleOf(v),
      cover: art.isNotEmpty ? art : coverOf(deck, v),
      length: dur,
    );
  }

  /// How much of an episode this phone has watched: 0..1, 1 once it was watched to the end.
  double _watched(Map<String, dynamic> e) {
    final m = (e['me'] as Map?)?.cast<String, dynamic>() ?? const {};
    if (m['w'] == true) return 1;
    final p = ((m['p'] as num?) ?? 0).toDouble(), d = ((m['d'] as num?) ?? 0).toDouble();
    return d > 0 ? (p / d).clamp(0, 1).toDouble() : 0;
  }

  Future<void> _loadEpisodes() async {
    final r = await deck.paged('video', 'list', {'id': id});
    if (mounted && r.ok) setState(() => eps = ((r.r['list'] as List?) ?? const []).cast<Map<String, dynamic>>());
    _nowPlaying();
  }

  Future<void> _start() async {
    Playback.it?.attach(player, next: () => _step(1), previous: () => _step(-1));
    _last = this;
    setState(() => phase = 'asking');
    unawaited(_loadEpisodes());
    final q = quality;
    final keep = _keep;
    _keep = 0; // once: asking again (not_ready) would close the song that fades out anyway
    final r = await deck.cmd('play', {
      'id': id,
      if (episode >= 0) 'episode': episode,
      if (keep > 0) 'keep': keep,
      if (q != 'original') 'quality': q,
      if (_aid > 0) 'audio': _aid,
      if (_sid != 0) 'sub': _sid,
      if (deck.alang.isNotEmpty) 'alang': deck.alang,
      if (deck.slang.isNotEmpty) 'slang': deck.slang,
      'style': deck.subStyle.toJson(),       // a subtitle the PC draws into the picture looks like the phone's own
    });
    if (!mounted) return;
    if (!r.ok) {
      if (r.err == 'not_ready' && _tries++ < 6) {
        // the PC is still getting the start and the end of the file from peers
        setState(() => phase = 'waiting');
        Timer(const Duration(seconds: 2), () {
          if (mounted) _start();
        });
        return;
      }
      _fadeDone();
      setState(() {
        phase = 'error';
        error = errorText(r.err ?? '');
      });
      return;
    }
    episode = (r.r['episode'] as int?) ?? episode;
    final at = _startAt;
    _startAt = null;
    final resume = at ?? (r.r['resume'] as num?)?.toDouble() ?? 0;
    await _closeHls();
    var url = r.r['url'] as String;
    final info = r.r['hls'] as Map<String, dynamic>?;
    _subFiles = ((r.r['subFiles'] as List?) ?? const []).cast<Map<String, dynamic>>();
    _hlsInfo = q != 'original' ? info : null;
    if (info != null && q != 'original') {
      final px = await HlsProxy.start(info, q);
      if (!mounted) {
        await px.close();
        return;
      }
      px.playerBuffer = () => (player.state.buffer - player.state.position).inMilliseconds / 1000;
      px.level.addListener(_onLevel);
      hls = px;
      url = px.url;
      // keep the player's own cache short: the PC makes each second it reads ahead, and a seek throws it away
      await (player.platform as NativePlayer).setProperty('cache-secs', '30');
    }
    // the original file: the phone's player picks the sound and subtitles in the languages liked last
    final np = player.platform as NativePlayer;
    await np.setProperty('alang', deck.alang);
    await np.setProperty('slang', deck.slang);
    _url = info != null && q != 'original' ? '' : url;
    // where to begin: a share link's second, else where this phone stopped
    final begin = at != null ? at > 1 : resume > 5 && deck.resumePlayback && !fromStart;
    final to = Duration(milliseconds: (resume * 1000).round());
    // The file as it is begins there by mpv's own `start`. A seek sent when the length came was lost on a series'
    // MKV (a share link's episode began at 0), and a length that came before `open` returned was never heard of.
    final direct = hls == null;
    await player.open(Media(url, start: begin && direct ? to : null), play: true);
    if (_fadeIn) _fadeUp();
    _nowPlaying();
    unawaited(_fileSubAfterOpen());
    if (deck.video(id)?['music'] == true) spectrum.load(deck.bandsUrl('$id:$episode'), onMissing: _loadEpisodes);
    if (begin && !direct) {
      // HLS: seek once the playlist is open
      if (player.state.duration > Duration.zero) {
        unawaited(player.seek(to));
      } else {
        late StreamSubscription<Duration> sub;
        sub = player.stream.duration.listen((d) {
          if (d > Duration.zero) {
            player.seek(to);
            sub.cancel();
          }
        });
      }
    }
    setState(() => phase = 'playing');
    _save?.cancel();
    _save = Timer.periodic(const Duration(seconds: 10), (_) => _report());
  }

  Future<void> _report() async {
    final p = player.state.position.inMilliseconds / 1000;
    final d = player.state.duration.inMilliseconds / 1000;
    if (d <= 0) return;
    await deck.cmd('position', {'id': id, if (episode >= 0) 'episode': episode, 'position': p, 'duration': d});
  }

  /// A subtitle file over the picture once the video is open: the one picked this viewing (it survives a new stream),
  /// else one in the language liked when the video shows no subtitle of its own.
  Future<void> _fileSubAfterOpen() async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted || phase != 'playing') return;
    if (_fileSub.isNotEmpty) {
      await _showFile(_fileSub);
      return;
    }
    if (deck.slang.isEmpty || _subFiles.isEmpty) return;
    final burned = ((_hlsInfo?['sid'] as num?) ?? 0) > 0;
    final own = player.state.track.subtitle.id;
    if (burned || (_hlsInfo == null && own != 'no' && own != 'auto')) return;
    final want = langName(deck.slang);
    final f = _subFiles.where((f) => langName(fileLang(f['name'] as String? ?? '')) == want).firstOrNull;
    if (f != null) await _showFile('f${f['k']}');
  }

  Future<void> _showFile(String key) async {
    final f = _subFiles.where((f) => 'f${f['k']}' == key).firstOrNull;
    if (f == null) return;
    final name = f['name'] as String? ?? '';
    await player.setSubtitleTrack(SubtitleTrack.uri(f['url'] as String, title: name, language: fileLang(name)));
    if (mounted) setState(() => _fileSub = key);
  }

  /// The Sound & subtitles sheet (the CC button on the picture).
  Future<void> _pickTracks() async {
    final info = _hlsInfo;
    final audio = <TrackPick>[];
    final subs = <TrackPick>[const TrackPick('off', 'Off', '')];
    var aOn = '', sOn = 'off';
    final fileNames = {for (final f in _subFiles) f['name'] as String? ?? ''};
    if (info != null) {
      final tr = (info['tracks'] as Map?)?.cast<String, dynamic>() ?? const {};
      final as = ((tr['audio'] as List?) ?? const []).cast<Map<String, dynamic>>();
      for (final (i, a) in as.indexed) {
        audio.add(trackPick('a${a['id']}', no: i + 1, title: a['title'] as String? ?? '', lang: a['lang'] as String? ?? '',
            codec: a['codec'] as String? ?? '', channels: (a['channels'] as num?)?.toInt() ?? 0));
      }
      final aid = (info['aid'] as num?)?.toInt() ?? 0;
      aOn = aid > 0 ? 'a$aid' : 'a${(as.where((a) => a['default'] == true).firstOrNull ?? as.firstOrNull)?['id']}';
      for (final (i, x) in ((tr['subs'] as List?) ?? const []).cast<Map<String, dynamic>>().indexed) {
        subs.add(trackPick('t${x['id']}', no: i + 1, title: x['title'] as String? ?? '', lang: x['lang'] as String? ?? '',
            codec: x['codec'] as String? ?? '', forced: x['forced'] == true));
      }
      final sid = (info['sid'] as num?)?.toInt() ?? 0;
      if (sid > 0) sOn = 't$sid';
    } else {
      final tracks = player.state.tracks;
      for (final (i, a) in tracks.audio.where((a) => a.id != 'auto' && a.id != 'no').indexed) {
        audio.add(trackPick('a${a.id}', no: i + 1, title: a.title ?? '', lang: a.language ?? '', codec: a.codec ?? '', channels: a.channelscount ?? 0));
      }
      aOn = 'a${player.state.track.audio.id}';
      final own = tracks.subtitle.where((x) => x.id != 'auto' && x.id != 'no' && !x.uri && !fileNames.contains(x.title));
      for (final (i, x) in own.indexed) {
        subs.add(trackPick('t${x.id}', no: i + 1, title: x.title ?? '', lang: x.language ?? '', codec: x.codec ?? ''));
      }
      final cur = player.state.track.subtitle;
      if (own.any((x) => x.id == cur.id)) sOn = 't${cur.id}';
    }
    for (final f in _subFiles) {
      final name = f['name'] as String? ?? '';
      final lang = fileLang(name);
      subs.add(TrackPick('f${f['k']}', lang.isNotEmpty ? langName(lang) : name, lang.isNotEmpty ? 'file · $name' : 'file', lang: lang));
    }
    if (_fileSub.isNotEmpty) sOn = _fileSub;
    final k = await showTracksSheet(context, audio: audio.length > 1 ? audio : const [], subs: subs, audioOn: aOn, subOn: sOn, burned: info != null);
    if (k == null || !mounted || (k == aOn) || (k == sOn)) return;
    if (k == 'style') {
      final was = deck.subStyle;
      await showSubStyleSheet(context, deck);
      // a subtitle the PC draws into the picture changes only when it makes the picture again
      if (mounted && info != null && phase == 'playing' && ((info['sid'] as num?) ?? 0) > 0 && !was.same(deck.subStyle)) await _reopen();
      return;
    }
    final pick = [...audio, ...subs].firstWhere((p) => p.key == k);
    final restart = info != null && phase == 'playing';
    if (k.startsWith('a')) {
      unawaited(deck.setLangs(audio: pick.lang));
      if (restart) {
        _aid = int.parse(k.substring(1));
        return _reopen();
      }
      final a = player.state.tracks.audio.where((a) => a.id == k.substring(1)).firstOrNull;
      if (a != null) await player.setAudioTrack(a);
      return;
    }
    unawaited(deck.setLangs(subs: k == 'off' ? '' : pick.lang));
    final burnedNow = ((info?['sid'] as num?) ?? 0) > 0;
    if (k.startsWith('f')) {
      if (restart && burnedNow) {
        _sid = -1;
        _fileSub = k;
        return _reopen();
      }
      return _showFile(k);
    }
    setState(() => _fileSub = '');
    if (k == 'off') {
      if (restart && burnedNow) {
        _sid = -1;
        return _reopen();
      }
      await player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    if (restart) {
      _sid = int.parse(k.substring(1));
      await player.setSubtitleTrack(SubtitleTrack.no());
      return _reopen();
    }
    final x = player.state.tracks.subtitle.where((x) => x.id == k.substring(1)).firstOrNull;
    if (x != null) await player.setSubtitleTrack(x);
  }

  /// A new stream from the PC where the video is now (another sound track or subtitle for Auto / a size).
  Future<void> _reopen() async {
    _startAt = player.state.position.inMilliseconds / 1000;
    await player.stop();
    _tries = 0;
    await _start();
  }

  void _onLevel() {
    if (mounted) setState(() {});
  }

  Future<void> _closeHls() async {
    final px = hls;
    hls = null;
    px?.level.removeListener(_onLevel);
    await px?.close();
  }

  /// The Quality sheet. Between Auto and the sizes the proxy switches from the next segment on; the original file
  /// or the sound alone need a new stream from the PC, opened again where the video is.
  Future<void> _pickQuality() async {
    final q = await showQualitySheet(context, current: quality, levels: hls?.levels, now: _playing, original: _original);
    if (q == null || q == quality || !mounted) return;
    final was = quality;
    setState(() => quality = q);
    unawaited(deck.setQuality(q));
    final px = hls;
    if (px != null && q != 'original' && q != 'audio' && was != 'audio' && px.levels.any((l) => l.id == q || q == 'auto')) {
      px.quality = q;
      return;
    }
    if (phase != 'playing') return;
    await _reopen();
  }

  /// The level on screen now: the player reads ~30 s ahead, so not the last segment fetched.
  HlsLevel? get _playing => hls?.levelAt(pos.inMilliseconds / 1000);

  /// The chip on the picture: "Auto · 720p" (what is on screen), the size picked ("480p", from the next segment on),
  /// "Audio only", or what the original file is.
  String get _chip {
    final px = hls;
    if (px == null) return _quality;
    final l = _playing;
    if (quality == 'auto') return l == null ? 'Auto' : 'Auto · ${l.name}';
    return px.levels.where((x) => x.id == quality).firstOrNull?.name ?? l?.name ?? quality;
  }

  /// Another episode or video in this same player.
  /// [keep]: a step of the playlist; without it the pick was made by hand and the playlist is over.
  /// [restart]: from its start, whatever this phone's watch position is.
  /// [fade]: a crossfade's step ([_fadeGo]); any other switch ends a fade that was on its way.
  Future<void> _switch(String newId, int newEpisode, {bool keep = false, bool restart = false, bool fade = false}) async {
    if (!fade) _fadeCancel();
    _url = '';
    if (fade) {
      unawaited(_report()); // the next song must not wait for it
    } else {
      await _report();
    }
    await player.stop();
    spectrum.stop();
    final other = newId != id;
    setState(() {
      if (!keep) queue = null;
      id = newId;
      episode = newEpisode;
      fromStart = restart;
      _tries = 0;
      _aid = _sid = 0;
      _fileSub = '';
      _subFiles = const [];
      pos = dur = buf = Duration.zero;
      if (other) eps = const []; // another video: its episodes are asked for again
    });
    await _start();
  }

  void _ended() {
    unawaited(_report());
    if (queue != null) return _queueStep(1, ended: true); // a playlist always plays on
    if (!deck.autoNext) return;
    final i = eps.indexWhere((e) => e['index'] == episode);
    if (i >= 0 && i + 1 < eps.length) _switch(id, (eps[i + 1]['index'] as num).toInt());
  }

  /// Hide the controls 3 s after the last touch while playing.
  void _arm() {
    _hide?.cancel();
    if (!playing) return;
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && playing && !_seeking) setState(() => controls = false);
    });
  }

  void _poke() {
    setState(() => controls = true);
    _arm();
  }

  Future<void> _full(bool on) async {
    setState(() => full = on);
    if (on) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      await SystemChrome.setPreferredOrientations([]);
    }
  }

  /// The pictures along what plays now: made once per video (or episode) and length; null for music, for a PC
  /// that cuts none (older, or reached through the relay) and until the length is known.
  FilmStrip? _filmFor(Duration total) {
    final key = episode >= 0 ? '$id:$episode' : id;
    final want = total > Duration.zero && deck.stripOk && deck.video(id)?['music'] != true ? '$key|${total.inSeconds}' : '';
    if (want != _filmOf) {
      _filmOf = want;
      final old = _film;
      _film = want.isEmpty ? null : FilmStrip(total: total, fetch: (at, step, n) => deck.fetchStrip(key, at, step, n));
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose()); // still on screen this frame
    }
    return _film;
  }

  @override
  void dispose() {
    _save?.cancel();
    _hide?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    final p = player.state.position.inMilliseconds / 1000;
    final d = player.state.duration.inMilliseconds / 1000;
    if (d > 0) deck.cmd('position', {'id': id, if (episode >= 0) 'episode': episode, 'position': p, 'duration': d});
    final mine = _last == null || identical(_last, this); // another page plays now: its `play` took this stream's place
    if (mine) _last = null;
    if (phase != 'idle' && mine) deck.cmd('stop', {'id': id}); // the PC closes the stream (and pauses the video again if it was)
    Playback.it?.detach(player);
    _film?.dispose();
    _tailDrop();
    _inTimer?.cancel();
    unawaited(_closeHls());
    spectrum.dispose();
    player.dispose();
    if (full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([]);
    }
    super.dispose();
  }

  String get _quality => height >= 2000 ? '4K' : height > 0 ? '${height}p' : 'Original';

  /// The sound alone (an album, or Audio only): the poster stays on the stage.
  bool get _soundOnly => deck.video(id)?['music'] == true || (hls != null && quality == 'audio');

  /// Share what plays: this episode or track, at this second (a link to the PC's Link page, or into this app).
  void _share(BuildContext c) => shareVideo(c, deck, id,
      track: eps.length > 1 ? episode : -1, t: phase == 'playing' ? pos.inMilliseconds / 1000 : -1);

  Widget _stage({required bool fullScreen}) {
    final total = dur.inMilliseconds / 1000;
    final now = _seeking ? _seekTo : pos.inMilliseconds / 1000;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => controls ? setState(() => controls = false) : _poke(),
      onDoubleTapDown: (d) {
        final w = context.size?.width ?? 1;
        player.seek(pos + Duration(seconds: d.localPosition.dx < w / 2 ? -10 : 10));
        _poke();
      },
      child: ColoredBox(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          // an album has no picture: its art stays on the stage while the sound plays
          if (_soundOnly) Poster(id: id, cover: coverOf(deck, deck.video(id) ?? const {}), music: deck.video(id)?['music'] == true),
          if (phase == 'playing')
            Video(
                controller: controller,
                controls: NoVideoControls,
                // play on with the screen off or in another app (Playback keeps the service up): media_kit pauses by default
                pauseUponEnteringBackgroundMode: false,
                // subtitles are drawn by SubtitleOverlay below, in the phone's subtitle style
                subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false),
                fill: _soundOnly ? Colors.transparent : Colors.black)
          else if (deck.video(id)?['music'] != true)
            Opacity(opacity: .55, child: Poster(id: id, cover: coverOf(deck, deck.video(id) ?? const {}))),
          if (phase == 'playing' && !_soundOnly)
            ListenableBuilder(listenable: deck, builder: (_, _) => SubtitleOverlay(player: player, style: deck.subStyle)),
          if (phase != 'playing' || buffering)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (phase != 'error') const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                  if (phase != 'playing') ...[
                    const SizedBox(height: 12),
                    Text(
                      phase == 'error'
                          ? error
                          : phase == 'waiting'
                              ? 'Getting the start of the video from peers…'
                              : 'Asking ${deck.pcName}…',
                      textAlign: TextAlign.center,
                      style: tx(13, w: 600, color: Colors.white, height: 1.4),
                    ),
                  ],
                  if (phase == 'error') ...[
                    const SizedBox(height: 12),
                    Btn('Try again', kind: 'grad', height: 38, size: 13, onTap: () {
                      _tries = 0;
                      _start();
                    }),
                  ],
                ]),
              ),
            ),
          IgnorePointer(
            ignoring: !controls,
            child: AnimatedOpacity(
              opacity: controls || phase != 'playing' ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              child: Stack(fit: StackFit.expand, children: [
                const DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x8C000000), Colors.transparent, Colors.transparent, Color(0xBF000000)],
                            stops: [0, .3, .58, 1]))),
                Positioned(
                  left: 8,
                  top: 6,
                  child: Tap(
                    onTap: () => fullScreen ? _full(false) : Navigator.of(context).pop(),
                    label: fullScreen ? 'Leave full screen' : 'Back',
                    child: const SizedBox(width: 44, height: 44, child: Center(child: Ico('chevD', size: 22, color: Colors.white, stroke: 2.2))),
                  ),
                ),
                if (phase == 'playing' && !_soundOnly)
                  Positioned(
                    right: 12,
                    top: 48,
                    child: Tap(
                      onTap: _pickTracks,
                      label: 'Sound & subtitles',
                      child: Pill(_fileSub.isNotEmpty || ((_hlsInfo?['sid'] as num?) ?? 0) > 0 || (_hlsInfo == null && !['no', 'auto'].contains(player.state.track.subtitle.id)) ? 'CC on' : 'CC',
                          icon: 'cc', bg: const Color(0x59000000), border: const Color(0x33FFFFFF), ink: Colors.white, height: 30, size: 12, w: 800),
                    ),
                  ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: Tap(
                    onTap: _pickQuality,
                    label: 'Quality',
                    child: Pill(_chip, icon: 'tune', bg: const Color(0x59000000), border: const Color(0x33FFFFFF), ink: Colors.white, height: 30, size: 12, w: 800),
                  ),
                ),
                if (phase == 'playing')
                  Center(
                    child: SizedBox(
                      width: 224,
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Tap(
                            onTap: () {
                              player.seek(pos - const Duration(seconds: 10));
                              _poke();
                            },
                            label: 'Back 10 seconds',
                            child: const SizedBox(width: 48, height: 48, child: Center(child: Ico('back10', size: 26, color: Colors.white)))),
                        Tap(
                          onTap: () {
                            player.playOrPause();
                            _poke();
                          },
                          label: playing ? 'Pause' : 'Play',
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                                color: const Color(0x29FFFFFF), shape: BoxShape.circle, border: Border.all(color: const Color(0x40FFFFFF))),
                            child: Center(child: Ico(playing ? 'pause' : 'play', size: 26, color: Colors.white)),
                          ),
                        ),
                        Tap(
                            onTap: () {
                              player.seek(pos + const Duration(seconds: 10));
                              _poke();
                            },
                            label: 'Forward 10 seconds',
                            child: const SizedBox(width: 48, height: 48, child: Center(child: Ico('fwd10', size: 26, color: Colors.white)))),
                      ]),
                    ),
                  ),
                if (phase == 'playing')
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: fullScreen ? 14 : 2,
                    // the line and the pictures over it span the whole width; full screen sits in the row of times
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                          _Scrub(
                            film: _filmFor(dur),
                            peek: _seeking ? _seekTo : null,
                            value: total > 0 ? now / total : 0,
                            buffered: total > 0 ? buf.inMilliseconds / 1000 / total : 0,
                            onStart: (f) => setState(() {
                              _seeking = true;
                              _seekTo = f * total;
                            }),
                            onMove: (f) => setState(() => _seekTo = f * total),
                            onEnd: (f) {
                              player.seek(Duration(milliseconds: (f * total * 1000).round()));
                              setState(() => _seeking = false);
                              _arm();
                            },
                          ),
                          Row(children: [
                            Text(clock(now), style: mono(11.5, color: const Color(0xE6FFFFFF))),
                            const Spacer(),
                            Text(clock(total), style: mono(11.5, color: const Color(0xE6FFFFFF))),
                            Tap(
                                onTap: () => _full(!fullScreen),
                                label: fullScreen ? 'Leave full screen' : 'Full screen',
                                child: const SizedBox(
                                    width: 38,
                                    height: 34,
                                    child: Align(alignment: Alignment.centerRight, child: Ico('full', size: 18, color: Colors.white)))),
                          ]),
                    ]),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  /// The playing playlist's items in the order they play; a tap plays that one.
  Widget _queueList(PlayQueue q, EdgeInsets padding, {bool shrink = false}) => ListView.builder(
        padding: padding,
        shrinkWrap: shrink,
        physics: shrink ? const NeverScrollableScrollPhysics() : null,
        itemCount: q.order.length,
        itemBuilder: (_, k) {
          final at = q.order[k];
          final here = k == q.pos;
          return QueueRow(
            deck: deck,
            item: q.items[at],
            now: here,
            onTap: q.items[at].gone
                ? null
                : here
                    ? (phase == 'playing' ? player.playOrPause : null)
                    : () => _queueJump(at),
          );
        },
      );

  /// The playlist under a video's head: its name and "3 of 12", Previous / Next, Shuffle and Repeat; a tap on the
  /// name opens its items.
  Widget _queueBar(BuildContext context, PlayQueue q) {
    final t = Tok.of(context);
    Widget stepBtn(String icon, String label, int by) {
      final ok = _canStep(by);
      return Tap(
          onTap: ok ? () => _step(by) : null,
          label: label,
          child: SizedBox(width: 38, height: 38, child: Center(child: Ico(icon, size: 19, color: ok ? t.text : t.dim.withValues(alpha: .4)))));
    }

    return Glass(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      child: Row(children: [
        Expanded(
          child: Tap(
            onTap: () => showDeckSheet<void>(
                context,
                (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(q.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: sora(22, color: Tok.of(ctx).text)),
                      const SizedBox(height: 10),
                      CrossfadeStepper(deck: deck, bottom: 10),
                      // the sheet scrolls as a whole; a tap closes it and plays that item
                      ListView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: q.order.length,
                        itemBuilder: (_, k) {
                          final at = q.order[k];
                          return QueueRow(
                              deck: deck,
                              item: q.items[at],
                              now: k == q.pos,
                              onTap: q.items[at].gone || k == q.pos
                                  ? null
                                  : () {
                                      Navigator.of(ctx).pop();
                                      _queueJump(at);
                                    });
                        },
                      ),
                    ])),
            label: 'Playlist',
            child: Row(children: [
              Ico('playlist', size: 17, color: t.accentInk),
              const SizedBox(width: 9),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(q.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(13, w: 700, color: t.text)),
                  Text('${q.no} of ${q.count}', style: tx(11, color: t.dim)),
                ]),
              ),
            ]),
          ),
        ),
        stepBtn('prev', 'Previous in the playlist', -1),
        stepBtn('next', 'Next in the playlist', 1),
        const SizedBox(width: 4),
        QueueModes(deck: deck, compact: true, onShuffle: (on) => setState(() => q.shuffle(on))),
      ]),
    );
  }

  /// An album: no picture to show, so a compact head (the track's cover, its title, the controls) stays put and the
  /// album's tracks scroll under it; a tap on one plays it.
  Widget _musicPage(BuildContext context, Map<String, dynamic> v, Map<String, dynamic>? ep, String title, String sub) {
    final t = Tok.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final total = dur.inMilliseconds / 1000;
    final now = _seeking ? _seekTo : pos.inMilliseconds / 1000;
    final cover = ep != null && ep['art'] == true ? trackCoverOf(deck, id, ep) : coverOf(deck, v);
    final i = eps.indexWhere((e) => e['index'] == episode);
    final q = queue;
    Widget round(String icon, String label, VoidCallback? onTap, {double size = 44, double iconSize = 22}) => Tap(
        onTap: onTap,
        label: label,
        child: SizedBox(
            width: size, height: size, child: Center(child: Ico(icon, size: iconSize, color: onTap == null ? t.dim.withValues(alpha: .4) : t.text))));
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        Column(children: [
          Stack(children: [
            Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: top + 400,
                child: FadeHero(height: top + 400, fadeFrom: .45, child: Poster(id: id, cover: cover, music: true, blur: 10))),
            Padding(
              padding: EdgeInsets.fromLTRB(16, top + 4, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  RoundBtn('chevD', overPicture: true, label: 'Back', onTap: () => Navigator.of(context).pop()),
                  const Spacer(),
                  if (deck.shareBase.isNotEmpty) ...[
                    Builder(builder: (c) => RoundBtn('share', overPicture: true, label: 'Share', onTap: () => _share(c))),
                    const SizedBox(width: 8),
                  ],
                  // the album on the PC (size, peers; a Remote stops or starts it there)
                  RoundBtn('info', overPicture: true, label: 'Details',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailsScreen(deck: deck, id: id)))),
                  const SizedBox(width: 8),
                  Pill(phase == 'idle' ? 'On ${deck.pcName}' : phase == 'playing' ? (buffering ? 'Loading…' : 'Original') : phase == 'error' ? 'Problem' : 'Asking the PC…',
                      icon: 'audio', bg: const Color(0x59000000), border: const Color(0x33FFFFFF), ink: Colors.white, height: 30, size: 12, w: 700),
                ]),
                const SizedBox(height: 10),
                Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0x2EFFFFFF)),
                      boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, 10))],
                    ),
                    child: Poster(id: id, cover: cover, music: true, radius: 15),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (q != null)
                        Text('${q.name} · ${q.no} of ${q.count}', maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(10.5, w: 800, color: t.accentInk))
                      else if (ep != null)
                        Text('Track ${ep['no']} of ${eps.length}', style: tx(10.5, w: 800, color: t.accentInk)),
                      const SizedBox(height: 4),
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: sora(16, color: t.text, height: 1.15)),
                      const SizedBox(height: 4),
                      Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: tx(11, color: t.dim, height: 1.3)),
                      if (ep?['sound'] is Map) ...[const SizedBox(height: 8), _SoundTags((ep!['sound'] as Map).cast<String, dynamic>())],
                    ]),
                  ),
                ]),
                const SizedBox(height: 14),
                if (phase == 'error')
                  Row(children: [
                    Expanded(child: Text(error, style: tx(12.5, w: 600, color: t.text))),
                    Btn('Try again', kind: 'grad', height: 34, size: 12.5, onTap: () {
                      _tries = 0;
                      _start();
                    }),
                  ])
                else
                  // the sound's spectrum behind the line and the buttons
                  Stack(children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ListenableBuilder(
                          listenable: spectrum,
                          builder: (_, _) => CustomPaint(painter: _SpectrumPainter(spectrum.levels, playing)),
                        ),
                      ),
                    ),
                    Column(children: [
                  _Scrub(
                    value: total > 0 ? now / total : 0,
                    buffered: total > 0 ? buf.inMilliseconds / 1000 / total : 0,
                    onStart: (f) => setState(() {
                      _seeking = true;
                      _seekTo = f * total;
                    }),
                    onMove: (f) => setState(() => _seekTo = f * total),
                    onEnd: (f) {
                      player.seek(Duration(milliseconds: (f * total * 1000).round()));
                      setState(() => _seeking = false);
                    },
                  ),
                  Row(children: [
                    Text(clock(now), style: mono(11, color: t.dim)),
                    const Spacer(),
                    Text(clock(total), style: mono(11, color: t.dim)),
                  ]),
                  const SizedBox(height: 2),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    round('prev', 'Previous track', (q != null ? _canStep(-1) : i > 0) ? () => _step(-1) : null),
                    round('back10', 'Back 10 seconds', phase == 'playing' ? () => player.seek(pos - const Duration(seconds: 10)) : null),
                    Tap(
                      onTap: phase == 'idle' ? _start : phase == 'playing' ? player.playOrPause : null,
                      label: playing ? 'Pause' : 'Play',
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: const BoxDecoration(gradient: kGrad, shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: Color(0x40788CE6), blurRadius: 18, offset: Offset(0, 6))]),
                        child: Center(
                            child: phase == 'idle' || (phase == 'playing' && !buffering)
                                ? Ico(playing ? 'pause' : 'play', size: 24, color: kInk)
                                : const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: kInk))),
                      ),
                    ),
                    round('fwd10', 'Forward 10 seconds', phase == 'playing' ? () => player.seek(pos + const Duration(seconds: 10)) : null),
                    round('next', 'Next track', (q != null ? _canStep(1) : i >= 0 && i + 1 < eps.length) ? () => _step(1) : null),
                  ]),
                    ]),
                  ]),
                const SizedBox(height: 12),
                Row(children: [
                  if (q != null) ...[
                    Ico('playlist', size: 17, color: t.accentInk),
                    const SizedBox(width: 7),
                    Expanded(child: Text(q.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: sora(16, color: t.text))),
                    const SizedBox(width: 8),
                    QueueModes(deck: deck, compact: true, onShuffle: (on) => setState(() => q.shuffle(on))),
                  ] else ...[
                    Text('Tracks', style: sora(16, color: t.text)),
                    const Spacer(),
                    _RouteMini(deck: deck),
                  ],
                ]),
                if (q != null) CrossfadeStepper(deck: deck, top: 8),
                const SizedBox(height: 6),
              ]),
            ),
          ]),
          Expanded(
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black], stops: [0, .03])
                  .createShader(r),
              blendMode: BlendMode.dstIn,
              // a playlist plays: its items, in the order they play, in place of the album's tracks
              child: q != null
                  ? _queueList(q, const EdgeInsets.fromLTRB(8, 6, 8, 40))
                  : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 40),
                itemCount: eps.length,
                itemBuilder: (_, k) => _TrackRow(
                  deck: deck,
                  id: id,
                  e: eps[k],
                  album: titleOf(v),
                  now: eps[k]['index'] == episode,
                  playing: playing,
                  onAdd: () => showAddToPlaylist(context, deck, id: id, file: (eps[k]['index'] as num).toInt(), label: epName(eps[k])),
                  onTap: () => eps[k]['index'] == episode && phase == 'playing'
                      ? player.playOrPause()
                      : _switch(id, (eps[k]['index'] as num).toInt()),
                ),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (full) {
      // Back leaves full screen first, not the video
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _full(false);
        },
        child: Scaffold(backgroundColor: Colors.black, body: _stage(fullScreen: true)),
      );
    }
    final t = Tok.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final v = deck.video(id) ?? const <String, dynamic>{};
        final ep = eps.where((e) => e['index'] == episode).firstOrNull;
        final music = v['music'] == true;
        final track = music && ep != null && ((ep['title'] as String?) ?? '').isNotEmpty;
        // an album track: its own title, then the artist and the album; else the video (and the episode's number)
        final title = track ? ep['title'] as String : ep != null && eps.length > 1 ? '${titleOf(v)} · ${ep['no']}' : titleOf(v);
        final sub = track ? [ep['artist'] as String? ?? '', titleOf(v)].where((s) => s.isNotEmpty).join(' · ') : ep?['name'] as String? ?? '';
        final nextVideos = deck.videos.where((o) => o['id'] != id && o['state'] == 'ready').take(6).toList();
        if (music) return _musicPage(context, v, ep, title, sub);
        // the title, the chips and how the video gets here
        final head = Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text(title, style: sora(22, color: t.text, height: 1.1))),
              if (deck.shareBase.isNotEmpty) ...[
                const SizedBox(width: 10),
                Builder(builder: (c) => RoundBtn('share', label: 'Share', onTap: () => _share(c))),
              ],
            ]),
            if (ep != null && (eps.length > 1 || track)) ...[
              const SizedBox(height: 3),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, color: t.dim)),
            ],
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in chipsOf(v)) Pill(c, height: 22, size: 10.5, ink: t.dim, bg: t.glass, border: t.line),
            ]),
            const SizedBox(height: 12),
            _RouteCard(
              deck: deck,
              big: hls == null ? _quality : mbps((_playing ?? hls!.levels.first).bps),
              small: hls == null ? 'Original file' : _chip,
            ),
            if (queue != null) ...[const SizedBox(height: 10), _queueBar(context, queue!)],
          ]),
        );
        return Scaffold(
          body: Stack(children: [
            // the picture's colours behind the page
            Positioned(
              left: -60,
              right: -60,
              top: -40,
              height: 520,
              child: Opacity(
                opacity: t.ambient,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 50, sigmaY: 50),
                  child: Poster(id: id, cover: coverOf(deck, v), music: v['music'] == true),
                ),
              ),
            ),
            // a series: the picture, its head and the route stay put and only the episodes scroll, like an album's tracks
            if (eps.length > 1)
              Column(children: [
                Container(height: top, color: Colors.black),
                SizedBox(height: width * 9 / 16, child: _stage(fullScreen: false)),
                head,
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(children: [
                    Text('Episodes', style: sora(16, color: t.text)),
                    const Spacer(),
                    Text('${eps.where((e) => _watched(e) >= 1).length} of ${eps.length} watched', style: tx(11.5, color: t.dim)),
                  ]),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                        begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black], stops: [0, .03])
                        .createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 40),
                      itemCount: eps.length,
                      itemBuilder: (_, k) => _TrackRow(
                        deck: deck,
                        id: id,
                        e: eps[k],
                        album: titleOf(v),
                        now: eps[k]['index'] == episode,
                        playing: playing,
                        cover: coverOf(deck, v),
                        watched: _watched(eps[k]),
                        onAdd: () => showAddToPlaylist(context, deck, id: id, file: (eps[k]['index'] as num).toInt(), label: '${titleOf(v)} · ${epName(eps[k])}'),
                        onTap: () => eps[k]['index'] == episode && phase == 'playing'
                            ? player.playOrPause()
                            : _switch(id, (eps[k]['index'] as num).toInt()),
                      ),
                    ),
                  ),
                ),
              ])
            else
            ListView(padding: EdgeInsets.zero, children: [
              Container(height: top, color: Colors.black),
              SizedBox(height: width * 9 / 16, child: _stage(fullScreen: false)),
              head,
              if (nextVideos.isNotEmpty) ...[
                const SizedBox(height: 14),
                SectionHead('Up next', trailing: 'ready on the PC', pad: 20),
                const SizedBox(height: 10),
                TileRow(gap: 10, pad: 20, children: [
                    for (final o in nextVideos)
                      _NextTile(
                        deck: deck,
                        id: o['id'] as String,
                        cover: coverOf(deck, o),
                        title: titleOf(o),
                        status: VState.of(context, o).label,
                        ready: true,
                        onTap: () => _switch(o['id'] as String, -1),
                      ),
                ]),
              ],
              const SizedBox(height: 40),
            ]),
            // the status bar keeps its black strip: the page scrolled under the clock and the battery
            Positioned(left: 0, right: 0, top: 0, height: top, child: const ColoredBox(color: Colors.black)),
          ]),
        );
      },
    );
  }
}

/// One row of the album on the player: its cover, title and artist; the one playing is lit, a tap plays another.
class _TrackRow extends StatelessWidget {
  const _TrackRow(
      {required this.deck, required this.id, required this.e, required this.album, required this.now, required this.playing, required this.onTap, this.onAdd, this.cover, this.watched = 0});
  final Deck deck;
  final String id, album;
  final Map<String, dynamic> e;
  final bool now, playing;
  final VoidCallback onTap;
  /// Add to playlist: this track or episode alone.
  final VoidCallback? onAdd;
  /// An episode of a series (not an album track): the show's picture with the episode's number on it.
  final String? cover;
  /// An episode: how much of it this phone has watched (a bar under its number; 1 = a tick).
  final double watched;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final p = ((e['progress'] as num?) ?? 0).toDouble();
    final name = e['name'] as String? ?? '';
    // an episode from a PC before 1.22.0 has no title: its SxxEyy from the file name
    final se = cover != null ? RegExp(r'S\d{1,2}E\d{1,3}', caseSensitive: false).firstMatch(name)?.group(0)?.toUpperCase() : null;
    final title = ((e['title'] as String?) ?? '').isNotEmpty ? e['title'] as String : se ?? name;
    final artist = (e['artist'] as String?) ?? '';
    // an episode with its own picture (a frame the PC took of it): a wide still, its number in a corner
    final still = cover != null && e['art'] == true;
    return Tap(
      onTap: onTap,
      label: title,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: EdgeInsets.fromLTRB(8, 7, onAdd != null ? 2 : 10, 7),
        decoration: BoxDecoration(
          color: now ? t.tile : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: now ? t.line : Colors.transparent),
        ),
        child: Row(children: [
          SizedBox(
            width: cover == null ? 44 : 76,
            height: 44,
            child: Stack(fit: StackFit.expand, children: [
              if (cover == null)
                Poster(id: id, cover: trackCoverOf(deck, id, e), music: true, radius: 9)
              else ...[
                Poster(id: id, cover: still ? trackCoverOf(deck, id, e) : cover!, radius: 9),
                if (still)
                  Positioned(
                    left: 4,
                    top: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0xA6000000), borderRadius: BorderRadius.circular(5)),
                      child: Text('${e['no']}', style: sora(10.5, color: Colors.white)),
                    ),
                  )
                else
                  DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(9)),
                    child: Center(child: Text('${e['no']}', style: sora(16, color: Colors.white))),
                  ),
                if (watched > 0 && watched < 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 3,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(9)),
                      child: LinearProgressIndicator(value: watched, backgroundColor: const Color(0x73000000), color: Colors.white, minHeight: 3),
                    ),
                  ),
              ],
              if (now)
                DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0x47000000), borderRadius: BorderRadius.circular(9)),
                  child: Center(child: playing ? const _NowBars() : const Ico('play', size: 16, color: Color(0xD9FFFFFF))),
                ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(13.5, w: 700, color: now ? t.accentInk : t.text)),
              const SizedBox(height: 2),
              Text(artist.isNotEmpty ? artist : album, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: t.dim)),
            ]),
          ),
          const SizedBox(width: 8),
          if (p < 1)
            Text('${(p * 100).floor()}%', style: mono(11, color: t.dim))
          else if (cover != null && watched >= 1)
            Ico('check', size: 15, color: t.green)
          else if (cover == null)
            Text('${e['no']}', style: mono(11, color: t.dim)),
          if (onAdd != null)
            Tap(
                onTap: onAdd,
                label: 'Add to playlist',
                child: SizedBox(width: 34, height: 40, child: Center(child: Ico('playlist', size: 16, color: t.dim)))),
        ]),
      ),
    );
  }
}

/// What the sound is, as small tags under the track's title: codec, bit rate, rate, depth, channels; lossless and
/// hi-res ones get a lit tag first.
class _SoundTags extends StatelessWidget {
  const _SoundTags(this.s);
  final Map<String, dynamic> s;

  @override
  Widget build(BuildContext context) {
    final codec = (s['codec'] as String? ?? '').toUpperCase();
    final rate = (s['rate'] as num?)?.toInt() ?? 0, bits = (s['bits'] as num?)?.toInt() ?? 0;
    final ch = (s['channels'] as num?)?.toInt() ?? 0, kbps = (s['bitrate'] as num?)?.toInt() ?? 0;
    final lossless = const {'FLAC', 'WAV', 'ALAC', 'APE', 'AIFF', 'WV', 'DSF', 'DFF'}.contains(codec);
    final hiRes = lossless && (bits > 16 || rate > 48000);
    String khz(int r) => r % 1000 == 0 ? '${r ~/ 1000} kHz' : '${(r / 1000).toStringAsFixed(1)} kHz';
    final tags = [
      if (codec.isNotEmpty) codec,
      if (kbps > 0) '$kbps kb/s',
      if (rate > 0) khz(rate),
      if (bits > 0) '$bits-bit',
      if (ch == 1) 'Mono' else if (ch == 2) 'Stereo' else if (ch > 2) '$ch ch',
    ];
    Widget tag(String text, {bool lit = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            gradient: lit ? kGrad : null,
            color: lit ? null : const Color(0x33000000),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: lit ? const Color(0x40FFFFFF) : const Color(0x26FFFFFF)),
          ),
          child: Text(text, style: mono(9.5, w: lit ? 800 : 600, color: lit ? kInk : const Color(0xD9FFFFFF))),
        );
    return Wrap(spacing: 4, runSpacing: 4, children: [
      if (hiRes) tag('Hi-Res', lit: true) else if (lossless) tag('Lossless', lit: true),
      for (final s in tags) tag(s),
    ]);
  }
}

/// Three bars that bounce on the playing track's cover.
class _NowBars extends StatefulWidget {
  const _NowBars();

  @override
  State<_NowBars> createState() => _NowBarsState();
}

class _NowBarsState extends State<_NowBars> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 16,
        height: 14,
        child: AnimatedBuilder(animation: a, builder: (_, _) => CustomPaint(painter: _NowBarsPainter(a.value))),
      );
}

class _NowBarsPainter extends CustomPainter {
  _NowBarsPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xD9FFFFFF)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final h = .3 + .7 * (.5 + .5 * math.sin((t + i * .29) * 2 * math.pi * (i == 1 ? 2 : 1)));
      final x = 2.5 + i * 5.5;
      canvas.drawLine(Offset(x, size.height - 1.5), Offset(x, size.height - 1.5 - (size.height - 3) * h), p);
    }
  }

  @override
  bool shouldRepaint(_NowBarsPainter old) => old.t != t;
}

/// The spectrum: 16 bands mirrored from the middle (bass in the centre), soft bars in the brand's colours that rise
/// from the bottom of the controls; dimmer while paused.
class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter(this.levels, this.playing);
  final List<double> levels;
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final n = levels.length;
    final bars = n * 2;
    final gap = 3.0;
    final w = (size.width - gap * (bars - 1)) / bars;
    final shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter,
            colors: [Color(0x009B8CF2), Color(0x669B8CF2), Color(0x808FD6E3)], stops: [0, .45, 1])
        .createShader(Offset.zero & size);
    final paint = Paint()..shader = shader;
    final a = playing ? 1.0 : .45;
    for (var k = 0; k < bars; k++) {
      final band = k < n ? n - 1 - k : k - n; // bass in the middle, treble at the edges
      final h = math.max(2.0, levels[band] * a * size.height * .95);
      final x = k * (w + gap);
      canvas.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTWH(x, size.height - h, w, h), topLeft: Radius.circular(w / 2), topRight: Radius.circular(w / 2)),
          paint);
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) => true;
}

/// The progress line: played (the gradient), buffered (light), and a knob you drag.
class _Scrub extends StatelessWidget {
  const _Scrub(
      {required this.value, required this.buffered, required this.onStart, required this.onMove, required this.onEnd, this.film, this.peek});
  final double value, buffered;
  final ValueChanged<double> onStart, onMove, onEnd;

  /// Small pictures along the video (null: none): a strip over the line, and while a finger drags ([peek], the
  /// second it is at) the picture of that moment over the knob.
  final FilmStrip? film;
  final double? peek;

  @override
  Widget build(BuildContext context) {
    final s = film;
    if (s == null) return _line(context, null);
    return ListenableBuilder(listenable: s, builder: (context, _) => _line(context, s.ready ? s : null));
  }

  Widget _line(BuildContext context, FilmStrip? film) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        double f(Offset o) => (o.dx / w).clamp(0.0, 1.0);
        final v = value.clamp(0.0, 1.0);
        final at = peek;
        if (film != null) {
          const stripH = 30.0, peekW = 132.0;
          final peekH = peekW / film.aspect;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => onStart(f(d.localPosition)),
            onHorizontalDragUpdate: (d) => onMove(f(d.localPosition)),
            onHorizontalDragEnd: (_) => onEnd(v),
            onTapUp: (d) => onEnd(f(d.localPosition)),
            child: Stack(clipBehavior: Clip.none, children: [
              Column(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(height: stripH, width: w, child: CustomPaint(painter: _FilmPainter(film, v))),
                ),
                const SizedBox(height: 4),
                _bar(w, v),
              ]),
              if (at != null)
                Positioned(
                  left: (v * w - peekW / 2).clamp(0.0, math.max(0.0, w - peekW)),
                  bottom: stripH + 4 + 22 + 6,
                  child: Container(
                    width: peekW,
                    decoration: BoxDecoration(
                        color: const Color(0xE6101218),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0x52FFFFFF)),
                        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))]),
                    clipBehavior: Clip.antiAlias,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                          width: peekW,
                          height: peekH,
                          child: CustomPaint(painter: _TilePainter(film.near(Duration(milliseconds: (at * 1000).round()))))),
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(clock(at), style: mono(12, color: Colors.white))),
                    ]),
                  ),
                ),
            ]),
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => onStart(f(d.localPosition)),
          onHorizontalDragUpdate: (d) => onMove(f(d.localPosition)),
          onHorizontalDragEnd: (_) => onEnd(v),
          onTapUp: (d) => onEnd(f(d.localPosition)),
          child: _bar(w, v),
        );
      });

  Widget _bar(double w, double v) => SizedBox(
            height: 22,
            child: Stack(alignment: Alignment.centerLeft, clipBehavior: Clip.none, children: [
              Container(height: 4, decoration: BoxDecoration(color: const Color(0x38FFFFFF), borderRadius: BorderRadius.circular(2))),
              FractionallySizedBox(
                  widthFactor: buffered.clamp(0.0, 1.0),
                  child: Container(height: 4, decoration: BoxDecoration(color: const Color(0x6BFFFFFF), borderRadius: BorderRadius.circular(2)))),
              FractionallySizedBox(
                  widthFactor: v,
                  child: Container(height: 4, decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(2)))),
              Positioned(
                left: v * w - 7,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x409B8CF2), spreadRadius: 5)]),
                ),
              ),
            ]),
          );
}

/// The strip over the seek bar: as many pictures of the whole video as fit, dim after where it plays, a line there.
class _FilmPainter extends CustomPainter {
  _FilmPainter(this.film, this.at);
  final FilmStrip film;
  final double at;

  @override
  void paint(Canvas canvas, Size size) {
    final slots = math.max(1, (size.width / (size.height * film.aspect)).round());
    final w = size.width / slots;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B0C12));
    for (var k = 0; k < slots; k++) {
      final tile = film.wide((k + 0.5) / slots);
      if (tile == null) continue;
      canvas.drawImageRect(tile.image, tile.src, Rect.fromLTWH(k * w, 0, w + 0.5, size.height), paint);
    }
    final x = at * size.width;
    canvas.drawRect(Rect.fromLTRB(x, 0, size.width, size.height), Paint()..color = const Color(0x4D000000));
    canvas.drawRect(Rect.fromLTWH((x - 1).clamp(0.0, size.width - 2), 0, 2, size.height), Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_FilmPainter old) => true;
}

/// One picture of a sheet, filling its box.
class _TilePainter extends CustomPainter {
  _TilePainter(this.tile);
  final StripTile? tile;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B0C12));
    final t = tile;
    if (t != null) canvas.drawImageRect(t.image, t.src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_TilePainter old) => true;
}

/// How the video gets here: the PC, a moving line, this phone; on your Wi-Fi or peer to peer, how long a ping takes.
class _RouteCard extends StatefulWidget {
  const _RouteCard({required this.deck, required this.big, required this.small});
  final Deck deck;
  final String big; // "4.1 Mb/s", or what the original is ("4K")
  final String small; // "Auto · 720p", "Original file"

  @override
  State<_RouteCard> createState() => _RouteCardState();
}

class _RouteCardState extends State<_RouteCard> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))..repeat();

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ms = widget.deck.rtt?.inMilliseconds;
    return Glass(
      radius: 20,
      shadow: true,
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Row(children: [
          Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(12)),
              child: const Center(child: Ico('pc', size: 20, color: kInk))),
          Expanded(
            child: SizedBox(
              height: 20,
              child: AnimatedBuilder(animation: a, builder: (_, _) => CustomPaint(painter: _Flow(a.value, t.track, t.accentInk))),
            ),
          ),
          Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(12)),
              child: Center(child: Ico('phone', size: 20, color: t.text))),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Direct from your PC', style: tx(13, w: 700, color: t.text)),
              // P2P: straight to the PC from wherever this phone is (the home Wi-Fi or not, it can't tell)
              Text('${widget.deck.via == 'p2p' ? 'Peer to peer' : 'On your Wi-Fi'}${ms == null ? '' : ' · $ms ms'}',
                  style: tx(11, color: t.dim)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(widget.big, style: sora(16, color: t.text)),
            Text(widget.small, style: tx(11, w: 700, color: t.dim)),
          ]),
        ]),
      ]),
    );
  }
}

/// The route card made small, for the album's head: the PC, the moving line, this phone, and how it gets here.
class _RouteMini extends StatefulWidget {
  const _RouteMini({required this.deck});
  final Deck deck;

  @override
  State<_RouteMini> createState() => _RouteMiniState();
}

class _RouteMiniState extends State<_RouteMini> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))..repeat();

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ms = widget.deck.rtt?.inMilliseconds;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
      decoration: BoxDecoration(color: t.glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(8)),
            child: const Center(child: Ico('pc', size: 13, color: kInk))),
        SizedBox(
            width: 44,
            height: 12,
            child: AnimatedBuilder(animation: a, builder: (_, _) => CustomPaint(painter: _Flow(a.value, t.track, t.accentInk, thin: true)))),
        Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(8)),
            child: Center(child: Ico('phone', size: 13, color: t.text))),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('${widget.deck.via == 'p2p' ? 'P2P' : 'Direct'}${ms == null ? '' : ' · $ms ms'}',
              style: tx(11, w: 700, color: t.text, height: 1.15)),
          Text(widget.deck.via == 'p2p' ? 'Peer to peer · original' : 'Wi-Fi · original',
              style: tx(9.5, color: t.dim, height: 1.15)),
        ]),
      ]),
    );
  }
}

class _Flow extends CustomPainter {
  _Flow(this.t, this.track, this.ink, {this.thin = false});
  final double t;
  final Color track, ink;
  final bool thin;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final p = Paint()
      ..strokeWidth = thin ? 2 : 3
      ..strokeCap = StrokeCap.round;
    final pad = thin ? 4.0 : 6.0, step = thin ? 8.0 : 12.0, dash = thin ? 3.0 : 4.0;
    canvas.drawLine(Offset(pad, y), Offset(size.width - pad, y), p..color = track);
    p.color = ink;
    for (var x = pad + step * t; x < size.width - pad - 2; x += step) {
      canvas.drawLine(Offset(x, y), Offset(x + dash, y), p);
    }
  }

  @override
  bool shouldRepaint(_Flow o) => o.t != t;
}

class _NextTile extends StatelessWidget {
  const _NextTile(
      {required this.deck, required this.id, required this.cover, required this.title, required this.status, required this.ready, required this.onTap});
  final Deck deck;
  final String id, cover, title, status;
  final bool ready;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Tap(
      onTap: onTap,
      label: title,
      child: SizedBox(
        width: 120,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, height: 68, child: Poster(id: id, cover: cover, radius: 11)),
          const SizedBox(height: 5),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, w: 700, color: t.text)),
          Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(10.5, w: 600, color: ready ? t.green : t.accentInk)),
        ]),
      ),
    );
  }
}
