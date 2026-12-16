// Playlists: this phone's own lists of things to play from the PC (videos, single episodes, single songs, mixed and
// in your order). They are kept on the PC with this phone's watch positions (pl.* commands), so they are still there
// after the app is installed again; another phone, a browser and the PC itself each have their own.
// PlaylistsScreen = every list; PlaylistScreen = one: Play, Shuffle, Repeat, rename, delete, rows you drag by the
// handle to reorder. showAddToPlaylist = the sheet behind every "Add to playlist".
import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/crossfade.dart';
import '../core/queue.dart';
import '../deck/deck.dart';
import 'cards.dart';
import 'kit.dart';
import 'player_screen.dart';

String itemsText(int n) => n == 1 ? '1 item' : '$n items';

/// A playlist's picture: the covers of its first items (four in a square, else the first), or the playlist mark.
class PlaylistArt extends StatelessWidget {
  const PlaylistArt({super.key, required this.deck, required this.art, this.radius = 14});
  final Deck deck;

  /// Cover keys from the PC (`<video>` or `<video>:<file>`), at most 4 used.
  final List<String> art;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    Widget one(String k) => Poster(id: k.split(':').first, cover: deck.coverUrl(k));
    final Widget inner;
    if (art.isEmpty) {
      inner = DecoratedBox(
          decoration: const BoxDecoration(gradient: kGrad),
          child: LayoutBuilder(builder: (_, c) => Center(child: Ico('playlist', size: c.maxWidth * .42, color: kInk, stroke: 1.9))));
    } else if (art.length < 4) {
      inner = one(art.first);
    } else {
      inner = Column(children: [
        for (final r in [0, 2])
          Expanded(child: Row(children: [for (final k in art.sublist(r, r + 2)) Expanded(child: SizedBox.expand(child: one(k)))])),
      ]);
    }
    return Container(
      foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), border: Border.all(color: t.line)),
      child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: inner),
    );
  }
}

List<String> artOf(Map<String, dynamic> p) => ((p['art'] as List?) ?? const []).cast<String>();

/// Asks for a playlist's name (a new one, or another for an old one); null = closed.
Future<String?> askPlaylistName(BuildContext context, {required String title, required String action, String initial = ''}) =>
    showDeckSheet<String>(context, (ctx) => _NameSheet(title: title, action: action, initial: initial));

class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.title, required this.action, required this.initial});
  final String title, action, initial;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final name = TextEditingController(text: widget.initial)..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _done() {
    final s = name.text.trim();
    if (s.isNotEmpty) Navigator.of(context).pop(s);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.title, style: sora(22, color: t.text)),
        const SizedBox(height: 14),
        Glass(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: TextField(
            controller: name,
            autofocus: true,
            maxLines: 1,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            style: tx(15, w: 600, color: t.text),
            cursorColor: t.accentInk,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _done(),
            decoration: InputDecoration.collapsed(hintText: 'Its name', hintStyle: tx(15, color: t.dim)).copyWith(counterText: ''),
          ),
        ),
        const SizedBox(height: 12),
        Btn(widget.action, icon: 'check', height: 50, size: 15, expand: true, onTap: name.text.trim().isEmpty ? null : _done),
      ]),
    );
  }
}

/// "Add to playlist": pick one of this phone's playlists, or name a new one. [file] -2 = all of the video (a series'
/// episodes and an album's tracks each go in), else that file alone. [label] says what is going in.
Future<void> showAddToPlaylist(BuildContext context, Deck deck, {required String id, int file = -2, String label = ''}) async {
  await deck.refreshPlaylists();
  if (!context.mounted) return;
  if (!deck.playlistsOk) return showError(context, 'unknown_action');
  final pick = await showDeckSheet<String>(context, (ctx) {
    final t = Tok.of(ctx);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Add to playlist', style: sora(22, color: t.text)),
      if (label.isNotEmpty) ...[
        const SizedBox(height: 2),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12.5, color: t.dim)),
      ],
      const SizedBox(height: 14),
      for (final p in deck.playlists)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Tap(
            onTap: () => Navigator.of(ctx).pop(p['id'] as String),
            label: p['name'] as String? ?? '',
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
              decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(18), border: Border.all(color: t.line)),
              child: Row(children: [
                SizedBox(width: 44, height: 44, child: PlaylistArt(deck: deck, art: artOf(p), radius: 11)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p['name'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(14.5, w: 700, color: t.text)),
                    Text(itemsText((p['count'] as num?)?.toInt() ?? 0), style: tx(11.5, color: t.dim)),
                  ]),
                ),
                Ico('plus', size: 17, color: t.accentInk, stroke: 2.3),
              ]),
            ),
          ),
        ),
      Btn('New playlist', icon: 'plus', kind: deck.playlists.isEmpty ? 'grad' : 'glass', height: 48, size: 14, expand: true,
          onTap: () => Navigator.of(ctx).pop('')),
    ]);
  });
  if (pick == null || !context.mounted) return;
  var pid = pick, name = '';
  if (pid.isEmpty) {
    final n = await askPlaylistName(context, title: 'New playlist', action: 'Create and add');
    if (n == null || !context.mounted) return;
    final r = await deck.cmd('pl.new', {'name': n});
    if (!context.mounted) return;
    if (!r.ok) return showError(context, r.err);
    pid = r.r['id'] as String? ?? '';
    name = n;
  } else {
    name = deck.playlists.where((p) => p['id'] == pid).firstOrNull?['name'] as String? ?? '';
  }
  final r = await deck.playlistCmd('pl.add', {'id': pid, 'items': [[id, file]]});
  if (!context.mounted) return;
  if (!r.ok) return showError(context, r.err);
  final added = (r.r['added'] as num?)?.toInt() ?? 0;
  toast(context, added == 0 ? '"$name" has it already' : added == 1 ? 'Added to "$name"' : 'Added $added to "$name"', icon: added == 0 ? 'info' : 'check');
}

/// Plays a playlist's items from [start] (-1 = from the top, or anywhere when shuffle is on) in a player of its own.
Future<void> playQueue(BuildContext context, Deck deck, {required String id, required String name, required List<QueueItem> items, int start = -1}) async {
  final at = start >= 0 ? start : deck.queueShuffle && items.isNotEmpty ? Random().nextInt(items.length) : 0;
  final q = PlayQueue(id: id, name: name, items: items, start: at, shuffle: deck.queueShuffle);
  if (!q.settle()) return toast(context, 'Nothing in this playlist can play now', icon: 'alert', grad: kWarm);
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlayerScreen(deck: deck, id: q.now.id, episode: q.now.file, queue: q)));
  await deck.refresh();
}

/// Shuffle and Repeat as two small pills: lit while on. Used on the playlist screen and in the player.
class QueueModes extends StatelessWidget {
  const QueueModes({super.key, required this.deck, this.onShuffle, this.compact = false});
  final Deck deck;

  /// The player's queue follows the switch at once.
  final ValueChanged<bool>? onShuffle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    Widget mode(String icon, String label, bool on, VoidCallback onTap) => Tap(
          onTap: onTap,
          label: label,
          child: Container(
            height: compact ? 34 : 40,
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14),
            decoration: BoxDecoration(
              gradient: on ? kGrad : null,
              color: on ? null : t.glass,
              borderRadius: BorderRadius.circular(20),
              border: on ? null : Border.all(color: t.line),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Ico(icon, size: compact ? 16 : 17, color: on ? kInk : t.text),
              if (!compact) ...[const SizedBox(width: 7), Text(label, style: tx(13, w: 700, color: on ? kInk : t.text))],
            ]),
          ),
        );
    final rep = deck.queueRepeat;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      mode('shuffle', 'Shuffle', deck.queueShuffle, () {
        final on = !deck.queueShuffle;
        deck.setQueueShuffle(on);
        onShuffle?.call(on);
      }),
      const SizedBox(width: 8),
      mode(rep == 'one' ? 'repeatOne' : 'repeat', rep == 'one' ? 'Repeat one' : rep == 'all' ? 'Repeat all' : 'Repeat', rep != 'off',
          () => deck.setQueueRepeat(rep == 'off' ? 'all' : rep == 'all' ? 'one' : 'off')),
    ]);
  }
}

/// How long one song of a playlist fades into the next (player_screen.dart): 0 (off) to 15 seconds. The label
/// switches it off and back to the length used last; − and + move it a second. On a line of its own, under the
/// modes: it is too wide to stand beside them on a phone. Nothing on a PC that can't keep the ending song readable.
class CrossfadeStepper extends StatelessWidget {
  const CrossfadeStepper({super.key, required this.deck, this.top = 0, this.bottom = 0});
  final Deck deck;

  /// Room above and under it, only while it shows.
  final double top, bottom;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: deck,
        builder: (context, _) {
          if (!deck.fadeOk) return const SizedBox.shrink();
          final t = Tok.of(context);
          final s = deck.crossfade, on = s > 0;
          final ink = on ? kInk : t.text;
          Widget step(String icon, String label, int to) {
            final can = to >= 0 && to <= kFadeMax;
            return Tap(
              onTap: can ? () => deck.setCrossfade(to) : null,
              label: label,
              child: SizedBox(
                  width: 38, height: 36, child: Center(child: Opacity(opacity: can ? 1 : .35, child: Ico(icon, size: 15, color: ink)))),
            );
          }

          return Padding(
            padding: EdgeInsets.only(top: top, bottom: bottom),
            child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                gradient: on ? kGrad : null,
                color: on ? null : t.glass,
                borderRadius: BorderRadius.circular(20),
                border: on ? null : Border.all(color: t.line),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                step('minus', 'Shorter crossfade', s - 1),
                Tap(
                  onTap: () => deck.setCrossfade(on ? 0 : deck.crossfadeLast),
                  label: on ? 'Turn crossfade off' : 'Turn crossfade on',
                  child: SizedBox(
                    height: 36,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Ico('crossfade', size: 16, color: ink),
                      const SizedBox(width: 7),
                      Text(on ? 'Crossfade · $s s' : 'Crossfade off', style: tx(13, w: 700, color: ink)),
                    ]),
                  ),
                ),
                step('plus', 'Longer crossfade', s + 1),
              ]),
            ),
            ),
          );
        });
  }
}

/// "by Ann": whose a shared playlist is (pl.shared, pl.get); null = this phone's own.
String? byOf(Map<String, dynamic> p) {
  if (!p.containsKey('by') || p['mine'] == true) return null;
  final by = p['by'] as String? ?? '';
  return 'by ${by.isEmpty ? 'someone else' : by}';
}

/// Every playlist of this phone, the others' under them (to play, not to change), and a new one.
class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    deck.refreshPlaylists();
  }

  Future<void> _new() async {
    final name = await askPlaylistName(context, title: 'New playlist', action: 'Create');
    if (name == null || !mounted) return;
    final r = await deck.playlistCmd('pl.new', {'name': name});
    if (!mounted) return;
    if (!r.ok) return showError(context, r.err);
    await deck.refreshPlaylists();
    if (mounted) _open(r.r['id'] as String? ?? '', name);
  }

  void _open(String id, String name, [String? by]) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaylistScreen(deck: deck, id: id, name: name, by: by)));

  Widget _card(Tok t, Map<String, dynamic> p) {
    final by = byOf(p), name = p['name'] as String? ?? '';
    final count = itemsText((p['count'] as num?)?.toInt() ?? 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Tap(
        onTap: () => _open(p['id'] as String, name, by),
        label: name,
        child: Glass(
          radius: 20,
          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
          child: Row(children: [
            SizedBox(width: 64, height: 64, child: PlaylistArt(deck: deck, art: artOf(p))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: sora(15.5, color: t.text)),
                const SizedBox(height: 3),
                Text(by == null ? count : '$count · $by', maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, color: t.dim)),
              ]),
            ),
            Ico('chevR', size: 16, color: t.dim),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        ListenableBuilder(
          listenable: deck,
          builder: (context, _) {
            final lists = deck.playlists, shared = deck.sharedLists;
            return ListView(padding: EdgeInsets.fromLTRB(16, top + 8, 16, 40), children: [
              Row(children: [
                BackBtn(onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Playlists', style: sora(22, color: t.text)),
                    Text('Kept on ${deck.pcName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: t.dim)),
                  ]),
                ),
                RoundBtn('plus', label: 'New playlist', onTap: _new),
              ]),
              const SizedBox(height: 18),
              if (lists.isEmpty)
                Glass(
                  radius: 24,
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    SizedBox(width: 72, height: 72, child: PlaylistArt(deck: deck, art: const [], radius: 20)),
                    const SizedBox(height: 14),
                    Text('Make your first playlist', style: sora(17, color: t.text)),
                    const SizedBox(height: 6),
                    Text(
                        'Put videos, single episodes or single songs in it, from any album or series, in the order you like. '
                        'Every video, episode and track has Add to playlist.',
                        textAlign: TextAlign.center,
                        style: tx(13, color: t.dim, height: 1.45)),
                    const SizedBox(height: 16),
                    Btn('New playlist', icon: 'plus', height: 46, size: 14, onTap: _new),
                  ]),
                )
              else
                for (final p in lists) _card(t, p),
              if (shared.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('From others', style: sora(16, color: t.text)),
                    Text('Yours to play. Only their owner changes them.', style: tx(11.5, color: t.dim)),
                  ]),
                ),
                for (final p in shared) _card(t, p),
              ],
            ]);
          },
        ),
      ]),
    );
  }
}

/// One playlist: its head (picture, name, Play, Shuffle, Repeat, rename, delete) stays; its items scroll under it.
/// [by] = somebody else's ("by Ann"): it plays, with nothing to change it.
class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key, required this.deck, required this.id, this.name = '', this.by});
  final Deck deck;
  final String id, name;
  final String? by;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late String name = widget.name;
  late String? by = widget.by;
  List<QueueItem>? items; // null until loaded
  String error = '';
  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await deck.playlist(widget.id);
    if (!mounted) return;
    if (!r.ok) {
      if (items == null) setState(() => error = errorText(r.err ?? ''));
      return;
    }
    setState(() {
      error = '';
      name = r.r['name'] as String? ?? name;
      by = byOf(r.r);
      items = [for (final j in ((r.r['items'] as List?) ?? const []).cast<Map<String, dynamic>>()) QueueItem.from(j)];
    });
  }

  Future<void> _play(int at) async {
    final its = items;
    if (its == null) return;
    await playQueue(context, deck, id: widget.id, name: name, items: its, start: at);
    if (mounted) unawaited(_load()); // what is ready on the PC may have changed meanwhile
  }

  Future<void> _rename() async {
    final n = await askPlaylistName(context, title: 'Rename playlist', action: 'Save', initial: name);
    if (n == null || n == name || !mounted) return;
    final r = await deck.playlistCmd('pl.rename', {'id': widget.id, 'name': n});
    if (!mounted) return;
    if (!r.ok) return showError(context, r.err);
    setState(() => name = n);
  }

  Future<void> _delete() async {
    final yes = await showDeckSheet<bool>(context, (ctx) {
      final t = Tok.of(ctx);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Delete this playlist?', style: sora(22, color: t.text)),
        const SizedBox(height: 8),
        Text('"$name" goes. The videos in it stay on the PC.', style: tx(14, color: t.dim, height: 1.45)),
        const SizedBox(height: 18),
        Btn('Delete', icon: 'trash', kind: 'warm', height: 50, size: 15, expand: true, onTap: () => Navigator.of(ctx).pop(true)),
        const SizedBox(height: 6),
        Btn('Keep it', kind: 'text', height: 44, expand: true, onTap: () => Navigator.of(ctx).pop(false)),
      ]);
    });
    if (yes != true || !mounted) return;
    final r = await deck.playlistCmd('pl.delete', {'id': widget.id});
    if (!mounted) return;
    if (!r.ok) return showError(context, r.err);
    Navigator.of(context).pop();
  }

  Future<void> _remove(int at) async {
    final its = items;
    if (its == null || at >= its.length) return;
    setState(() => items = [...its]..removeAt(at));
    final r = await deck.playlistCmd('pl.remove', {'id': widget.id, 'at': at});
    if (!mounted) return;
    if (!r.ok) {
      showError(context, r.err);
      await _load();
    }
  }

  /// A row dragged from [from] lands at place [to] (its place once it is there, as pl.move counts).
  Future<void> _move(int from, int to) async {
    final its = items;
    if (its == null) return;
    if (to == from || to < 0 || to >= its.length) return;
    final next = [...its];
    next.insert(to, next.removeAt(from));
    setState(() => items = next);
    final r = await deck.playlistCmd('pl.move', {'id': widget.id, 'from': from, 'to': to});
    if (!mounted) return;
    if (!r.ok) {
      showError(context, r.err);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final its = items ?? const <QueueItem>[];
    final total = its.fold<double>(0, (a, i) => a + i.length);
    final art = [for (final i in its) if (i.art.isNotEmpty) i.art].take(4).toList();
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        Column(children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, top + 8, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                BackBtn(onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                if (by == null) ...[
                  RoundBtn('pen', label: 'Rename', onTap: _rename),
                  const SizedBox(width: 8),
                  RoundBtn('trash', label: 'Delete', onTap: _delete),
                ],
              ]),
              const SizedBox(height: 16),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: [
                    BoxShadow(color: t.dark ? const Color(0x66000000) : const Color(0x2E282846), blurRadius: 24, offset: const Offset(0, 10)),
                  ]),
                  child: PlaylistArt(deck: deck, art: art, radius: 18),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(by == null ? 'PLAYLIST' : 'PLAYLIST ${by!.toUpperCase()}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(10.5, w: 800, spacing: .8, color: t.accentInk)),
                    const SizedBox(height: 4),
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: sora(20, color: t.text, height: 1.12)),
                    const SizedBox(height: 5),
                    Text(items == null ? ' ' : total > 0 ? '${itemsText(its.length)} · ${clock(total)}' : itemsText(its.length), style: tx(12, color: t.dim)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: Btn('Play', icon: 'play', height: 46, size: 14.5, expand: true, onTap: its.any((i) => !i.gone) ? () => _play(-1) : null)),
                const SizedBox(width: 8),
                ListenableBuilder(listenable: deck, builder: (_, _) => QueueModes(deck: deck, compact: true)),
              ]),
              CrossfadeStepper(deck: deck, top: 10),
              const SizedBox(height: 10),
            ]),
          ),
          Expanded(
            child: items == null
                ? Center(
                    child: error.isEmpty
                        ? SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4, color: t.accentInk))
                        : Padding(padding: const EdgeInsets.all(24), child: Text(error, textAlign: TextAlign.center, style: tx(13.5, color: t.dim))))
                : its.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(28, 40, 28, 0),
                        child: Column(children: [
                          Text('Nothing in it yet', style: sora(16, color: t.text)),
                          const SizedBox(height: 6),
                          Text('Open a video, an episode or a track and tap Add to playlist.',
                              textAlign: TextAlign.center, style: tx(13, color: t.dim, height: 1.45)),
                        ]),
                      )
                    : ShaderMask(
                        shaderCallback: (r) => const LinearGradient(
                            begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black], stops: [0, .03])
                            .createShader(r),
                        blendMode: BlendMode.dstIn,
                        child: ReorderableListView.builder(
                          padding: const EdgeInsets.fromLTRB(8, 6, 8, 40),
                          buildDefaultDragHandles: false,
                          itemCount: its.length,
                          onReorderItem: _move,
                          // the row lifts as it is, without the default card behind it
                          proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
                          itemBuilder: (_, i) => QueueRow(
                            key: ValueKey('$i|${its[i].id}:${its[i].file}'),
                            deck: deck,
                            item: its[i],
                            onTap: its[i].gone ? null : () => _play(i),
                            leading: by != null
                                ? null
                                : ReorderableDragStartListener(
                                    index: i,
                                    child: SizedBox(width: 30, height: 44, child: Center(child: Ico('grip', size: 17, color: t.dim, stroke: 2.6))),
                                  ),
                            trailing: by != null
                                ? null
                                : Tap(
                                    onTap: () => _remove(i),
                                    label: 'Take out of the playlist',
                                    child: SizedBox(width: 34, height: 44, child: Center(child: Ico('close', size: 15, color: t.dim))),
                                  ),
                          ),
                        ),
                      ),
          ),
        ]),
      ]),
    );
  }
}

/// One item of a playlist: its cover (a square for a song, a wide frame for a video), title, what it is from, length.
class QueueRow extends StatelessWidget {
  const QueueRow({super.key, required this.deck, required this.item, this.onTap, this.leading, this.trailing, this.now = false});
  final Deck deck;
  final QueueItem item;
  final VoidCallback? onTap;
  final Widget? leading, trailing;

  /// It is the one that plays (the player's queue).
  final bool now;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final sub = item.gone
        ? 'Not on the PC any more'
        : [item.sub, if (!item.ready) 'still downloading on the PC'].where((s) => s.isNotEmpty).join(' · ');
    return Opacity(
      opacity: item.gone ? .5 : 1,
      child: Tap(
        onTap: onTap,
        label: item.title,
        child: Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
          decoration: BoxDecoration(
            color: now ? t.tile : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: now ? t.line : Colors.transparent),
          ),
          child: Row(children: [
            ?leading,
            if (leading == null) const SizedBox(width: 4),
            SizedBox(
              width: item.music ? 44 : 72,
              height: 44,
              child: Stack(fit: StackFit.expand, children: [
                Poster(id: item.id, cover: item.art.isEmpty ? '' : deck.coverUrl(item.art), music: item.music, radius: 9),
                if (now)
                  DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0x59000000), borderRadius: BorderRadius.circular(9)),
                    child: const Center(child: Ico('play', size: 15, color: Color(0xE6FFFFFF))),
                  ),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title.isEmpty ? 'A video that is gone' : item.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(13.5, w: 700, color: now ? t.accentInk : t.text)),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: t.dim)),
                ],
              ]),
            ),
            if (item.length > 0) ...[const SizedBox(width: 8), Text(clock(item.length), style: mono(11, color: t.dim))],
            trailing ?? const SizedBox(width: 8),
          ]),
        ),
      ),
    );
  }
}
