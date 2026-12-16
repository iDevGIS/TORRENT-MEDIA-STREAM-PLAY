// The PC's library on the phone (design 03b): a picture header you can swipe that turns every 7 s (continue / new /
// downloading), the live room when it is open, Continue watching, then Series, Movies and Music in rows of wide frames
// (what is still downloading gets its own row first); See all opens the grid with the filters. Every phone sees every video and whether
// it is ready or how far it has downloaded; a Viewer never sees peers or speeds (the PC leaves them out).
import 'package:material_ui/material_ui.dart';

import '../deck/deck.dart';
import 'cards.dart';
import 'details_screen.dart';
import 'kit.dart';
import 'player_screen.dart';
import 'playlists_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.deck, this.onLive});
  final Deck deck;
  /// Opens the Live tab (the LIVE NOW card).
  final VoidCallback? onLive;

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
  final scroll = ScrollController();
  Deck get deck => widget.deck;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  /// Up to four pictures for the header: what you were watching, the newest ready one, one still downloading, more.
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
    for (final v in fresh) {
      if (out.length >= 4) break;
      if (!taken(v)) out.add((v, 'more'));
    }
    for (final v in vs) {
      if (out.length >= 4) break;
      if (!taken(v)) out.add((v, 'more'));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final vs = deck.videos;
        final top = MediaQuery.paddingOf(context).top;
        if (deck.status == DeckStatus.blocked) return _Blocked(deck: deck);
        if (!deck.loaded) return _Waiting(deck: deck);
        if (vs.isEmpty) return _Empty(deck: deck);
        final cont = vs.where((v) => Watch.of(v).started).toList()..sort((a, b) => Watch.of(b).at.compareTo(Watch.of(a).at));
        final byAdded = [...vs]..sort((a, b) => ((b['added'] as num?) ?? 0).compareTo((a['added'] as num?) ?? 0));
        bool busy(Map<String, dynamic> v) => v['state'] != 'ready';
        int eps(Map<String, dynamic> v) => (v['episodes'] as num?)?.toInt() ?? 0;
        final loading = byAdded.where(busy).toList();
        final series = byAdded.where((v) => !busy(v) && v['music'] != true && eps(v) > 1).toList();
        final movies = byAdded.where((v) => !busy(v) && v['music'] != true && eps(v) <= 1).toList();
        final music = byAdded.where((v) => !busy(v) && v['music'] == true).toList();
        final w = MediaQuery.sizeOf(context).width;
        Widget row(List<Map<String, dynamic>> list, {bool square = false}) => TileRow(gap: 12, children: [
              for (final v in list.take(20))
                _LandTile(deck: deck, v: v, width: square ? 128 : 176, square: square, onTap: () => openVideo(context, deck, v)),
            ]);
        final heroH = top + 452;
        final t = Tok.of(context);
        return Stack(children: [
          RefreshIndicator(
          onRefresh: deck.refresh,
          edgeOffset: top + 40,
          child: ListView(controller: scroll, padding: EdgeInsets.zero, physics: const AlwaysScrollableScrollPhysics(), children: [
            _Hero(deck: deck, slides: _slides(vs), height: heroH, onSearch: () => _all(context, search: true)),
            if (deck.status != DeckStatus.online) _OfflineStrip(deck: deck),
            if (deck.liveOn) _LiveCard(deck: deck, onTap: widget.onLive),
            if (cont.isNotEmpty) ...[
              const _Head('Continue watching'),
              if (cont.length == 1)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _ContinueCard(deck: deck, v: cont.first, width: w - 32, height: ((w - 32) * 9 / 16).clamp(0, 210)),
                )
              else
                TileRow(gap: 12, children: [for (final v in cont) _ContinueCard(deck: deck, v: v, width: 250, height: 141)]),
            ],
            if (loading.isNotEmpty) ...[_Head('Getting ready on your PC', count: loading.length), row(loading)],
            if (series.isNotEmpty) ...[_Head('Series', count: series.length), row(series)],
            if (movies.isNotEmpty) ...[_Head('Movies', count: movies.length), row(movies)],
            if (music.isNotEmpty) ...[_Head('Music', count: music.length), row(music, square: true)],
            // the playlists kept on the PC, a tile each: this phone's own, the others', and one to make another
            if (deck.playlistsOk) ...[
              _Head('Playlists',
                  count: deck.playlists.isEmpty && deck.sharedLists.isEmpty ? null : deck.playlists.length + deck.sharedLists.length,
                  onAll: () => _playlists(context)),
              TileRow(gap: 12, children: [
                for (final p in deck.playlists.take(20).followedBy(deck.sharedLists.take(20)))
                  _ListTile(
                      deck: deck,
                      p: p,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PlaylistScreen(deck: deck, id: p['id'] as String, name: p['name'] as String? ?? '', by: byOf(p))))),
                _ListTile(deck: deck, p: null, onTap: () => _playlists(context)),
              ]),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 26, 16, 0),
              child: Btn('See all ${vs.length} on your PC', icon: 'grid', kind: 'glass', height: 46, expand: true, size: 13.5, onTap: () => _all(context)),
            ),
            const SizedBox(height: 120),
          ]),
          ),
          // past the header, a veil under the status bar so the rows don't run into the clock
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top + 18,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: scroll,
                builder: (_, _) => Opacity(
                  opacity: scroll.hasClients ? ((scroll.offset - heroH + top + 80) / 60).clamp(0.0, 1.0) : 0,
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [t.bg, t.bg.withValues(alpha: .85), t.bg.withValues(alpha: 0)],
                              stops: const [0, .6, 1]))),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }

  void _playlists(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaylistsScreen(deck: deck)));

  void _all(BuildContext context, {bool search = false}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => AllScreen(deck: deck, search: search)));
}

/// A section's title and how many it holds.
class _Head extends StatelessWidget {
  const _Head(this.title, {this.count, this.onAll});
  final String title;
  final int? count;

  /// "See all" at the end of the line.
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 11),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(title, style: sora(17, color: t.text)),
        if (count != null) ...[
          const SizedBox(width: 8),
          Padding(padding: const EdgeInsets.only(bottom: 2), child: Text('$count', style: mono(12, w: 600, color: t.dim))),
        ],
        if (onAll != null) ...[
          const Spacer(),
          Tap(
            onTap: onAll,
            label: 'See all',
            child: Row(children: [
              Text('See all', style: tx(11.5, w: 700, color: t.accentInk)),
              const SizedBox(width: 3),
              Ico('chevR', size: 12, color: t.accentInk, stroke: 2.4),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// A playlist on Home: its picture (the covers of its first items), name and how many it holds; with no playlist
/// ([p] null), the tile that makes one.
class _ListTile extends StatelessWidget {
  const _ListTile({required this.deck, required this.p, required this.onTap});
  final Deck deck;
  final Map<String, dynamic>? p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final p = this.p;
    final name = p == null ? 'New playlist' : p['name'] as String? ?? '';
    return Tap(
      onTap: onTap,
      label: name,
      child: SizedBox(
        width: 128,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 128,
            height: 128,
            child: p == null
                ? Container(
                    decoration: BoxDecoration(color: t.glass, borderRadius: BorderRadius.circular(16), border: Border.all(color: t.line)),
                    child: Center(child: Ico('plus', size: 30, color: t.accentInk, stroke: 2.2)))
                : PlaylistArt(deck: deck, art: artOf(p), radius: 16),
          ),
          const SizedBox(height: 7),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(13, w: 700, color: t.text)),
          Text(p == null ? 'Your own order' : byOf(p) ?? itemsText((p['count'] as num?)?.toInt() ?? 0),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11, color: t.dim)),
        ]),
      ),
    );
  }
}

/// The header (design 03b): sharp pictures you can swipe, each slowly drawing closer while it shows; the bars along
/// the bottom fill with the time left on each, and turn by themselves every 7 s.
class _Hero extends StatefulWidget {
  const _Hero({required this.deck, required this.slides, required this.height, required this.onSearch});
  final Deck deck;
  final List<(Map<String, dynamic>, String)> slides;
  final double height;
  final VoidCallback onSearch;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> with SingleTickerProviderStateMixin {
  static const _start = 6000; // a multiple of 1-4 slides: page 0 is the first slide
  late final AnimationController run = AnimationController(vsync: this, duration: const Duration(seconds: 7))
    ..addStatusListener(_turned)
    ..forward();
  final PageController pages = PageController(initialPage: _start);
  int page = _start;

  void _turned(AnimationStatus s) {
    if (s == AnimationStatus.completed && mounted && widget.slides.length > 1 && pages.hasClients) {
      pages.nextPage(duration: const Duration(milliseconds: 700), curve: Curves.easeInOutCubic);
    }
  }

  @override
  void dispose() {
    run.dispose();
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deck = widget.deck;
    final top = MediaQuery.paddingOf(context).top;
    final n = widget.slides.length;
    return SizedBox(
      height: widget.height,
      child: Stack(children: [
        Positioned.fill(
          child: NotificationListener<ScrollNotification>(
            onNotification: (e) {
              if (e is ScrollStartNotification && e.dragDetails != null) run.stop();
              if (e is ScrollEndNotification && !run.isAnimating && run.value < 1) run.forward();
              return false;
            },
            child: PageView.builder(
              controller: pages,
              onPageChanged: (i) {
                setState(() => page = i);
                run.forward(from: 0);
              },
              itemBuilder: (context, i) {
                final (v, kind) = widget.slides[i % n];
                return _HeroPage(deck: deck, v: v, kind: kind, height: widget.height, run: i == page ? run : null);
              },
            ),
          ),
        ),
        Positioned(
          top: top + 5,
          left: 14,
          right: 14,
          child: Row(children: [
            Expanded(child: Align(alignment: Alignment.centerLeft, child: PcChip(deck: deck))),
            const SizedBox(width: 6),
            RoundBtn('search', overPicture: true, label: 'Search your library', onTap: widget.onSearch),
            const SizedBox(width: 6),
            RoleChip(remote: deck.isRemote, overPicture: true),
          ]),
        ),
        if (n > 1)
          Positioned(
            left: 18,
            right: 18,
            bottom: 2,
            child: Row(children: [
              for (var k = 0; k < n; k++) ...[
                if (k > 0) const SizedBox(width: 5),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => pages.animateToPage(page - page % n + k,
                        duration: const Duration(milliseconds: 500), curve: Curves.easeInOutCubic),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: _Segment(fill: k < page % n ? null : k == page % n ? run : const AlwaysStoppedAnimation(0.0)),
                    ),
                  ),
                ),
              ],
            ]),
          ),
      ]),
    );
  }
}

/// One bar under the header: full (null), filling with the slide's time, or empty.
class _Segment extends StatelessWidget {
  const _Segment({required this.fill});
  final Animation<double>? fill;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ink = t.dark ? Colors.white : t.text;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: ink.withValues(alpha: .18)),
          if (fill == null)
            ColoredBox(color: ink.withValues(alpha: .85))
          else
            AnimatedBuilder(
              animation: fill!,
              builder: (_, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fill!.value,
                child: const DecoratedBox(decoration: BoxDecoration(gradient: kGrad)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// One picture of the header: its tag, title, what it is, and Play / Resume.
class _HeroPage extends StatelessWidget {
  const _HeroPage({required this.deck, required this.v, required this.kind, required this.height, this.run});
  final Deck deck;
  final Map<String, dynamic> v;
  final String kind;
  final double height;
  final Animation<double>? run; // the slide showing now: it draws closer as its time runs

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final s = VState.of(context, v);
    final w = Watch.of(v);
    final pct = (((v['progress'] as num?) ?? 0) * 100).floor();
    final eps = (v['episodes'] as num?)?.toInt() ?? 0;
    final tag = switch (kind) {
      'continue' => 'CONTINUE WATCHING',
      'new' => 'NEW ON YOUR PC',
      'loading' => 'DOWNLOADING · $pct%',
      _ => s.kind == 'paused' ? 'PAUSED ON THE PC' : v['music'] == true ? 'MUSIC ON YOUR PC' : eps > 1 ? 'SERIES ON YOUR PC' : 'ON YOUR PC',
    };
    final lit = kind == 'continue' || kind == 'new';
    final meta = [
      if (s.kind != 'ready') s.label,
      if (eps > 1) countOf(v, eps),
      bytes((v['size'] as num?) ?? 0),
      'added ${dayText((v['added'] as num?) ?? 0)}',
    ].join('  ·  ');
    final pic = Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true);
    return Stack(children: [
      Positioned.fill(
        child: FadeHero(
          height: height,
          fadeFrom: .6,
          child: run == null
              ? pic
              : AnimatedBuilder(
                  animation: run!,
                  builder: (_, child) => Transform.scale(
                      scale: 1 + .08 * Curves.easeOut.transform(run!.value), alignment: const Alignment(.15, -.2), child: child),
                  child: pic,
                ),
        ),
      ),
      Positioned(
        left: 18,
        right: 18,
        bottom: 30,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              gradient: lit ? kGrad : null,
              color: lit ? null : s.kind == 'paused' ? const Color(0x52F3C27A) : const Color(0x660A0C14),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: const Color(0x33FFFFFF)),
            ),
            child: Center(widthFactor: 1, child: Text(tag, style: tx(9.5, w: 800, spacing: 1, color: lit ? kInk : Colors.white))),
          ),
          const SizedBox(height: 8),
          Text(titleOf(v),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: sora(31, color: t.text, height: 1.04).copyWith(shadows: [
                if (t.dark) const Shadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 2)),
              ])),
          const SizedBox(height: 6),
          if (kind == 'continue' && w.dur > 0) ...[
            Row(children: [
              SizedBox(width: 96, child: Bar(w.frac, height: 4, track: t.text.withValues(alpha: .2))),
              const SizedBox(width: 9),
              Flexible(child: Text(leftText(w.pos, w.dur), maxLines: 1, style: tx(12, w: 600, color: t.text))),
            ]),
            const SizedBox(height: 4),
          ],
          Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, w: 500, color: t.dim)),
          const SizedBox(height: 14),
          Row(children: [
            Btn(kind == 'continue' ? 'Resume' : s.kind == 'paused' ? 'Watch anyway' : 'Play',
                icon: 'play', kind: s.kind == 'paused' ? 'warm' : 'cta', height: 44, size: 14, onTap: () => playVideo(context, deck, v)),
            const SizedBox(width: 10),
            RoundBtn('info', size: 44, label: 'Details', onTap: () => openVideo(context, deck, v)),
          ]),
        ]),
      ),
    ]);
  }
}

/// "LIVE NOW": the PC's room is open to this phone; a tap goes to the Live tab.
class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.deck, this.onTap});
  final Deck deck;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final room = deck.live;
    final id = room['id'] as String? ?? '';
    final title = (room['title'] as String?)?.isNotEmpty == true ? room['title'] as String : (room['name'] as String? ?? 'Live');
    final watching = (room['watching'] as num?)?.toInt() ?? 0;
    final v = deck.videos.where((x) => x['id'] == id).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Tap(
        onTap: onTap,
        label: 'Join the live room',
        child: Container(
          padding: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(colors: [Color(0xFFF2788C), Color(0xFFF5A98A), Color(0xFFB8ACF5), Color(0xFFA9DCE8)]),
          ),
          child: Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(color: t.cardSolid, borderRadius: BorderRadius.circular(18.5)),
            child: Row(children: [
              SizedBox(
                width: 44,
                height: 44,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(child: Poster(id: id.isEmpty ? 'live' : id, cover: v == null ? '' : coverOf(deck, v), radius: 12)),
                  Positioned(
                    right: -3,
                    top: -3,
                    child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(color: kLive, shape: BoxShape.circle, border: Border.all(color: t.cardSolid, width: 2))),
                  ),
                ]),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('LIVE NOW', style: tx(9.5, w: 800, spacing: 1, color: const Color(0xFFEE8696))),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: title, style: tx(13.5, w: 700, color: t.text)),
                      TextSpan(text: '  ·  $watching watching', style: tx(12, w: 500, color: t.dim)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: const LinearGradient(colors: [Color(0xFFF2788C), Color(0xFFF5A98A)])),
                child: Text('Join', style: tx(12.5, w: 700, color: kInk)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A big "continue" card: the frame, a play button that resumes, the title and the time left over it.
class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.deck, required this.v, required this.width, required this.height});
  final Deck deck;
  final Map<String, dynamic> v;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final w = Watch.of(v);
    return Tap(
      onTap: () => openVideo(context, deck, v),
      label: titleOf(v),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: [
          BoxShadow(color: t.dark ? const Color(0x66000000) : const Color(0x2E282846), blurRadius: 24, offset: const Offset(0, 10)),
        ]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(fit: StackFit.expand, children: [
            Poster(id: v['id'] as String, cover: coverOf(deck, v), music: v['music'] == true),
            const DecoratedBox(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xB3000000)],
                        stops: [.35, 1]))),
            Positioned(
              left: 12,
              right: 12,
              bottom: 14,
              child: Row(children: [
                Tap(
                  onTap: () => playVideo(context, deck, v),
                  label: 'Resume',
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xF2FFFFFF),
                      shape: BoxShape.circle,
                      boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 14, offset: Offset(0, 4))],
                    ),
                    child: const Center(child: Padding(padding: EdgeInsets.only(left: 2), child: Ico('play', size: 18, color: kInk))),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(titleOf(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(14, w: 700, color: Colors.white)),
                    if (w.dur > 0)
                      Text(leftText(w.pos, w.dur), maxLines: 1, style: tx(11.5, w: 500, color: const Color(0xCCFFFFFF))),
                  ]),
                ),
              ]),
            ),
            Positioned(left: 0, right: 0, bottom: 0, child: Bar(w.frac, height: 4, track: const Color(0x40FFFFFF))),
          ]),
        ),
      ),
    );
  }
}

/// A video in the rows: its frame (16:9; square for an album), a badge only when it is not ready yet or new, the
/// episode count, then the title and what it is.
class _LandTile extends StatelessWidget {
  const _LandTile({required this.deck, required this.v, required this.width, required this.onTap, this.square = false});
  final Deck deck;
  final Map<String, dynamic> v;
  final double width;
  final VoidCallback onTap;
  final bool square;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final s = VState.of(context, v);
    final eps = (v['episodes'] as num?)?.toInt() ?? 0;
    final music = v['music'] == true;
    final watch = Watch.of(v);
    final fresh = s.kind == 'ready' && s.label.endsWith('new');
    final sub = s.kind != 'ready'
        ? s.label
        : [if (eps > 1) countOf(v, eps), bytes((v['size'] as num?) ?? 0)].join(' · ');
    final bar = s.kind != 'ready' ? s.pct : watch.started ? watch.frac : null;
    Widget chip(Widget child, {Color? bg, Gradient? grad}) => Container(
          height: 19,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, gradient: grad, borderRadius: BorderRadius.circular(10)),
          child: child,
        );
    return Tap(
      onTap: onTap,
      label: titleOf(v),
      child: SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          AspectRatio(
            aspectRatio: square ? 1 : 16 / 9,
            child: Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), boxShadow: [
                BoxShadow(color: t.dark ? const Color(0x59000000) : const Color(0x26282846), blurRadius: 18, offset: const Offset(0, 8)),
              ]),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(fit: StackFit.expand, children: [
                  Poster(id: v['id'] as String, cover: coverOf(deck, v), music: music),
                  if (s.kind != 'ready')
                    Positioned(
                      left: 6,
                      top: 6,
                      child: chip(
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 5, height: 5, decoration: BoxDecoration(color: s.dot, shape: BoxShape.circle)),
                            const SizedBox(width: 4),
                            Text(s.badge, style: tx(9.5, w: 800, color: Colors.white)),
                          ]),
                          bg: const Color(0x99080A12)),
                    )
                  else if (fresh)
                    Positioned(left: 6, top: 6, child: chip(Text('NEW', style: tx(9, w: 800, spacing: .8, color: kInk)), grad: kGrad)),
                  if (eps > 1)
                    Positioned(
                      right: 6,
                      bottom: 8,
                      child: chip(
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(music ? '$eps' : '$eps EP', style: tx(9.5, w: 800, color: kInk)),
                            if (music) ...[const SizedBox(width: 3), const Ico('note', size: 10, color: kInk, stroke: 2.4)],
                          ]),
                          bg: const Color(0xE6FFFFFF)),
                    ),
                  if (bar != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Bar(bar, height: 3, track: const Color(0x40FFFFFF), color: s.kind == 'ready' ? null : s.bar),
                    ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(titleOf(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12.5, w: 700, color: t.text)),
          const SizedBox(height: 1),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: tx(11, w: s.kind == 'ready' ? 500 : 600, color: s.kind == 'ready' ? t.dim : s.ink)),
        ]),
      ),
    );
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
