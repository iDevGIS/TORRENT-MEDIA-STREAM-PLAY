// The PC's library on the phone. Every phone sees every video and whether it is ready or how far it has downloaded;
// a Remote phone also sees the PC's speeds and peers and can pause (the PC checks the role on every command).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../deck/deck.dart';
import 'player_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<Map<String, dynamic>> videos = [];
  Map<String, dynamic> online = {};
  bool loading = true;
  String error = '';
  Timer? _tick;
  DeckStatus _was = DeckStatus.starting;

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    deck.addListener(_onDeck);
    _refresh();
    _tick = Timer.periodic(const Duration(seconds: 3), (_) => _refresh(quiet: true));
  }

  @override
  void dispose() {
    _tick?.cancel();
    deck.removeListener(_onDeck);
    super.dispose();
  }

  void _onDeck() {
    if (deck.status == DeckStatus.online && _was != DeckStatus.online) _refresh();
    if (deck.status == DeckStatus.blocked) {
      videos = [];          // blocked: the PC's library is not shown
      online = {};
    }
    _was = deck.status;
    if (mounted) setState(() {});
  }

  Future<void> _refresh({bool quiet = false}) async {
    if (deck.status != DeckStatus.online) return;
    final r = await deck.cmd('library');
    if (!mounted) return;
    setState(() {
      loading = false;
      if (r.ok) {
        videos = (r.r['videos'] as List? ?? []).cast<Map<String, dynamic>>();
        error = '';
      } else if (!quiet) {
        error = errorText(r.err ?? '');
      }
      online = (deck.state['online'] as Map?)?.cast<String, dynamic>() ?? {};
    });
  }

  void _open(Map<String, dynamic> v) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _VideoSheet(deck: deck, video: v, onChanged: _refresh));

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final status = deck.status;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(deck.pcName.isEmpty ? 'Your PC' : deck.pcName,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: t.text)),
                      const SizedBox(height: 4),
                      Row(children: [
                        Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: status == DeckStatus.online ? t.green : status == DeckStatus.blocked ? const Color(0xFFE5484D)
                                    : status == DeckStatus.connecting ? t.amber : t.dim)),
                        const SizedBox(width: 6),
                        Text(
                            switch (status) {
                              DeckStatus.online => deck.isRemote ? 'Connected · Remote' : 'Connected · Viewer',
                              DeckStatus.connecting => 'Connecting…',
                              DeckStatus.blocked => 'Blocked by the PC',
                              _ => 'Offline · trying again',
                            },
                            style: TextStyle(fontSize: 13, color: t.dim)),
                      ]),
                    ]),
                  ),
                  IconButton(
                    icon: Icon(Icons.settings_outlined, color: t.text),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(deck: deck))),
                  ),
                ]),
              ),
            ),
            if (deck.isRemote && online.isNotEmpty) SliverToBoxAdapter(child: _OnlineCard(deck: deck, online: online, onChanged: _refresh)),
            if (status == DeckStatus.blocked)
              SliverFillRemaining(hasScrollBody: false, child: _Blocked(until: deck.blockedUntil))
            else if (status != DeckStatus.online && videos.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text("Can't reach the PC. Is the app open there, and this phone on the same Wi-Fi?",
                        textAlign: TextAlign.center, style: TextStyle(color: t.dim, fontSize: 15, height: 1.4)),
                  ),
                ),
              )
            else if (loading)
              const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
            else if (videos.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text(error.isNotEmpty ? error : 'No videos on the PC yet.', style: TextStyle(color: t.dim))),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220, mainAxisSpacing: 16, crossAxisSpacing: 14, childAspectRatio: 0.62),
                  delegate: SliverChildBuilderDelegate((_, i) => _Poster(deck: deck, video: videos[i], onTap: () => _open(videos[i])),
                      childCount: videos.length),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

String stateText(Map<String, dynamic> v) {
  final p = ((v['progress'] as num?) ?? 0) * 100;
  return switch (v['state']) {
    'ready' => 'Ready',
    'downloading' => 'Downloading ${p.toStringAsFixed(p < 10 ? 1 : 0)} %',
    'paused' => p >= 100 ? 'Ready' : 'Paused on the PC · ${p.toStringAsFixed(0)} %',
    'waiting' => 'Getting ready…',
    'error' => 'Problem on the PC',
    _ => '${v['state']}',
  };
}

class _Poster extends StatelessWidget {
  const _Poster({required this.deck, required this.video, required this.onTap});
  final Deck deck;
  final Map<String, dynamic> video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final progress = (video['progress'] as num?)?.toDouble() ?? 0;
    final me = (video['me'] as Map?)?.cast<String, dynamic>() ?? {};
    final watched = me['d'] is num && (me['d'] as num) > 0 ? ((me['p'] as num) / (me['d'] as num)).clamp(0.0, 1.0) : 0.0;
    return GestureDetector(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(fit: StackFit.expand, children: [
              Container(color: t.tile),
              if (video['cover'] == true)
                Image.network(deck.coverUrl(video['id'] as String), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
              if (video['cover'] != true) Center(child: Icon(Icons.movie_outlined, size: 40, color: t.dim)),
              if (watched > 0)
                Align(alignment: Alignment.bottomLeft, child: FractionallySizedBox(widthFactor: watched, child: Container(height: 4, color: t.accent))),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Text(video['title'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.text, height: 1.25)),
        const SizedBox(height: 3),
        Text(stateText(video), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: video['state'] == 'ready' ? t.green : t.dim)),
        if (video['state'] != 'ready' && progress < 1)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: progress, minHeight: 3, backgroundColor: t.track, color: t.green)),
          ),
      ]),
    );
  }
}

class _OnlineCard extends StatelessWidget {
  const _OnlineCard({required this.deck, required this.online, required this.onChanged});
  final Deck deck;
  final Map<String, dynamic> online;
  final Future<void> Function({bool quiet}) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final paused = online['paused'] == true;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: t.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: t.line)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(paused ? 'Sharing paused' : 'Online', style: TextStyle(fontWeight: FontWeight.w700, color: paused ? t.amber : t.green)),
            const SizedBox(height: 4),
            Text('↓ ${bytes(online['down'] ?? 0)}/s   ↑ ${bytes(online['up'] ?? 0)}/s   ·   ${online['peers'] ?? 0} peers',
                style: TextStyle(color: t.text, fontSize: 13.5)),
          ]),
        ),
        IconButton.filledTonal(
          icon: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
          onPressed: () async {
            final r = await deck.cmd('pauseAll', {'paused': !paused});
            if (!r.ok && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(r.err ?? ''))));
            }
            await onChanged(quiet: true);
          },
        ),
      ]),
    );
  }
}

class _VideoSheet extends StatefulWidget {
  const _VideoSheet({required this.deck, required this.video, required this.onChanged});
  final Deck deck;
  final Map<String, dynamic> video;
  final Future<void> Function({bool quiet}) onChanged;

  @override
  State<_VideoSheet> createState() => _VideoSheetState();
}

class _VideoSheetState extends State<_VideoSheet> {
  Map<String, dynamic>? full;

  @override
  void initState() {
    super.initState();
    widget.deck.cmd('video', {'id': widget.video['id']}).then((r) {
      if (mounted && r.ok) setState(() => full = r.r);
    });
  }

  void _play([int episode = -1]) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PlayerScreen(deck: widget.deck, id: widget.video['id'] as String, title: widget.video['title'] as String? ?? '',
            episode: episode)));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final v = full ?? widget.video;
    final eps = (v['list'] as List? ?? []).cast<Map<String, dynamic>>();
    final me = (v['me'] as Map?)?.cast<String, dynamic>() ?? {};
    final resume = (me['p'] as num?)?.toDouble() ?? 0;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: eps.length > 1 ? 0.7 : 0.45,
      maxChildSize: 0.92,
      builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
        Text(v['title'] as String? ?? '', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: t.text)),
        const SizedBox(height: 6),
        Text('${stateText(v)} · ${bytes(v['size'] ?? 0)}', style: TextStyle(color: t.dim)),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: t.cta, foregroundColor: t.ctaInk, minimumSize: const Size.fromHeight(50)),
              onPressed: () => _play(),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(resume > 30 && me['w'] != true ? 'Continue' : 'Play'),
            ),
          ),
          if (widget.deck.isRemote) ...[
            const SizedBox(width: 10),
            IconButton.filledTonal(
              iconSize: 26,
              icon: Icon(v['pcState'] == 'paused' ? Icons.download_rounded : Icons.pause_rounded),
              onPressed: () async {
                final r = await widget.deck.cmd('pause', {'id': v['id'], 'paused': v['pcState'] != 'paused'});
                if (!r.ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(r.err ?? ''))));
                }
                await widget.onChanged(quiet: true);
                final again = await widget.deck.cmd('video', {'id': v['id']});
                if (mounted && again.ok) setState(() => full = again.r);
              },
            ),
          ],
        ]),
        if (widget.deck.isRemote && v['peers'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text('↓ ${bytes(v['down'] ?? 0)}/s · ↑ ${bytes(v['up'] ?? 0)}/s · ${v['peers']} peers · ${v['seeds']} seeds',
                style: TextStyle(color: t.dim, fontSize: 13)),
          ),
        if (eps.length > 1) ...[
          const SizedBox(height: 22),
          Text('Episodes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.text)),
          const SizedBox(height: 6),
          for (final e in eps)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(backgroundColor: t.tile, child: Text('${e['no']}', style: TextStyle(color: t.text))),
              title: Text(e['name'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.text, fontSize: 14)),
              subtitle: Text(((e['progress'] as num) >= 1) ? 'Ready · ${bytes(e['size'])}' : '${((e['progress'] as num) * 100).toStringAsFixed(0)} % · ${bytes(e['size'])}',
                  style: TextStyle(color: t.dim, fontSize: 12)),
              trailing: Icon(Icons.play_circle_outline_rounded, color: t.accent),
              onTap: () => _play(e['index'] as int),
            ),
        ],
      ]),
    );
  }
}


/// The PC turned this phone away (it stays paired): say until when; the app tries again by itself.
class _Blocked extends StatelessWidget {
  const _Blocked({required this.until});
  final DateTime? until;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    String two(int n) => n.toString().padLeft(2, '0');
    final u = until;
    final when = u == null
        ? 'until the PC unblocks it'
        : 'until ${DateUtils.isSameDay(u, DateTime.now()) ? '' : '${u.day}/${u.month} '}${two(u.hour)}:${two(u.minute)}';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFE5484D).withValues(alpha: 0.14)),
            child: const Icon(Icons.block, size: 30, color: Color(0xFFE5484D)),
          ),
          const SizedBox(height: 16),
          Text('This phone is blocked', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: t.text)),
          const SizedBox(height: 8),
          Text('The PC turns it away $when. It is still paired: it comes back on its own when the block ends.',
              textAlign: TextAlign.center, style: TextStyle(color: t.dim, fontSize: 14, height: 1.4)),
        ]),
      ),
    );
  }
}
