// The app once paired: Library, Remote (only for a phone the PC made a Remote) and Settings, under the design's
// floating tab bar (the picked tab is a gradient pill with its name; the others are icons). Live shows only while
// the PC has a live room open; the bar hides while you are in the room (its chat bar takes the bottom).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/share.dart';
import '../deck/deck.dart';
import 'kit.dart';
import 'library_screen.dart';
import 'live_screen.dart';
import 'player_screen.dart';
import 'remote_screen.dart';
import 'settings_screen.dart';

class Shell extends StatefulWidget {
  const Shell({super.key, required this.deck});
  final Deck deck;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  String tab = 'library';
  StreamSubscription<String>? _notes;
  DeckStatus _was = DeckStatus.starting;
  bool _wasLive = false, inRoom = false;

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _was = deck.status;
    _wasLive = deck.liveOn;
    _notes = deck.notices.listen((n) {
      if (!mounted) return;
      if (n == 'role:remote') toast(context, 'The PC made this phone a Remote', icon: 'remote', grad: kGrad);
      if (n == 'role:viewer') toast(context, 'This phone is a Viewer now', icon: 'eye', grad: kGrad);
      if (n.startsWith('unpaired:')) toast(context, '${n.substring(9)} unpaired this phone', icon: 'unlink', grad: kWarm);
    });
    deck.addListener(_onDeck);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _follow() : null); // the app was opened by a link
  }

  void _onDeck() {
    if (!mounted) return;
    if (deck.status == DeckStatus.online && _was == DeckStatus.offline) toast(context, 'Back in touch with ${deck.pcName}');
    _was = deck.status;
    if (tab == 'remote' && !deck.isRemote) tab = 'library';
    if (deck.liveOn && !_wasLive) toast(context, '${deck.pcName} is live', icon: 'live', grad: kGrad);
    if (!deck.liveOn && tab == 'live') {
      tab = 'library';
      inRoom = false;
    }
    _wasLive = deck.liveOn;
    setState(() {});
    _follow();
  }

  /// A share link this phone was sent: its video opens once the library of its PC is here.
  void _follow() {
    final g = deck.wanted;
    if (g == null || deck.status != DeckStatus.online || !deck.loaded || shareKey(deck.pc?.share ?? '') != g.key) return;
    deck.wanted = null;
    final v = deck.video(g.id);
    if (v == null) return toast(context, "The video in this link isn't in ${deck.pcName}'s library.", icon: 'info', grad: kWarm);
    final many = ((v['episodes'] as num?)?.toInt() ?? 0) >= 2;
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst); // a player or a sheet that was open
    nav.push(MaterialPageRoute(
        builder: (_) => PlayerScreen(deck: deck, id: g.id, episode: many ? g.track : -1, at: g.t >= 0 ? g.t.toDouble() : null)));
  }

  @override
  void dispose() {
    _notes?.cancel();
    deck.removeListener(_onDeck);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      ('library', 'home', 'Library'),
      if (deck.liveOn) ('live', 'live', 'Live'),
      if (deck.isRemote) ('remote', 'remote', 'Remote'),
      ('settings', 'gear', 'Settings'),
    ];
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        Positioned.fill(
          child: IndexedStack(index: tabs.indexWhere((x) => x.$1 == tab).clamp(0, tabs.length - 1), children: [
            LibraryScreen(deck: deck, onLive: () => setState(() => tab = 'live')),
            if (deck.liveOn)
              LiveScreen(
                deck: deck,
                onRoom: (v) => setState(() => inRoom = v),
                onLeave: () => setState(() => tab = 'library'),
              ),
            if (deck.isRemote) RemoteScreen(deck: deck),
            SettingsScreen(deck: deck),
          ]),
        ),
        if (!(tab == 'live' && inRoom))
        Positioned(
          left: 20,
          right: 20,
          bottom: 18 + MediaQuery.paddingOf(context).bottom * .6,
          child: _TabBar(tabs: tabs, current: tab, onPick: (k) => setState(() => tab = k)),
        ),
      ]),
    );
  }
}

/// The tab you are on: a deeper take on the brand gradient, so white ink reads on it (the pastel kGrad looked white).
const _active = LinearGradient(
    begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A66EE), Color(0xFF5A7FEA), Color(0xFF3FA3D0)], stops: [0, .55, 1]);

class _TabBar extends StatelessWidget {
  const _TabBar({required this.tabs, required this.current, required this.onPick});
  final List<(String, String, String)> tabs;
  final String current;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Glass(
      radius: 28,
      blur: true,
      color: t.tabBg,
      shadow: true,
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        height: 44,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (k, icon, label) in tabs)
            Expanded(
              flex: k == current ? 22 : 10,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2), // the design's 4 px gap
                child: Tap(
                  onTap: () => onPick(k),
                  label: label,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      gradient: k == current ? _active : null,
                      border: k == current ? Border.all(color: const Color(0x40FFFFFF)) : null,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: k == current ? const [BoxShadow(color: Color(0x596A5CE0), blurRadius: 18, offset: Offset(0, 6))] : null,
                    ),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Ico(icon, size: 18, color: k == current ? Colors.white : t.dim),
                      if (k == current) ...[
                        const SizedBox(width: 6),
                        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.clip, style: tx(12.5, w: 700, color: Colors.white))),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
