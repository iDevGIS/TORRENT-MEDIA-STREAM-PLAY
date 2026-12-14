// One video (design 03e): the picture, its state on the PC, Play / Resume / Watch anyway, the PC card (a Remote can
// stop or start it there; a Viewer reads), the file, the episodes of a series, and more from the PC. A video paused
// on the PC opens the "Watch anyway" sheet first: the PC downloads only what you play and pauses it again after.
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../deck/deck.dart';
import 'cards.dart';
import 'kit.dart';
import 'player_screen.dart';
import 'playlists_screen.dart';
import 'remote_screen.dart' show endLive, goLive;

/// Share: the link to a video of the PC (a series' episode or an album's track with [track], the second with [t]),
/// through the phone's share sheet. Whoever gets it and has this app paired with the PC opens it here; anyone else
/// lands on the PC's Link page. Nothing to share while Link is off on the PC ([Deck.shareBase] is "").
Future<void> shareVideo(BuildContext context, Deck deck, String id, {int track = -1, num t = -1}) async {
  final url = deck.shareLink(id, track: track, t: t);
  if (url.isEmpty) return;
  final box = context.findRenderObject();
  await SharePlus.instance.share(ShareParams(
      text: url, sharePositionOrigin: box is RenderBox ? box.localToGlobal(Offset.zero) & box.size : null)); // an iPad anchors the sheet
}

/// Play a video (an episode, from the start): a paused one asks first.
Future<void> playVideo(BuildContext context, Deck deck, Map<String, dynamic> v, {int episode = -1, bool fromStart = false}) async {
  if (v['state'] == 'paused') {
    final go = await showDeckSheet<bool>(context, (ctx) => _PausedSheet(deck: deck, v: v));
    if (go != true || !context.mounted) return;
  }
  await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(deck: deck, id: v['id'] as String, episode: episode, fromStart: fromStart)));
  await deck.refresh();
}

class DetailsScreen extends StatefulWidget {
  const DetailsScreen({super.key, required this.deck, required this.id});
  final Deck deck;
  final String id;

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  Map<String, dynamic>? full; // with its episodes
  bool busy = false;
  String tab = 'list'; // a series or an album: its episodes (tracks) or the details

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _load();
    deck.addListener(_load);
  }

  @override
  void dispose() {
    deck.removeListener(_load);
    super.dispose();
  }

  int _loads = 0;
  Future<void> _load() async {
    // the library refreshes every 3 s; the episodes only every other time
    if (_loads++ % 2 == 1 && full != null) {
      if (mounted) setState(() {});
      return;
    }
    final r = await deck.paged('video', 'list', {'id': widget.id});
    if (mounted && r.ok) setState(() => full = r.r);
  }

  Future<void> _toggle(Map<String, dynamic> v) async {
    setState(() => busy = true);
    final r = await deck.cmd('pause', {'id': v['id'], 'paused': v['pcState'] != 'paused'});
    if (!mounted) return;
    if (!r.ok) showError(context, r.err);
    await deck.refresh();
    _loads = 0;
    await _load();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final base = deck.video(widget.id);
    final v = {...?full, ...?base, if (full?['list'] != null) 'list': full!['list']};
    if (v.isEmpty) {
      return Scaffold(body: Center(child: Text(errorText('not_found'), style: tx(14, color: t.dim))));
    }
    final s = VState.of(context, v);
    final w = Watch.of(v);
    final eps = ((v['list'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final top = MediaQuery.paddingOf(context).top;
    final pct = (((v['progress'] as num?) ?? 0) * 100).floor();
    final tag = switch (s.kind) {
      'ready' => 'READY TO WATCH',
      'paused' => 'PAUSED ON THE PC · $pct%',
      'error' => 'PROBLEM ON THE PC',
      _ => v['state'] == 'waiting' ? 'FINDING PEERS' : 'DOWNLOADING · $pct%',
    };
    final more = deck.videos.where((o) => o['id'] != v['id']).take(12).toList();
    final remote = deck.isRemote;
    final list = eps.length > 1;
    final pane = list ? tab : 'info';
    final pcCard = // what the PC has
Glass(
  padding: const EdgeInsets.all(12),
  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Row(children: [
      Ico('pc', size: 15, color: t.accentInk),
      const SizedBox(width: 8),
      Expanded(child: Text('On ${deck.pcName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12.5, w: 700, color: t.text))),
      Text(s.label, style: tx(11.5, w: 800, color: s.ink)),
    ]),
    const SizedBox(height: 10),
    Bar(s.pct, height: 8, color: s.bar),
    const SizedBox(height: 10),
    Row(children: [
      for (final (k, val) in remote && v['peers'] != null
          ? [
              ('Size', bytes((v['size'] as num?) ?? 0)),
              ('Peers', '${v['peers']} · ${v['seeds']} seeds'),
              ('↑ now', rate((v['up'] as num?) ?? 0)),
            ]
          : [
              ('Size', bytes((v['size'] as num?) ?? 0)),
              ('On the PC', '$pct%'),
              ('Added', dayText((v['added'] as num?) ?? 0)),
            ]) ...[
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(11)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: tx(10, w: 600, color: t.dim)),
              Text(val, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12.5, w: 700, color: t.text)),
            ]),
          ),
        ),
        if (k != 'Added' && k != '↑ now') const SizedBox(width: 6),
      ],
    ]),
    if (remote && s.kind != 'ready') ...[
      const SizedBox(height: 10),
      Btn(v['pcState'] == 'paused' ? 'Start on the PC' : 'Stop on the PC',
          icon: v['pcState'] == 'paused' ? 'transfer' : 'pause',
          kind: v['pcState'] == 'paused' ? 'mint' : 'tile',
          height: 36,
          size: 12.5,
          expand: true,
          onTap: busy ? null : () => _toggle(v)),
    ],
    if (!remote) ...[
      const SizedBox(height: 8),
      Text("You're a Viewer: only a Remote can stop or start it on the PC.", style: tx(10.5, color: t.dim)),
    ],
  ]),
);
    final infoCard = Glass(
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
  child: Column(children: [
    for (final (i, (icon, k, val)) in [
      ('film', 'File', (v['name'] as String?) ?? ''),
      ('doc', 'Size', bytes((v['size'] as num?) ?? 0)),
      ('clock', 'Added', dayText((v['added'] as num?) ?? 0, year: true)),
      if (w.dur > 0) ('restart', 'Length', clock(w.dur)),
    ].indexed)
      Container(
        constraints: const BoxConstraints(minHeight: 38),
        decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: t.line))),
        child: Row(children: [
          Ico(icon, size: 14, color: t.dim),
          const SizedBox(width: 10),
          SizedBox(width: 70, child: Text(k, style: tx(12, color: t.dim))),
          Expanded(
              child: Text(val,
                  textAlign: TextAlign.right, maxLines: 2, overflow: TextOverflow.ellipsis, style: tx(12, w: 600, color: t.text))),
        ]),
      ),
  ]),
);
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        Column(children: [
          // the head stays put: a small blurred cover behind it, the title and Play; below it only the tab scrolls
          Stack(children: [
            Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: top + 200,
                child: FadeHero(
                    height: top + 200,
                    fadeFrom: .35,
                    child: Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true, blur: 6))),
            Padding(
              padding: EdgeInsets.fromLTRB(16, top + 58, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Container(
                    width: 74,
                    height: 111,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0x2EFFFFFF)),
                      boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, 10))],
                    ),
                    child: Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true, radius: 11),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Pill(tag, dot: s.dot, height: 20, size: 9.5, w: 800, ink: s.ink, bg: t.glass, border: t.line),
                      const SizedBox(height: 6),
                      Text(titleOf(v), maxLines: 2, overflow: TextOverflow.ellipsis, style: sora(19, color: t.text, height: 1.12)),
                      const SizedBox(height: 4),
                      // the size and the count are in the chips below
                      Text('Added ${dayText((v['added'] as num?) ?? 0, year: true)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tx(11.5, w: 500, color: t.dim)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 12),
                Wrap(spacing: 5, runSpacing: 5, children: [
                  for (final c in chipsOf(v))
                    Container(
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(color: t.glass, borderRadius: BorderRadius.circular(7), border: Border.all(color: t.line)),
                      child: Text(c, style: tx(10.5, w: 700, color: t.dim, height: 1.9)),
                    ),
                ]),
                if (w.started) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: Bar(w.frac)),
                    const SizedBox(width: 8),
                    Text('${clock(w.pos)} of ${clock(w.dur)} · ${leftText(w.pos, w.dur)}', style: tx(11, w: 600, color: t.dim)),
                  ]),
                ],
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: Btn(
                        w.started
                            ? 'Resume'
                            : s.kind == 'paused'
                                ? 'Watch anyway'
                                : 'Play',
                        icon: 'play',
                        kind: s.kind == 'paused' ? 'warm' : 'grad',
                        expand: true,
                        size: 14.5,
                        onTap: () => playVideo(context, deck, v)),
                  ),
                  if (w.started) ...[
                    const SizedBox(width: 8),
                    RoundBtn('restart', size: 46, label: 'Start over', onTap: () => playVideo(context, deck, v, fromStart: true)),
                  ],
                  // the whole video into one of this phone's playlists (a series: every episode)
                  if (deck.playlistsOk) ...[
                    const SizedBox(width: 8),
                    RoundBtn('playlist', size: 46, label: 'Add to playlist',
                        onTap: () => showAddToPlaylist(context, deck, id: v['id'] as String, label: titleOf(v))),
                  ],
                  // a link to the video: opens in this app on a phone paired with the PC, else on the PC's Link page
                  if (deck.shareBase.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Builder(builder: (c) => RoundBtn('share', size: 46, label: 'Share', onTap: () => shareVideo(c, deck, v['id'] as String))),
                  ],
                ]),
                // a Remote sends the PC live on this video (the PC's player opens it and leads the room)
                if (deck.isRemote) ...[
                  const SizedBox(height: 8),
                  deck.live['on'] == true && deck.live['id'] == v['id']
                      ? Btn('End live', icon: 'live', kind: 'warm', height: 40, size: 13, expand: true, onTap: () => endLive(context, deck))
                      : Btn('Go live on the PC', icon: 'live', kind: 'glass', height: 40, size: 13, expand: true,
                          onTap: deck.live['on'] == true ? null : () => goLive(context, deck, v['id'] as String)),
                ],
                if (list) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    Segments<String>(
                      items: [('list', null, '${v['music'] == true ? 'Tracks' : 'Episodes'} · ${eps.length}'), ('info', null, 'Details')],
                      value: pane,
                      onPick: (x) => setState(() => tab = x),
                    ),
                  ]),
                ],
                const SizedBox(height: 10),
              ]),
            ),
          ]),
          Expanded(
            child: ShaderMask(
              // the rows fade out under the head instead of being cut off
              shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black], stops: [0, .03])
                  .createShader(r),
              blendMode: BlendMode.dstIn,
              child: pane == 'list'
                  ? ListView.builder(
                      key: const PageStorageKey('list'),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                      itemCount: eps.length,
                      itemBuilder: (_, i) => _EpisodeRow(deck: deck, v: v, e: eps[i], first: i == 0),
                    )
                  : ListView(key: const PageStorageKey('info'), padding: const EdgeInsets.fromLTRB(0, 6, 0, 40), children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          pcCard,
                          const SizedBox(height: 10),
                          infoCard,
                          if (more.isNotEmpty) ...[
                            const SizedBox(height: 18),
                            SectionHead('More on your PC', pad: 0),
                            const SizedBox(height: 8),
                          ],
                        ]),
                      ),
                      if (more.isNotEmpty)
                        TileRow(children: [
                          for (final o in more)
                            PosterTile(
                                deck: deck,
                                v: o,
                                badge: false,
                                status: false,
                                onTap: () => Navigator.of(context)
                                    .pushReplacement(MaterialPageRoute(builder: (_) => DetailsScreen(deck: deck, id: o['id'] as String)))),
                        ]),
                    ]),
            ),
          ),
        ]),
        Positioned(
          top: top + 5,
          left: 14,
          right: 14,
          child: Row(children: [
            RoundBtn('back', overPicture: true, label: 'Back', onTap: () => Navigator.of(context).pop()),
            const Spacer(),
            RoleChip(remote: remote, overPicture: true),
          ]),
        ),
      ]),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({required this.deck, required this.v, required this.e, required this.first});
  final Deck deck;
  final Map<String, dynamic> v, e;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final p = ((e['progress'] as num?) ?? 0).toDouble();
    final me = Watch.of(e);
    final ready = p >= 1;
    return Tap(
      onTap: () => playVideo(context, deck, v, episode: (e['index'] as num).toInt()),
      label: epName(e),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: t.line))),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(gradient: e['current'] == true ? kGrad : null, color: e['current'] == true ? null : t.tile, borderRadius: BorderRadius.circular(9)),
            child: Center(child: Text('${e['no']}', style: mono(11.5, w: 700, color: e['current'] == true ? kInk : t.text))),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(epName(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12.5, w: 700, color: t.text)),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(child: Bar(me.started ? me.frac : p, height: 3, color: me.started ? null : ready ? kDotReady : null)),
                const SizedBox(width: 7),
                Text(
                    me.done
                        ? 'Watched'
                        : me.started
                            ? leftText(me.pos, me.dur)
                            : ready
                                ? bytes((e['size'] as num?) ?? 0)
                                : '${(p * 100).floor()}% on the PC',
                    style: tx(10.5, w: 600, color: ready || me.started ? t.dim : t.accentInk)),
              ]),
            ]),
          ),
          if (deck.playlistsOk)
            Tap(
                onTap: () => showAddToPlaylist(context, deck,
                    id: v['id'] as String, file: (e['index'] as num).toInt(), label: v['music'] == true ? epName(e) : '${titleOf(v)} · ${epName(e)}'),
                label: 'Add to playlist',
                child: SizedBox(width: 36, height: 34, child: Center(child: Ico('playlist', size: 16, color: t.dim))))
          else
            const SizedBox(width: 10),
          Ico('play', size: 14, color: t.accentInk),
        ]),
      ),
    );
  }
}

/// "Watch anyway": a video paused on the PC still plays; the PC gets only what you watch, then pauses it again.
class _PausedSheet extends StatelessWidget {
  const _PausedSheet({required this.deck, required this.v});
  final Deck deck;
  final Map<String, dynamic> v;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final pct = (((v['progress'] as num?) ?? 0) * 100).floor();
    final blocked = deck.state['allPaused'] == true || deck.state['full'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          width: 70,
          height: 100,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 24, offset: Offset(0, 10))]),
          child: Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true, radius: 14),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titleOf(v), maxLines: 2, overflow: TextOverflow.ellipsis, style: sora(22, color: t.text)),
            const SizedBox(height: 6),
            Pill('Paused on the PC · $pct%', icon: 'pause', bg: const Color(0x29FBBF24), ink: t.amberInk, height: 26, size: 12, w: 800),
          ]),
        ),
      ]),
      const SizedBox(height: 18),
      Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'You can still watch it. The PC downloads '),
            TextSpan(text: 'only the parts you play', style: tx(15, w: 700, color: t.text)),
            const TextSpan(text: ', then pauses it again when you stop.'),
          ]),
          style: tx(15, color: t.text, height: 1.5)),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(18)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Ico(blocked ? 'alert' : 'info', size: 16, color: blocked ? t.amber : t.dim),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
                blocked
                    ? (deck.state['full'] == true
                        ? "The PC's disk space for videos is full: it can't get more of this one until there is room."
                        : 'The PC has everything paused: it can only play what it already has.')
                    : "If the PC has everything paused or its disk is full, it can't play until that changes.",
                style: tx(12.5, color: t.dim, height: 1.45)),
          ),
        ]),
      ),
      const SizedBox(height: 18),
      Btn('Watch anyway', icon: 'play', height: 54, size: 15.5, expand: true, onTap: () => Navigator.of(context).pop(true)),
      const SizedBox(height: 6),
      Btn('Not now', kind: 'text', height: 46, expand: true, onTap: () => Navigator.of(context).pop(false)),
    ]);
  }
}
