// Watching a video from the PC (design 04a). `play` answers with a URL on the PC's LAN address (a random one-time
// path); the PC rushes the pieces the player asks for, so the video plays while it downloads. libmpv (media_kit)
// plays MKV, HEVC and the rest on both Android and iOS. The phone's own watch position goes back to the PC every
// 10 s and when it leaves. Above: the picture with its controls (tap to show or hide; ⤢ for full screen); below:
// the title, how it gets here, Up next (the next episodes of a series, else other videos) and more from the PC.
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../deck/deck.dart';
import 'cards.dart';
import 'kit.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.deck, required this.id, this.episode = -1, this.fromStart = false});
  final Deck deck;
  final String id;
  final int episode;
  final bool fromStart;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final player = Player();
  late final controller = VideoController(player);
  String phase = 'asking'; // asking | waiting | playing | error
  String error = '';
  int episode = -1;
  late String id = widget.id;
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

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    episode = widget.episode;
    fromStart = widget.fromStart;
    _subs.addAll([
      player.stream.position.listen((p) {
        if (p.inMilliseconds ~/ 250 != pos.inMilliseconds ~/ 250) setState(() => pos = p);
      }),
      player.stream.duration.listen((d) => setState(() => dur = d)),
      player.stream.buffer.listen((b) => setState(() => buf = b)),
      player.stream.playing.listen((p) {
        setState(() => playing = p);
        _arm();
      }),
      player.stream.buffering.listen((b) => setState(() => buffering = b)),
      player.stream.height.listen((h) => setState(() => height = h ?? 0)),
      player.stream.completed.listen((c) {
        if (c) _ended();
      }),
    ]);
    _start();
  }

  Future<void> _loadEpisodes() async {
    final r = await deck.cmd('video', {'id': id});
    if (mounted && r.ok) setState(() => eps = ((r.r['list'] as List?) ?? const []).cast<Map<String, dynamic>>());
  }

  Future<void> _start() async {
    setState(() => phase = 'asking');
    unawaited(_loadEpisodes());
    final r = await deck.cmd('play', {'id': id, if (episode >= 0) 'episode': episode});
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
      setState(() {
        phase = 'error';
        error = errorText(r.err ?? '');
      });
      return;
    }
    episode = (r.r['episode'] as int?) ?? episode;
    final resume = (r.r['resume'] as num?)?.toDouble() ?? 0;
    await player.open(Media(r.r['url'] as String), play: true);
    if (resume > 5 && deck.resumePlayback && !fromStart) {
      // seek once the file is open
      late StreamSubscription<Duration> sub;
      sub = player.stream.duration.listen((d) {
        if (d > Duration.zero) {
          player.seek(Duration(milliseconds: (resume * 1000).round()));
          sub.cancel();
        }
      });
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

  /// Another episode or video in this same player.
  Future<void> _switch(String newId, int newEpisode) async {
    await _report();
    await player.stop();
    setState(() {
      id = newId;
      episode = newEpisode;
      fromStart = false;
      _tries = 0;
      pos = dur = buf = Duration.zero;
      if (newId != widget.id) eps = const [];
    });
    await _start();
  }

  void _ended() {
    unawaited(_report());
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
    deck.cmd('stop', {'id': id}); // the PC closes the stream (and pauses the video again if it was)
    player.dispose();
    if (full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([]);
    }
    super.dispose();
  }

  String get _quality => height >= 2000 ? '4K' : height > 0 ? '${height}p' : 'Original';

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
          if (phase == 'playing')
            Video(controller: controller, controls: NoVideoControls, fill: Colors.black)
          else
            Opacity(opacity: .55, child: Poster(id: id, cover: coverOf(deck, deck.video(id) ?? const {}), music: deck.video(id)?['music'] == true)),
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
                Positioned(
                  right: 12,
                  top: 12,
                  child: Pill(_quality, icon: 'tune', bg: const Color(0x59000000), border: const Color(0x33FFFFFF), ink: Colors.white, height: 30, size: 12, w: 800),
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
                    right: 6,
                    bottom: fullScreen ? 18 : 6,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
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
                              _arm();
                            },
                          ),
                          const SizedBox(height: 4),
                          Row(children: [
                            Text(clock(now), style: mono(11.5, color: const Color(0xE6FFFFFF))),
                            const Spacer(),
                            Text(clock(total), style: mono(11.5, color: const Color(0xE6FFFFFF))),
                          ]),
                        ]),
                      ),
                      Tap(
                          onTap: () => _full(!fullScreen),
                          label: fullScreen ? 'Leave full screen' : 'Full screen',
                          child: const SizedBox(width: 38, height: 38, child: Center(child: Ico('full', size: 18, color: Colors.white)))),
                    ]),
                  ),
              ]),
            ),
          ),
        ]),
      ),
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
        final title = ep != null && eps.length > 1 ? '${titleOf(v)} · ${ep['no']}' : titleOf(v);
        final i = eps.indexWhere((e) => e['index'] == episode);
        final nextEps = i >= 0 ? eps.skip(i + 1).take(6).toList() : const <Map<String, dynamic>>[];
        final others = deck.videos.where((o) => o['id'] != id).toList();
        final nextVideos = others.where((o) => o['state'] == 'ready').take(6).toList();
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
            ListView(padding: EdgeInsets.zero, children: [
              Container(height: top, color: Colors.black),
              SizedBox(height: width * 9 / 16, child: _stage(fullScreen: false)),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: sora(22, color: t.text, height: 1.1)),
                  if (ep != null && eps.length > 1) ...[
                    const SizedBox(height: 3),
                    Text(ep['name'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, color: t.dim)),
                  ],
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final c in chipsOf(v)) Pill(c, height: 22, size: 10.5, ink: t.dim, bg: t.glass, border: t.line),
                  ]),
                  const SizedBox(height: 12),
                  _RouteCard(deck: deck, quality: _quality),
                ]),
              ),
              if (nextEps.isNotEmpty || nextVideos.isNotEmpty) ...[
                const SizedBox(height: 14),
                SectionHead('Up next', trailing: nextEps.isNotEmpty ? 'episodes on the PC' : 'ready on the PC', pad: 20),
                const SizedBox(height: 10),
                TileRow(gap: 10, pad: 20, children: [
                  if (nextEps.isNotEmpty)
                    for (final e in nextEps)
                      _NextTile(
                        deck: deck,
                        id: id,
                        cover: coverOf(deck, v), music: v['music'] == true,
                        title: e['name'] as String? ?? '',
                        status: ((e['progress'] as num?) ?? 0) >= 1 ? 'Ready' : '${(((e['progress'] as num?) ?? 0) * 100).floor()}% on the PC',
                        ready: ((e['progress'] as num?) ?? 0) >= 1,
                        onTap: () => _switch(id, (e['index'] as num).toInt()),
                      )
                  else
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
              if (others.isNotEmpty) ...[
                const SizedBox(height: 18),
                SectionHead('More on your PC', trailing: '${deck.videos.length} videos', pad: 20),
                const SizedBox(height: 10),
                TileRow(pad: 20, children: [
                  for (final o in others.take(12))
                    PosterTile(deck: deck, v: o, badge: false, status: false, onTap: () => _switch(o['id'] as String, -1)),
                ]),
              ],
              const SizedBox(height: 40),
            ]),
          ]),
        );
      },
    );
  }
}

/// The progress line: played (the gradient), buffered (light), and a knob you drag.
class _Scrub extends StatelessWidget {
  const _Scrub({required this.value, required this.buffered, required this.onStart, required this.onMove, required this.onEnd});
  final double value, buffered;
  final ValueChanged<double> onStart, onMove, onEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        double f(Offset o) => (o.dx / w).clamp(0.0, 1.0);
        final v = value.clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => onStart(f(d.localPosition)),
          onHorizontalDragUpdate: (d) => onMove(f(d.localPosition)),
          onHorizontalDragEnd: (_) => onEnd(v),
          onTapUp: (d) => onEnd(f(d.localPosition)),
          child: SizedBox(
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
          ),
        );
      });
}

/// How the video gets here: the PC, a moving line, this phone; on your Wi-Fi, how long a ping takes.
class _RouteCard extends StatefulWidget {
  const _RouteCard({required this.deck, required this.quality});
  final Deck deck;
  final String quality;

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
              Text('On your Wi-Fi${ms == null ? '' : ' · $ms ms'}', style: tx(11, color: t.dim)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(widget.quality, style: sora(16, color: t.text)),
            Text('Original file', style: tx(11, w: 700, color: t.dim)),
          ]),
        ]),
      ]),
    );
  }
}

class _Flow extends CustomPainter {
  _Flow(this.t, this.track, this.ink);
  final double t;
  final Color track, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final p = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(6, y), Offset(size.width - 6, y), p..color = track);
    p.color = ink;
    for (var x = 6 + 12 * t; x < size.width - 8; x += 12) {
      canvas.drawLine(Offset(x, y), Offset(x + 4, y), p);
    }
  }

  @override
  bool shouldRepaint(_Flow o) => o.t != t;
}

class _NextTile extends StatelessWidget {
  const _NextTile(
      {required this.deck, required this.id, required this.cover, required this.title, required this.status, required this.ready, required this.onTap, this.music = false});
  final Deck deck;
  final String id, cover, title, status;
  final bool ready, music;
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
          SizedBox(width: 120, height: 68, child: Poster(id: id, cover: cover, music: music, radius: 11)),
          const SizedBox(height: 5),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, w: 700, color: t.text)),
          Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(10.5, w: 600, color: ready ? t.green : t.accentInk)),
        ]),
      ),
    );
  }
}
