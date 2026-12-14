// Running the PC from the phone (design 05a/05b): only for a phone the PC made a Remote, and the PC checks the role
// again on every command. The Online card (the download gauge, what it sends, its peers), Stop everything / Start
// everything, the speed limits, and every video with its own stop/start; a video opens its swarm.
import 'dart:async';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';

import '../core/session.dart' show CmdResult;
import '../deck/deck.dart';
import 'cards.dart';
import 'kit.dart';
import 'people_screen.dart';

class RemoteScreen extends StatefulWidget {
  const RemoteScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen> {
  Map<String, dynamic> online = const {};
  Timer? _poll;
  final Set<String> _busy = {};

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _fetch();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _fetch());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (deck.status != DeckStatus.online || !deck.isRemote) return;
    final r = await deck.cmd('online');
    if (mounted && r.ok) setState(() => online = r.r);
  }

  Future<void> _pauseAll(bool paused) async {
    final r = await deck.cmd('pauseAll', {'paused': paused});
    if (!mounted) return;
    if (!r.ok) {
      showError(context, r.err);
    } else {
      toast(context, paused ? 'Everything is stopped on the PC' : 'Everything runs again', icon: paused ? 'pause' : 'transfer', grad: paused ? kWarm : kMint);
    }
    await _fetch();
    await deck.refresh();
  }

  Future<void> _toggle(Map<String, dynamic> v) async {
    final id = v['id'] as String;
    setState(() => _busy.add(id));
    final r = await deck.cmd('pause', {'id': id, 'paused': v['pcState'] != 'paused'});
    if (!mounted) return;
    if (!r.ok) showError(context, r.err);
    await deck.refresh();
    if (mounted) setState(() => _busy.remove(id));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final o = online.isNotEmpty ? online : ((deck.state['online'] as Map?)?.cast<String, dynamic>() ?? const {});
        final paused = o['paused'] == true;
        final vs = [...deck.videos]..sort((a, b) {
            int rank(Map<String, dynamic> v) => v['state'] == 'downloading' ? 0 : v['state'] == 'paused' ? 1 : v['state'] == 'ready' ? 3 : 2;
            return rank(a).compareTo(rank(b));
          });
        final down = ((o['down'] as num?) ?? 0).toDouble();
        final used = ((o['used'] as num?) ?? 0).toDouble();
        final limit = ((o['storageLimit'] as num?) ?? 0).toDouble();
        final free = ((o['free'] as num?) ?? 0).toDouble();
        final cap = limit > 0 ? limit : used + free;
        return ListView(padding: EdgeInsets.fromLTRB(0, MediaQuery.paddingOf(context).top + 4, 0, 110), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: linkDot(deck), shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Flexible(
                        child: Text('${deck.pcName} · ${deck.status == DeckStatus.online ? 'live' : 'offline'}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, w: 700, color: t.dim))),
                  ]),
                  Text('Control room', style: sora(22, color: t.text)),
                ]),
              ),
              Pill('Remote', icon: 'remote', height: 32, size: 12, w: 800, ink: t.accentInk, bg: t.glass, border: t.line),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Glass(
              radius: 24,
              shadow: true,
              color: paused ? (t.dark ? const Color(0x1AF3C27A) : const Color(0x24F3C27A)) : null,
              border: paused ? const Color(0x73F3C27A) : null,
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Opacity(
                  opacity: paused ? .5 : 1,
                  child: Row(children: [
                    _Gauge(value: down, max: math.max(o['downLimit'] is num && (o['downLimit'] as num) > 0 ? (o['downLimit'] as num).toDouble() : 0, 10 * 1048576)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(children: [
                        _Tile(k: '↑ Sending', big: _mb((o['up'] as num?) ?? 0), unit: 'MB/s'),
                        const SizedBox(height: 8),
                        _Tile(k: 'Peers · sending', big: '${o['peers'] ?? 0}', unit: '· ${o['sending'] ?? 0}'),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _Blink(
                      on: paused,
                      child: Btn(paused ? 'Start everything' : 'Stop everything',
                          icon: paused ? 'transfer' : 'pause',
                          kind: paused ? 'warm' : 'mint',
                          height: 40,
                          size: 13,
                          expand: true,
                          onTap: deck.status == DeckStatus.online ? () => _pauseAll(!paused) : null),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Btn('Limits', icon: 'gauge', kind: 'glass', height: 40, size: 13, onTap: () => showLimits(context, deck, o, _fetch)),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: Bar(cap > 0 ? used / cap : 0, height: 6)),
                  const SizedBox(width: 10),
                  Text('${bytes(used)}${cap > 0 ? ' of ${bytes(cap)}' : ''} · ${limitsLine(o)}', style: tx(12, w: 600, color: t.dim)),
                ]),
                if (o['full'] == true) ...[
                  const SizedBox(height: 8),
                  Text('The space for videos is full: downloads wait until there is room.', style: tx(11.5, w: 600, color: t.amber)),
                ],
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Row(children: [
              Expanded(
                child: Btn('Add a video', icon: 'plus', kind: 'glass', height: 44, size: 13.5, expand: true,
                    onTap: deck.status == DeckStatus.online ? () => showAddVideo(context, deck) : null),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Btn('Phones and Link', icon: 'phone', kind: 'glass', height: 44, size: 13.5, expand: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PeopleScreen(deck: deck)))),
              ),
            ]),
          ),
          if (deck.live['on'] == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Btn('End live', icon: 'live', kind: 'warm', height: 42, size: 13.5, expand: true, onTap: () => endLive(context, deck)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('Videos', style: sora(15, color: t.text)),
              Text(' · ${vs.length}', style: tx(12, color: t.dim)),
              const Spacer(),
              Text('tap one for its swarm', style: tx(12, color: t.dim)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(children: [
              for (final v in vs) ...[
                _VideoRow(
                  deck: deck,
                  v: v,
                  busy: _busy.contains(v['id']),
                  onToggle: () => _toggle(v),
                  onOpen: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PeersScreen(deck: deck, id: v['id'] as String))),
                ),
                const SizedBox(height: 6),
              ],
            ]),
          ),
        ]);
      },
    );
  }
}

/// A Remote sends the PC live on a video: the PC's player opens it and leads the room, as its own Go live does.
Future<void> goLive(BuildContext context, Deck deck, String id) async {
  final r = await deck.cmd('goLive', {'id': id});
  if (!context.mounted) return;
  if (!r.ok) return showError(context, r.err);
  toast(context, 'The PC is going live. Join from the Live tab.', icon: 'live');
}

Future<void> endLive(BuildContext context, Deck deck) async {
  final r = await deck.cmd('endLive');
  if (!context.mounted) return;
  if (!r.ok) return showError(context, r.err);
  toast(context, 'The live room has ended', icon: 'live', grad: kWarm);
}

/// Add a video to the PC's library from here: a magnet link, or a .torrent file on this phone.
Future<void> showAddVideo(BuildContext context, Deck deck) => showDeckSheet(context, (ctx) => _AddVideo(deck: deck));

class _AddVideo extends StatefulWidget {
  const _AddVideo({required this.deck});
  final Deck deck;

  @override
  State<_AddVideo> createState() => _AddVideoState();
}

class _AddVideoState extends State<_AddVideo> {
  final link = TextEditingController();
  bool busy = false;
  String error = '';

  @override
  void dispose() {
    link.dispose();
    super.dispose();
  }

  Future<void> _done(Future<CmdResult> Function() send) async {
    setState(() {
      busy = true;
      error = '';
    });
    final r = await send();
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        busy = false;
        error = errorText(r.err ?? '');
      });
      return;
    }
    await widget.deck.refresh();
    if (!mounted) return;
    final fresh = r.r['new'] != false;
    Navigator.of(context).pop();
    toast(context, fresh ? 'Added. The PC is getting it now.' : "It's already in the PC's library.", icon: fresh ? 'check' : 'info');
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    if (text.isNotEmpty) setState(() => link.text = text);
  }

  Future<void> _pick() async {
    // no type filter: phones' file pickers don't know .torrent and would grey every file out
    final XFile? f = await openFile();
    if (f == null || !mounted) return;
    final size = await f.length();
    if (!mounted) return;
    if (size > kTorrentMax) return setState(() => error = errorText('too_large'));
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    await _done(() => widget.deck.addTorrent(bytes));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ok = link.text.trim().toLowerCase().startsWith('magnet:');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Add a video', style: sora(22, color: t.text)),
        const SizedBox(height: 2),
        Text("To ${widget.deck.pcName}'s library · it downloads there", style: tx(12.5, color: t.dim)),
        const SizedBox(height: 16),
        Text('Magnet link', style: tx(12.5, w: 800, color: t.dim)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Glass(
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: TextField(
                controller: link,
                maxLines: 1,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                style: tx(14, w: 600, color: t.text),
                cursorColor: t.accentInk,
                onChanged: (_) => setState(() => error = ''),
                decoration: InputDecoration.collapsed(hintText: 'magnet:?xt=…', hintStyle: tx(14, color: t.dim)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Btn('Paste', kind: 'tile', height: 44, size: 13, onTap: busy ? null : _paste),
        ]),
        const SizedBox(height: 10),
        Btn('Add this link', icon: 'link', kind: 'grad', height: 46, size: 14, expand: true,
            onTap: busy || !ok ? null : () => _done(() => widget.deck.cmd('add', {'magnet': link.text.trim()}))),
        const SizedBox(height: 16),
        Text('Or a .torrent file on this phone', style: tx(12.5, w: 800, color: t.dim)),
        const SizedBox(height: 6),
        Btn(busy ? 'Sending to the PC…' : 'Choose a .torrent file', icon: 'plus', kind: 'glass', height: 46, size: 14, expand: true,
            onTap: busy ? null : _pick),
        if (error.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(error, style: tx(12.5, w: 600, color: t.amber)),
        ],
        const SizedBox(height: 10),
        Text('Only add what you own or may share.', style: tx(11.5, color: t.dim)),
      ]),
    );
  }
}

String _mb(num b) => (b / 1048576).toStringAsFixed(b >= 10 * 1048576 ? 0 : 1);

/// "No limits" / "↓ 5 MB/s · ↑ 1 MB/s" / "Not uploading".
String limitsLine(Map<String, dynamic> o) {
  final d = ((o['downLimit'] as num?) ?? 0).toInt();
  final u = ((o['upLimit'] as num?) ?? 0).toInt();
  if (d == 0 && u == 0) return 'No limits';
  return [if (d > 0) '↓ ${rate(d)}', if (u > 0) '↑ ${rate(u)}', if (u < 0) 'not uploading'].join(' · ');
}

class _Tile extends StatelessWidget {
  const _Tile({required this.k, required this.big, required this.unit});
  final String k, big, unit;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(13)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: tx(10, w: 700, color: t.dim)),
        Text.rich(TextSpan(children: [
          TextSpan(text: big, style: sora(16, color: t.text)),
          TextSpan(text: ' $unit', style: tx(11, color: t.dim)),
        ])),
      ]),
    );
  }
}

/// The download dial: 3/4 of a ring, filled by now ÷ (the limit, or 10 MB/s).
class _Gauge extends StatelessWidget {
  const _Gauge({required this.value, required this.max});
  final double value, max;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return SizedBox(
      width: 112,
      height: 112,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: (value / max).clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (_, f, _) => CustomPaint(
          painter: _Dial(f, t.track),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_mb(value), style: sora(26, color: t.text, height: 1)),
              const SizedBox(height: 3),
              Text('MB/s down', style: tx(10, w: 700, color: t.dim)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Dial extends CustomPainter {
  _Dial(this.f, this.track);
  final double f;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 * 62 / 75);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12 * size.width / 150
      ..strokeCap = StrokeCap.round;
    const start = math.pi * .75, sweep = math.pi * 1.5;
    canvas.drawArc(r, start, sweep, false, p..color = track);
    if (f > 0.005) {
      p.shader = const SweepGradient(
              colors: [Color(0xFF9B8CF2), Color(0xFF8AA6F2), Color(0xFF8FD6E3)], startAngle: start, endAngle: start + sweep, transform: GradientRotation(0))
          .createShader(r);
      canvas.drawArc(r, start, sweep * f, false, p);
    }
  }

  @override
  bool shouldRepaint(_Dial o) => o.f != f || o.track != track;
}

/// A border that blinks around Start everything while the PC is stopped.
class _Blink extends StatefulWidget {
  const _Blink({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.on) return widget.child;
    return AnimatedBuilder(
      animation: a,
      builder: (_, child) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28), border: Border.all(color: const Color(0xFFFBBF24).withValues(alpha: .25 + .75 * a.value), width: 2)),
        child: child,
      ),
      child: widget.child,
    );
  }
}

class _VideoRow extends StatelessWidget {
  const _VideoRow({required this.deck, required this.v, required this.busy, required this.onToggle, required this.onOpen});
  final Deck deck;
  final Map<String, dynamic> v;
  final bool busy;
  final VoidCallback onToggle, onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final s = VState.of(context, v);
    final pcPaused = v['pcState'] == 'paused' || v['pcState'] == 'full';
    final peers = (v['peers'] as num?) ?? 0;
    final seeds = (v['seeds'] as num?) ?? 0;
    final down = (v['down'] as num?) ?? 0, up = (v['up'] as num?) ?? 0;
    return Glass(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
      child: Row(children: [
        Expanded(
          child: Tap(
            onTap: onOpen,
            label: titleOf(v),
            child: Row(children: [
              Opacity(opacity: pcPaused ? .55 : 1, child: SizedBox(width: 30, height: 42, child: Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true, radius: 7))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(titleOf(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(13, w: 700, color: t.text))),
                    const SizedBox(width: 8),
                    Text(s.kind == 'ready' ? (pcPaused ? 'Ready' : 'Sharing') : s.label, style: tx(11, w: 700, color: s.ink)),
                  ]),
                  const SizedBox(height: 5),
                  Bar(s.pct, height: 4, color: s.bar),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text(pcPaused ? 'stopped' : '$peers peers · $seeds seeds', style: tx(10.5, color: t.dim)),
                    const Spacer(),
                    Text(pcPaused ? '' : '↓ ${rate(down)}  ↑ ${rate(up)}', style: mono(10.5, color: t.dim)),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 10),
        Tap(
          onTap: busy || s.kind == 'error' ? null : onToggle,
          label: pcPaused ? 'Start ${titleOf(v)} on the PC' : 'Stop ${titleOf(v)} on the PC',
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: pcPaused ? kWarm : null,
              color: pcPaused ? null : t.tile,
              shape: BoxShape.circle,
              border: pcPaused ? null : Border.all(color: t.line),
            ),
            child: Center(
                child: busy
                    ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: pcPaused ? kInk : t.text))
                    : Ico(pcPaused ? 'transfer' : 'pause', size: 15, color: pcPaused ? kInk : t.text)),
          ),
        ),
      ]),
    );
  }
}

// -- Limits (sheet) --------------------------------------------------------------------------------------------------
Future<void> showLimits(BuildContext context, Deck deck, Map<String, dynamic> o, Future<void> Function() changed) =>
    showDeckSheet(context, (ctx) => _Limits(deck: deck, down: ((o['downLimit'] as num?) ?? 0).toInt(), up: ((o['upLimit'] as num?) ?? 0).toInt(), changed: changed));

class _Limits extends StatefulWidget {
  const _Limits({required this.deck, required this.down, required this.up, required this.changed});
  final Deck deck;
  final int down, up;
  final Future<void> Function() changed;

  @override
  State<_Limits> createState() => _LimitsState();
}

class _LimitsState extends State<_Limits> {
  late int down = widget.down, up = widget.up;

  static const _mib = 1048576;
  static const _down = [(0, 'No limit'), (10 * _mib, '10 MB/s'), (5 * _mib, '5 MB/s'), (2 * _mib, '2 MB/s'), (_mib, '1 MB/s')];
  static const _up = [(0, 'No limit'), (2 * _mib, '2 MB/s'), (_mib, '1 MB/s'), (512 * 1024, '512 KB/s'), (-1, "Don't upload")];

  Future<void> _set(int d, int u) async {
    setState(() {
      down = d;
      up = u;
    });
    final r = await widget.deck.cmd('limits', {'down': d, 'up': u});
    if (!mounted) return;
    if (!r.ok) showError(context, r.err);
    await widget.changed();
  }

  Widget _steps(List<(int, String)> steps, int cur, ValueChanged<int> pick) {
    final t = Tok.of(context);
    final known = steps.any((s) => s.$1 == cur);
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final (v, label) in steps)
        Tap(
          onTap: () => pick(v),
          label: label,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              gradient: v == cur ? (v < 0 ? kWarm : kGrad) : null,
              color: v == cur ? null : t.glass,
              borderRadius: BorderRadius.circular(20),
              border: v == cur ? null : Border.all(color: t.line),
            ),
            child: Center(child: Text(label, style: tx(13, w: 800, color: v == cur ? kInk : t.text))),
          ),
        ),
      if (!known)
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(20)),
          child: Center(child: Text('${rate(cur)} (set on the PC)', style: tx(13, w: 800, color: kInk))),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Speed limits', style: sora(22, color: t.text)),
      const SizedBox(height: 2),
      Text('For every video on the PC · applied at once', style: tx(12.5, color: t.dim)),
      const SizedBox(height: 18),
      Text('↓ Download', style: tx(13, w: 800, color: t.dim)),
      const SizedBox(height: 8),
      _steps(_down, down, (d) => _set(d, up)),
      const SizedBox(height: 18),
      Text('↑ Upload', style: tx(13, w: 800, color: t.dim)),
      const SizedBox(height: 8),
      _steps(_up, up, (u) => _set(down, u)),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(18)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Ico('info', size: 16, color: t.dim),
          const SizedBox(width: 10),
          Expanded(
            child: Text('"Don\'t upload" stops sharing with everyone. The swarm works best when you share. Peers on the same '
                "network as the PC don't count against the limits.", style: tx(12.5, color: t.dim, height: 1.45)),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      Btn('Done', height: 54, size: 15.5, expand: true, onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

// -- Peers (05b) -----------------------------------------------------------------------------------------------------
class PeersScreen extends StatefulWidget {
  const PeersScreen({super.key, required this.deck, required this.id});
  final Deck deck;
  final String id;

  @override
  State<PeersScreen> createState() => _PeersScreenState();
}

class _PeersScreenState extends State<PeersScreen> with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> peers = const [];
  int total = 0;
  bool loaded = false;
  Timer? _poll;
  bool busy = false;
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _fetch();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _fetch());
  }

  @override
  void dispose() {
    _poll?.cancel();
    a.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    final r = await deck.cmd('peers', {'id': widget.id});
    if (!mounted || !r.ok) return;
    setState(() {
      peers = ((r.r['peers'] as List?) ?? const []).cast<Map<String, dynamic>>();
      total = (r.r['total'] as num?)?.toInt() ?? peers.length;
      loaded = true;
    });
  }

  Future<void> _toggle(Map<String, dynamic> v) async {
    setState(() => busy = true);
    final r = await deck.cmd('pause', {'id': v['id'], 'paused': v['pcState'] != 'paused'});
    if (!mounted) return;
    if (!r.ok) showError(context, r.err);
    await deck.refresh();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: ListenableBuilder(
        listenable: deck,
        builder: (context, _) {
          final v = deck.video(widget.id);
          if (v == null) return Center(child: Text(errorText('not_found'), style: tx(14, color: t.dim)));
          final pct = (((v['progress'] as num?) ?? 0) * 100).floor();
          final pcPaused = v['pcState'] == 'paused' || v['pcState'] == 'full';
          final o = (deck.state['online'] as Map?)?.cast<String, dynamic>() ?? const {};
          return Stack(children: [
            const Positioned.fill(child: Aurora()),
            ListView(padding: EdgeInsets.zero, children: [
              SizedBox(
                height: 330 + top - 47,
                child: Stack(children: [
                  FadeHero(height: 330 + top - 47, fadeFrom: .58, child: Poster(id: widget.id, cover: coverOf(deck, v), music: v['music'] == true)),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: top + 5,
                    height: 230,
                    child: AnimatedBuilder(animation: a, builder: (_, _) => CustomPaint(painter: _Swarm(peers, a.value))),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 0,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(titleOf(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: sora(22, color: t.text)),
                      const SizedBox(height: 2),
                      Text(
                          pcPaused
                              ? (pct >= 100 ? 'All on the PC · stopped' : '$pct% on the PC · stopped')
                              : pct >= 100
                                  ? 'All on the PC · sharing it'
                                  : '$pct% on the PC · start and end first, then in order',
                          style: tx(13, w: 600, color: t.dim)),
                      const SizedBox(height: 10),
                      Bar(pct / 100, height: 10),
                    ]),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                child: Row(children: [
                  for (final (i, (k, val)) in [
                    ('Peers', '$total'),
                    ('Seeds', '${v['seeds'] ?? 0}'),
                    ('↓ now', _short((v['down'] as num?) ?? 0)),
                    ('↑ now', _short((v['up'] as num?) ?? 0)),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Glass(
                        radius: 14,
                        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                        child: Column(children: [
                          Text(val, maxLines: 1, style: sora(15, color: t.text)),
                          Text(k, style: tx(11, w: 700, color: t.dim)),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(children: [
                  if (loaded && peers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(pcPaused ? 'Stopped on the PC: no peers while it is stopped.' : 'No peers connected right now.',
                          textAlign: TextAlign.center, style: tx(13, color: t.dim)),
                    ),
                  for (final p in peers) _PeerRow(p: p),
                  if (total > peers.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('and ${total - peers.length} more on the PC', style: tx(11.5, color: t.dim)),
                    ),
                ]),
              ),
              const SizedBox(height: 100),
            ]),
            Positioned(
              top: top + 7,
              left: 16,
              right: 16,
              child: Row(children: [
                RoundBtn('back', size: 44, overPicture: true, label: 'Back', onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                      color: const Color(0x610A0C14), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0x2EFFFFFF))),
                  child: Row(children: [
                    FadeTransition(
                        opacity: a.drive(TweenSequence([TweenSequenceItem(tween: Tween(begin: 1.0, end: .2), weight: 1), TweenSequenceItem(tween: Tween(begin: .2, end: 1.0), weight: 1)])),
                        child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFF4ADE80), shape: BoxShape.circle))),
                    const SizedBox(width: 6),
                    Text('LIVE SWARM', style: tx(11, w: 800, spacing: .6, color: Colors.white)),
                  ]),
                ),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 110 + MediaQuery.paddingOf(context).bottom,
              child: IgnorePointer(
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [t.bg.withValues(alpha: 0), t.bg], stops: const [0, .55]))),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 18 + MediaQuery.paddingOf(context).bottom,
              child: Row(children: [
                Expanded(child: Btn('Speed limits', kind: 'glass', height: 44, size: 13, expand: true, onTap: () => showLimits(context, deck, o, deck.refresh))),
                const SizedBox(width: 8),
                Expanded(
                  child: Btn(pcPaused ? 'Start this video' : 'Stop this video',
                      icon: pcPaused ? 'transfer' : 'pause',
                      kind: pcPaused ? 'mint' : 'warm',
                      height: 44,
                      size: 13,
                      expand: true,
                      onTap: busy ? null : () => _toggle(v)),
                ),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

String _short(num b) => b < 1024 ? '0' : b < 1048576 ? '${(b / 1024).round()}K' : '${(b / 1048576).toStringAsFixed(1)}M';

/// A tint per program, so the same client keeps its colour.
Color _tone(String s) {
  const tones = [Color(0xFF8E7FE6), Color(0xFF5FB6C9), Color(0xFF6CC79B), Color(0xFFE39A6E), Color(0xFFD97FA6), Color(0xFF7C9BE8)];
  var h = 0;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0xffff;
  }
  return tones[h % tones.length];
}

/// Two letters for a program: "qBittorrent" -> "qB", "Transmission" -> "Tr", ours -> "PS".
String _badge(String client) {
  if (client.contains('P2P Stream Play') || client.startsWith('BZ ')) return 'PS';
  final c = client.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
  return c.isEmpty ? '?' : c.substring(0, math.min(2, c.length));
}

class _PeerRow extends StatelessWidget {
  const _PeerRow({required this.p});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final web = p['web'] == true;
    final client = web ? 'Web seed' : ((p['client'] as String?)?.isNotEmpty == true ? p['client'] as String : 'Unknown program');
    final down = (p['down'] as num?) ?? 0, up = (p['up'] as num?) ?? 0;
    final have = p['seed'] == true ? 'has it all' : 'has ${(((p['progress'] as num?) ?? 0) * 100).floor()}%';
    final where = [
      if (p['lan'] == true) 'LAN',
      if ((p['country'] as String?)?.isNotEmpty == true) p['country'],
      if ((p['transport'] as String?)?.isNotEmpty == true) p['transport'],
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
      child: Row(children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: web ? const Color(0xFF7C9BE8) : _tone(client), borderRadius: BorderRadius.circular(9)),
          child: Center(child: web ? const Ico('globe', size: 15, color: Colors.white) : Text(_badge(client), style: tx(11, w: 800, color: Colors.white))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(client, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12.5, w: 700, color: t.text))),
              Text(down > 0 ? '↓ ${rate(down)}' : up > 0 ? '↑ ${rate(up)}' : 'idle',
                  style: mono(11, w: 600, color: down > 0 ? const Color(0xFF8FD6E3) : up > 0 ? t.green : t.dim)),
            ]),
            Row(children: [
              Expanded(
                  child: Text('${p['address'] ?? ''}${where.isEmpty ? '' : ' · $where'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(10.5, color: t.dim))),
              Text(have, style: tx(10.5, color: t.dim)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// The swarm over the picture: the PC in the middle, its peers around it; moving dashes where data flows
/// (blue: getting from that peer, green: sending to it).
class _Swarm extends CustomPainter {
  _Swarm(this.peers, this.t);
  final List<Map<String, dynamic>> peers;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * .51);
    final n = math.min(peers.length, 18);
    final line = Paint()
      ..strokeWidth = 1
      ..color = const Color(0x47FFFFFF);
    final dash = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..color = Colors.white;
    for (var i = 0; i < n; i++) {
      final p = peers[i];
      final ang = -math.pi / 2 + i * 2 * math.pi / math.max(n, 1) + (i.isOdd ? .18 : 0);
      final r = (i % 3 == 0 ? .86 : i % 3 == 1 ? .66 : .76);
      final at = c + Offset(math.cos(ang) * size.width * .42 * r, math.sin(ang) * size.height * .44 * r);
      final down = ((p['down'] as num?) ?? 0) > 0, up = ((p['up'] as num?) ?? 0) > 0;
      canvas.drawLine(c, at, line);
      if (down || up) {
        dash.color = down ? const Color(0xFFA9DCE8) : const Color(0xFF9BE3BE);
        final d = at - c;
        final len = d.distance;
        final u = d / len;
        final shift = (down ? 1 - t * 3 % 1 : t * 3 % 1) * 12;
        for (var s = shift; s < len - 3; s += 12) {
          canvas.drawLine(c + u * s, c + u * math.min(s + 3, len), dash);
        }
      }
      canvas.drawCircle(at, p['seed'] == true ? 4 : 3, dot);
    }
    // the PC, with a pulse
    canvas.drawCircle(c, 18 + 14 * t, Paint()..color = const Color(0xFF9B8CF2).withValues(alpha: .35 * (1 - t)));
    canvas.drawCircle(c, 18, Paint()..color = const Color(0xFF9B8CF2));
    canvas.drawCircle(
        c,
        18,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    canvas.drawRect(Rect.fromLTWH(c.dx - 8, c.dy - 6, 16, 9), ink);
    canvas.drawLine(c + const Offset(-3, 7), c + const Offset(3, 7), ink);
  }

  @override
  bool shouldRepaint(_Swarm o) => true;
}
