// The PC's library on the phone (design 03b): a picture header that turns every 5 s (continue / new / downloading),
// the filters, Continue watching, and On your PC (See all opens the grid). Every phone sees every video and whether
// it is ready or how far it has downloaded; a Viewer never sees peers or speeds (the PC leaves them out).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../deck/deck.dart';
import 'cards.dart';
import 'details_screen.dart';
import 'kit.dart';
import 'player_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

/// Which videos a filter keeps.
bool keeps(String f, Map<String, dynamic> v) => switch (f) {
      'ready' => v['state'] == 'ready',
      'loading' => v['state'] == 'downloading' || v['state'] == 'waiting',
      'paused' => v['state'] == 'paused' || v['state'] == 'error',
      _ => true,
    };

const kFilters = [('all', 'All'), ('ready', 'Ready'), ('loading', 'Downloading'), ('paused', 'Paused')];

/// A video's Details; an album opens straight on its player page (its tracks, ready to play: nothing plays yet).
void openVideo(BuildContext context, Deck deck, Map<String, dynamic> v) => Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => v['music'] == true
        ? PlayerScreen(deck: deck, id: v['id'] as String, start: false)
        : DetailsScreen(deck: deck, id: v['id'] as String)));

class _LibraryScreenState extends State<LibraryScreen> {
  String filter = 'all';
  int slide = 0;
  Timer? _turn;

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _turn = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() => slide++);
    });
  }

  @override
  void dispose() {
    _turn?.cancel();
    super.dispose();
  }

  /// Up to three pictures for the header: what you were watching, the newest ready one, one still downloading.
  List<(Map<String, dynamic>, String)> _slides(List<Map<String, dynamic>> vs) {
    final out = <(Map<String, dynamic>, String)>[];
    bool taken(Map<String, dynamic> v) => out.any((o) => o.$1['id'] == v['id']);
    final cont = vs.where((v) => Watch.of(v).started).toList()..sort((a, b) => Watch.of(b).at.compareTo(Watch.of(a).at));
    if (cont.isNotEmpty) out.add((cont.first, 'continue'));
    final fresh = vs.where((v) => v['state'] == 'ready' && !taken(v)).toList()
      ..sort((a, b) => ((b['added'] as num?) ?? 0).compareTo((a['added'] as num?) ?? 0));
    if (fresh.isNotEmpty) out.add((fresh.first, 'new'));
    final loading = vs.where((v) => v['state'] == 'downloading' && !taken(v)).toList();
    if (loading.isNotEmpty) out.add((loading.first, 'loading'));
    for (final v in vs) {
      if (out.length >= 3) break;
      if (!taken(v)) out.add((v, 'more'));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final vs = deck.videos;
        final top = MediaQuery.paddingOf(context).top;
        if (deck.status == DeckStatus.blocked) return _Blocked(deck: deck);
        if (!deck.loaded) return _Waiting(deck: deck);
        if (vs.isEmpty) return _Empty(deck: deck);
        final slides = _slides(vs);
        final cur = slides[slide % slides.length];
        final cont = vs.where((v) => Watch.of(v).started).toList()..sort((a, b) => Watch.of(b).at.compareTo(Watch.of(a).at));
        final mine = vs.where((v) => keeps(filter, v)).toList()
          ..sort((a, b) => ((b['added'] as num?) ?? 0).compareTo((a['added'] as num?) ?? 0));
        final heroH = 300 + top - 47;
        return RefreshIndicator(
          onRefresh: deck.refresh,
          edgeOffset: top + 40,
          child: ListView(padding: EdgeInsets.zero, physics: const AlwaysScrollableScrollPhysics(), children: [
            SizedBox(
              height: heroH + 30,
              child: Stack(children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: heroH,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 600),
                    child: FadeHero(
                        key: ValueKey(cur.$1['id']), height: heroH, child: Poster(id: cur.$1['id'] as String, cover: coverOf(deck, cur.$1), music: cur.$1['music'] == true, blur: 7)),
                  ),
                ),
                Positioned(
                  top: top + 5,
                  left: 14,
                  right: 14,
                  child: Row(children: [
                    Expanded(child: Align(alignment: Alignment.centerLeft, child: PcChip(deck: deck))),
                    const SizedBox(width: 6),
                    RoundBtn('search', overPicture: true, label: 'Search your library', onTap: () => _all(context, search: true)),
                    const SizedBox(width: 6),
                    RoleChip(remote: deck.isRemote, overPicture: true),
                  ]),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 44, // long titles grow upwards, never into the filters
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 450),
                    child: _Slide(
                        key: ValueKey('s${cur.$1['id']}'),
                        deck: deck,
                        v: cur.$1,
                        kind: cur.$2,
                        count: slides.length,
                        index: slide % slides.length,
                        onDot: (i) => setState(() => slide = i)),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SizedBox(
                    height: 30,
                    child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                      for (final (k, label) in kFilters) ...[
                        FilterChipT(label, n: vs.where((v) => keeps(k, v)).length, on: filter == k, onTap: () => setState(() => filter = k)),
                        const SizedBox(width: 6),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),
            if (deck.status != DeckStatus.online) _OfflineStrip(deck: deck),
            if (cont.isNotEmpty) ...[
              const SizedBox(height: 18),
              SectionHead('Continue watching', trailing: '${cont.length}'),
              const SizedBox(height: 10),
              TileRow(gap: 10, children: [for (final v in cont) ContinueTile(deck: deck, v: v, onTap: () => openVideo(context, deck, v))]),
            ],
            const SizedBox(height: 18),
            SectionHead('On your PC', trailing: 'See all ${vs.length}', onTrailing: () => _all(context)),
            const SizedBox(height: 10),
            if (mine.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('Nothing ${kFilters.firstWhere((f) => f.$1 == filter).$2.toLowerCase()} on the PC right now.',
                    style: tx(12.5, color: t.dim)),
              )
            else
              TileRow(children: [for (final v in mine.take(20)) PosterTile(deck: deck, v: v, onTap: () => openVideo(context, deck, v))]),
            const SizedBox(height: 110),
          ]),
        );
      },
    );
  }

  void _all(BuildContext context, {bool search = false}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => AllScreen(deck: deck, search: search, filter: filter)));
}

/// One picture of the header: its tag, title, what it is, and Play / Resume.
class _Slide extends StatelessWidget {
  const _Slide(
      {super.key, required this.deck, required this.v, required this.kind, required this.count, required this.index, required this.onDot});
  final Deck deck;
  final Map<String, dynamic> v;
  final String kind;
  final int count, index;
  final ValueChanged<int> onDot;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final s = VState.of(context, v);
    final w = Watch.of(v);
    final pct = (((v['progress'] as num?) ?? 0) * 100).floor();
    final tag = switch (kind) {
      'continue' => 'CONTINUE · ${leftText(w.pos, w.dur).toUpperCase()}',
      'new' => 'NEW ON YOUR PC',
      'loading' => 'DOWNLOADING · $pct%',
      _ => s.kind == 'paused' ? 'PAUSED ON THE PC' : 'ON YOUR PC',
    };
    final lit = kind == 'continue' || kind == 'new';
    final meta = [
      s.label,
      bytes((v['size'] as num?) ?? 0),
      if (((v['episodes'] as num?) ?? 0) > 1) countOf(v, (v['episodes'] as num).toInt()),
      'added ${dayText((v['added'] as num?) ?? 0)}',
    ].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          gradient: lit ? kGrad : null,
          color: lit ? null : s.kind == 'paused' ? const Color(0x52F3C27A) : const Color(0x590A0C14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Center(widthFactor: 1, child: Text(tag, style: tx(9.5, w: 800, spacing: .8, color: lit ? kInk : Colors.white))),
      ),
      const SizedBox(height: 6),
      Text(titleOf(v), maxLines: 2, overflow: TextOverflow.ellipsis, style: sora(26, color: t.text, height: 1.05)),
      const SizedBox(height: 4),
      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, w: 500, color: t.dim)),
      const SizedBox(height: 10),
      Row(children: [
        Btn(kind == 'continue' ? 'Resume' : s.kind == 'paused' ? 'Watch anyway' : 'Play',
            icon: 'play', kind: s.kind == 'paused' ? 'warm' : 'cta', height: 40, size: 13.5, onTap: () => playVideo(context, deck, v)),
        const SizedBox(width: 8),
        RoundBtn('info', size: 40, label: 'Details', onTap: () => openVideo(context, deck, v)),
        const Spacer(),
        for (var i = 0; i < count; i++)
          GestureDetector(
            onTap: () => onDot(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: i == index ? 18 : 6,
              height: 6,
              margin: const EdgeInsets.only(left: 5),
              decoration: BoxDecoration(color: i == index ? t.text : t.text.withValues(alpha: .3), borderRadius: BorderRadius.circular(3)),
            ),
          ),
      ]),
    ]);
  }
}

class _OfflineStrip extends StatelessWidget {
  const _OfflineStrip({required this.deck});
  final Deck deck;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Glass(
        radius: 18,
        color: t.toastBg,
        border: const Color(0x66F3C27A),
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(gradient: kWarm, borderRadius: BorderRadius.circular(11)),
              child: const Center(child: Ico('wifiOff', size: 17, color: kInk))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("Can't reach ${deck.pcName.isEmpty ? 'the PC' : deck.pcName}", style: tx(13, w: 700, color: t.text)),
              Text('Is the app open there, and this phone on the same Wi-Fi? Trying again…', style: tx(11, color: t.dim)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Before the first list arrives: the PC chip and a quiet line.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.deck});
  final Deck deck;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final off = deck.status == DeckStatus.offline;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 0),
        child: Column(children: [
          Row(children: [Flexible(child: PcChip(deck: deck, overPicture: false)), const Spacer(), RoleChip(remote: deck.isRemote)]),
          const Spacer(),
          Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(gradient: off ? kWarm : kGrad, shape: BoxShape.circle),
              child: Center(child: Ico(off ? 'wifiOff' : 'sync', size: 26, color: kInk))),
          const SizedBox(height: 14),
          Text(off ? "Can't reach the PC" : 'Getting the library…', style: sora(19, color: t.text)),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
                off ? 'Is the app open on the PC, and this phone on the same Wi-Fi? It keeps trying by itself.' : 'From ${deck.pcName}.',
                textAlign: TextAlign.center,
                style: tx(13, color: t.dim, height: 1.45)),
          ),
          const Spacer(flex: 2),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.deck});
  final Deck deck;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 0),
        child: Column(children: [
          Row(children: [Flexible(child: PcChip(deck: deck, overPicture: false)), const Spacer(), RoleChip(remote: deck.isRemote)]),
          const Spacer(),
          Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: t.tile, shape: BoxShape.circle),
              child: Center(child: Ico('film', size: 26, color: t.dim))),
          const SizedBox(height: 14),
          Text('No videos on the PC yet', style: sora(19, color: t.text)),
          const SizedBox(height: 6),
          Text('Add one in the app on the PC. It shows up here at once.', textAlign: TextAlign.center, style: tx(13, color: t.dim)),
          const Spacer(flex: 2),
        ]),
      ),
    );
  }
}

/// The PC turned this phone away (it stays paired): until when; the app tries again by itself.
class _Blocked extends StatelessWidget {
  const _Blocked({required this.deck});
  final Deck deck;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    String two(int n) => n.toString().padLeft(2, '0');
    final u = deck.blockedUntil;
    final when = u == null
        ? 'until the PC unblocks it'
        : 'until ${DateUtils.isSameDay(u, DateTime.now()) ? '' : '${dayText(u.millisecondsSinceEpoch / 1000)} '}${two(u.hour)}:${two(u.minute)}';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(children: [
          const Spacer(),
          Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(color: Color(0x24EE7B8C), shape: BoxShape.circle),
              child: const Center(child: Ico('block', size: 30, color: kLive))),
          const SizedBox(height: 16),
          Text('This phone is blocked', style: sora(20, color: t.text)),
          const SizedBox(height: 8),
          Text(
              '${deck.pcName.isEmpty ? 'The PC' : deck.pcName} turns it away $when. It is still paired: it comes back on its own when the block ends.',
              textAlign: TextAlign.center,
              style: tx(13.5, color: t.dim, height: 1.45)),
          const Spacer(flex: 2),
        ]),
      ),
    );
  }
}

// -- All videos (03d) ------------------------------------------------------------------------------------------------
class AllScreen extends StatefulWidget {
  const AllScreen({super.key, required this.deck, this.search = false, this.filter = 'all'});
  final Deck deck;
  final bool search;
  final String filter;

  @override
  State<AllScreen> createState() => _AllScreenState();
}

class _AllScreenState extends State<AllScreen> {
  late String filter = widget.filter;
  String q = '';
  bool grid = true;
  int sort = 0; // newest, A–Z, biggest
  final _q = TextEditingController();
  final _focus = FocusNode();

  static const _sorts = ['Newest', 'A–Z', 'Biggest'];

  @override
  void initState() {
    super.initState();
    if (widget.search) WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _clear() => setState(() {
        q = '';
        _q.clear();
      });

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final deck = widget.deck;
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: deck,
            builder: (context, _) {
              final all = deck.videos;
              final words = q.toLowerCase().split(' ').where((w) => w.isNotEmpty);
              final vs = all
                  .where((v) => keeps(filter, v))
                  .where((v) => words.every((w) => '${titleOf(v)} ${v['name']}'.toLowerCase().contains(w)))
                  .toList();
              vs.sort((a, b) => switch (sort) {
                    1 => titleOf(a).toLowerCase().compareTo(titleOf(b).toLowerCase()),
                    2 => ((b['size'] as num?) ?? 0).compareTo((a['size'] as num?) ?? 0),
                    _ => ((b['added'] as num?) ?? 0).compareTo((a['added'] as num?) ?? 0),
                  });
              final total = all.fold<num>(0, (a, v) => a + ((v['size'] as num?) ?? 0));
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 12, 0),
                  child: Row(children: [
                    BackBtn(onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('On your PC', style: sora(19, color: t.text, height: 1.15)),
                        Text('${all.length} videos · ${bytes(total)} on ${deck.pcName}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11, color: t.dim)),
                      ]),
                    ),
                    Segments<bool>(
                        items: const [(true, 'grid', null), (false, 'list', null)],
                        value: grid,
                        onPick: (g) => setState(() => grid = g),
                        height: 28),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(children: [
                    Expanded(
                      child: Glass(
                        radius: 19,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: SizedBox(
                          height: 36,
                          child: Row(children: [
                            Ico('search', size: 15, color: t.dim),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _q,
                                focusNode: _focus,
                                onChanged: (s) => setState(() => q = s),
                                style: tx(13.5, color: t.text),
                                cursorColor: t.accentInk,
                                decoration: InputDecoration.collapsed(hintText: 'Search your library', hintStyle: tx(13.5, color: t.dim)),
                              ),
                            ),
                            if (q.isNotEmpty)
                              Tap(
                                onTap: _clear,
                                label: 'Clear search',
                                child: Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(color: t.track, shape: BoxShape.circle),
                                    child: Center(child: Ico('close', size: 10, color: t.text, stroke: 3))),
                              ),
                          ]),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Btn(_sorts[sort], icon: 'sort', kind: 'glass', height: 38, size: 12, onTap: () => setState(() => sort = (sort + 1) % 3)),
                  ]),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 30,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                    for (final (k, label) in kFilters) ...[
                      FilterChipT(label, n: all.where((v) => keeps(k, v)).length, on: filter == k, onTap: () => setState(() => filter = k)),
                      const SizedBox(width: 6),
                    ],
                  ]),
                ),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
                    if (vs.isEmpty)
                      _NothingFound(q: q, onClear: () {
                        _clear();
                        setState(() => filter = 'all');
                      })
                    else if (grid)
                      LayoutBuilder(builder: (context, c) {
                        final w = (c.maxWidth - 20) / 3;
                        return Wrap(spacing: 10, runSpacing: 14, children: [
                          for (final v in vs)
                            SizedBox(width: w, child: PosterTile(deck: deck, v: v, width: null, onTap: () => openVideo(context, deck, v))),
                        ]);
                      })
                    else
                      Glass(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                        child: Column(children: [for (var i = 0; i < vs.length; i++) _ListRow(deck: deck, v: vs[i], first: i == 0)]),
                      ),
                    const SizedBox(height: 18),
                    _Space(deck: deck, total: total),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

class _ListRow extends StatelessWidget {
  const _ListRow({required this.deck, required this.v, required this.first});
  final Deck deck;
  final Map<String, dynamic> v;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final s = VState.of(context, v);
    return Tap(
      onTap: () => openVideo(context, deck, v),
      label: titleOf(v),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: t.line))),
        child: Row(children: [
          SizedBox(width: 40, height: 58, child: Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true, radius: 8)),
          const SizedBox(width: 11),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titleOf(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(13, w: 700, color: t.text)),
              Text('${bytes((v['size'] as num?) ?? 0)} · added ${dayText((v['added'] as num?) ?? 0)}', style: tx(11, color: t.dim)),
              const SizedBox(height: 5),
              Row(children: [
                Expanded(child: Bar(s.pct, height: 3, color: s.bar)),
                const SizedBox(width: 7),
                Text(s.label, style: tx(10.5, w: 700, color: s.ink)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _NothingFound extends StatelessWidget {
  const _NothingFound({required this.q, required this.onClear});
  final String q;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
      child: Column(children: [
        Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: t.tile, shape: BoxShape.circle),
            child: Center(child: Ico('search', size: 24, color: t.dim))),
        const SizedBox(height: 12),
        Text(q.isEmpty ? 'Nothing here' : 'Nothing called "$q" here', textAlign: TextAlign.center, style: tx(15, w: 700, color: t.text)),
        const SizedBox(height: 4),
        Text('This searches the videos already on your PC. Add new ones in the app on the PC.',
            textAlign: TextAlign.center, style: tx(12, color: t.dim, height: 1.45)),
        const SizedBox(height: 14),
        Btn(q.isEmpty ? 'Show all' : 'Clear search', kind: 'glass', height: 36, size: 12.5, onTap: onClear),
      ]),
    );
  }
}

/// Space on the PC: what its videos use, and the storage limit or the free space (only a Remote is told those).
class _Space extends StatelessWidget {
  const _Space({required this.deck, required this.total});
  final Deck deck;
  final num total;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final o = (deck.state['online'] as Map?)?.cast<String, dynamic>();
    final used = (o?['used'] as num?) ?? total;
    final limit = (o?['storageLimit'] as num?) ?? 0;
    final free = (o?['free'] as num?) ?? 0;
    final cap = limit > 0 ? limit : (o == null ? 0 : used + free);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text('Space on the PC', style: tx(11.5, w: 700, color: t.text))),
          Text(cap > 0 ? '${bytes(used)} of ${bytes(cap)}' : '${bytes(used)} of videos', style: tx(11.5, w: 600, color: t.dim)),
        ]),
        if (cap > 0) ...[const SizedBox(height: 7), Bar(used / cap, height: 5)],
      ]),
    );
  }
}
