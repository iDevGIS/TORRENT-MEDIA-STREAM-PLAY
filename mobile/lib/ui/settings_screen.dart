// Settings (design 07): the PC this phone is paired with and the role the PC gave it, the phones on that PC,
// System / Light / Dark, playback, About. One version and build for Windows, Android and iOS (app/tools/version.py).
import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../deck/deck.dart';
import '../version.dart';
import 'cards.dart';
import 'kit.dart';
import 'pc_look.dart';
import 'pair_screen.dart';
import 'pcs_sheet.dart';
import 'quality_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<Map<String, dynamic>> phones = const [];
  Timer? _poll;

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _fetch();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _fetch());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    final r = await deck.cmd('phones');
    if (mounted && r.ok) setState(() => phones = ((r.r['phones'] as List?) ?? const []).cast<Map<String, dynamic>>());
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final me = phones.where((p) => p['you'] == true).firstOrNull;
        final on = phones.where((p) => p['online'] == true).length;
        final remote = deck.isRemote;
        return ListView(padding: EdgeInsets.fromLTRB(14, MediaQuery.paddingOf(context).top + 4, 14, 110), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Row(children: [
              Expanded(child: Text('Settings', style: sora(22, color: t.text))),
              Text('TMSP Deck $kAppVersion', style: tx(11, w: 600, color: t.dim)),
            ]),
          ),
          // the PC this phone is paired with
          Glass(
            shadow: true,
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                PcLook(icon: deck.pcIcon, color: deck.pcColor, size: 38, radius: 11),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(deck.pcName.isEmpty ? 'Your PC' : deck.pcName, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(14, w: 700, color: t.text)),
                    Row(children: [
                      Container(width: 6, height: 6, decoration: BoxDecoration(color: linkDot(deck), shape: BoxShape.circle)),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                            [
                              deck.status == DeckStatus.online
                                  ? 'Online · ${switch (deck.via) { 'relay' => 'relay', 'p2p' => 'P2P', _ => 'direct' }}'
                                  : linkText(deck),
                              if (me != null && ((me['paired'] as num?) ?? 0) > 0) 'paired ${dayText(me['paired'] as num)}',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tx(11, color: t.dim)),
                      ),
                    ]),
                  ]),
                ),
                RoleChip(remote: remote, height: 24),
              ]),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(12)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Ico('lock', size: 13, color: t.dim, stroke: 2.2),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        remote
                            ? 'This phone is a Remote: it can also stop and start videos and set speed limits. Only the PC changes roles.'
                            : 'Your role is set on the PC. Ask its owner to switch you between Viewer and Remote.',
                        style: tx(11, color: t.dim, height: 1.4)),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              _Row(
                icon: 'phone',
                label: 'Phones on this PC',
                value: phones.isEmpty ? null : remote ? '$on of ${phones.length} online' : 'this phone',
                dot: remote && phones.isNotEmpty,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PhonesScreen(deck: deck))),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                    child: Btn(deck.pcs.length > 1 ? 'Switch PC · ${deck.pcs.length}' : 'Switch PC',
                        kind: 'tile', height: 36, size: 12.5, expand: true, onTap: () => showPcSwitcher(context, deck))),
                const SizedBox(width: 8),
                Expanded(
                  child: Btn('Pair another PC',
                      height: 36,
                      size: 12.5,
                      expand: true,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PairScreen(deck: deck, again: true)))),
                ),
              ]),
            ]),
          ),
          groupLabel(context, 'Appearance'),
          Glass(
            padding: const EdgeInsets.all(10),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                for (final (m, icon, label) in const [
                  (ThemeMode.system, 'auto', 'System'),
                  (ThemeMode.light, 'sun', 'Light'),
                  (ThemeMode.dark, 'moon', 'Dark'),
                ]) ...[
                  if (m != ThemeMode.system) const SizedBox(width: 6),
                  Expanded(
                    child: Tap(
                      onTap: () => deck.setTheme(m),
                      label: label,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 54,
                        decoration: BoxDecoration(
                          color: deck.themeMode == m ? t.cardSolid : Colors.transparent,
                          borderRadius: BorderRadius.circular(11),
                          boxShadow: deck.themeMode == m ? const [BoxShadow(color: Color(0x24141432), blurRadius: 8, offset: Offset(0, 2))] : null,
                        ),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Ico(icon, size: 17, color: deck.themeMode == m ? t.text : t.dim),
                          const SizedBox(height: 3),
                          Text(label, style: tx(11.5, w: 700, color: deck.themeMode == m ? t.text : t.dim)),
                        ]),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ),
          groupLabel(context, 'Playback'),
          Glass(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Column(children: [
              _Row(
                  icon: 'tune',
                  label: 'Default quality',
                  sub: 'For every video you open',
                  value: switch (deck.quality) { 'auto' => 'Auto', 'original' => 'Original', 'audio' => 'Audio only', final q => '${q}p' },
                  onTap: () async {
                    final q = await showQualitySheet(context, current: deck.quality, setting: true);
                    if (q != null) await deck.setQuality(q);
                  }),
              _Row(
                  icon: 'restart',
                  label: 'Resume where I stopped',
                  sub: 'Each phone keeps its own place',
                  toggle: deck.resumePlayback,
                  onToggle: deck.setResume,
                  sep: true),
              _Row(
                  icon: 'next',
                  label: 'Play the next episode',
                  sub: 'When an episode of a series ends',
                  toggle: deck.autoNext,
                  onToggle: deck.setAutoNext,
                  sep: true),
            ]),
          ),
          groupLabel(context, 'About'),
          Glass(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Column(children: [
              _Row(
                  icon: 'info',
                  label: 'About TMSP Deck',
                  value: kAppVersion,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AboutScreen(deck: deck)))),
              _Row(icon: 'doc', label: 'Open-source licences', sep: true, onTap: () => showLicensePage(context: context, applicationName: 'TMSP Deck')),
            ]),
          ),
          const SizedBox(height: 18),
          Text('TMSP Deck $kAppVersion ($kAppBuild) · for videos you own or have the rights to share',
              textAlign: TextAlign.center, style: tx(11, color: t.dim, height: 1.5)),
        ]);
      },
    );
  }
}

/// A settings row: icon tile, label (and a line under it), then a value with ›, a switch, or nothing.
class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.label, this.sub, this.value, this.onTap, this.toggle, this.onToggle, this.sep = false, this.dot = false});
  final String icon, label;
  final String? sub, value;
  final VoidCallback? onTap;
  final bool? toggle;
  final ValueChanged<bool>? onToggle;
  final bool sep, dot;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Tap(
      onTap: toggle != null ? () => onToggle?.call(!toggle!) : onTap,
      label: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(border: sep ? Border(top: BorderSide(color: t.line)) : null),
        child: Row(children: [
          Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(9)),
              child: Center(child: Ico(icon, size: 16, color: t.accentInk))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: tx(13.5, w: 600, color: t.text)),
              if (sub != null) Text(sub!, style: tx(11, color: t.dim)),
            ]),
          ),
          if (toggle != null)
            Toggle(on: toggle!, onChanged: (v) => onToggle?.call(v))
          else ...[
            if (dot) ...[Container(width: 6, height: 6, decoration: const BoxDecoration(color: kDotReady, shape: BoxShape.circle)), const SizedBox(width: 5)],
            if (value != null) Text(value!, style: tx(12, color: t.dim)),
            const SizedBox(width: 4),
            Ico('chevR', size: 14, color: t.dim, stroke: 2.2),
          ],
        ]),
      ),
    );
  }
}

// -- About (07c) -----------------------------------------------------------------------------------------------------
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(seconds: 16))..repeat();

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final deck = widget.deck;
    final pcVer = deck.state['version'] as String? ?? '';
    final same = pcVer.isEmpty || '$pcVer (${deck.state['build']})' == '$kAppVersion ($kAppBuild)';
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(10, 2, 10, 30), children: [
            Row(children: [BackBtn(onTap: () => Navigator.of(context).pop()), Text('About', style: tx(15, w: 700, color: t.text))]),
            const SizedBox(height: 18),
            Center(
              child: SizedBox(
                width: 112,
                height: 112,
                child: Stack(alignment: Alignment.center, children: [
                  RotationTransition(
                    turns: a,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                      child: Container(
                        width: 100,
                        height: 100,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(40),
                          gradient: const SweepGradient(colors: [Color(0x73B8ACF5), Color(0x73A9DCE8), Color(0x73F0A6C8), Color(0x73B8ACF5)]),
                        ),
                      ),
                    ),
                  ),
                  const Logo(size: 84, radius: 24),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Center(child: Text('TMSP Deck', style: sora(22, color: t.text))),
            const SizedBox(height: 2),
            Center(child: Text("Watch your PC's videos on your phone", style: tx(12, color: t.dim))),
            const SizedBox(height: 10),
            Center(child: Text('Version $kAppVersion ($kAppBuild) · ${Platform.isIOS ? 'iOS' : 'Android'}', style: mono(12, color: t.dim))),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(children: [
                Glass(
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    PcLook(icon: deck.pcIcon.isEmpty ? 'screen' : deck.pcIcon, color: deck.pcColor, size: 30, radius: 9),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(deck.pcName.isEmpty ? 'Your PC' : deck.pcName, style: tx(13, w: 700, color: t.text)),
                        Text(
                            pcVer.isEmpty
                                ? 'TORRENT-MEDIA-STREAM-PLAY'
                                : 'TORRENT-MEDIA-STREAM-PLAY $pcVer · ${same ? 'the same version' : 'a different version'}',
                            style: tx(11, color: same ? t.dim : t.amber)),
                      ]),
                    ),
                  ]),
                ),
                if (!same) ...[
                  const SizedBox(height: 8),
                  Text('Update the older one so the PC and this phone keep working together.', style: tx(11.5, color: t.amber)),
                ],
                const SizedBox(height: 10),
                Glass(
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Column(children: [
                    _AboutRow(icon: 'doc', label: 'Open-source licences', onTap: () => showLicensePage(context: context, applicationName: 'TMSP Deck')),
                    _AboutRow(icon: 'shield', label: 'Privacy', sep: true, onTap: () => showDeckSheet(context, (ctx) => const _Privacy())),
                  ]),
                ),
                const SizedBox(height: 14),
                Text('Plays with libmpv through media_kit (open source, see licences).\nFonts: Sora, Inter and Geist Mono (SIL Open Font License).',
                    textAlign: TextAlign.center, style: tx(10.5, color: t.dim, height: 1.55)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({required this.icon, required this.label, required this.onTap, this.sep = false});
  final String icon, label;
  final VoidCallback onTap;
  final bool sep;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Tap(
      onTap: onTap,
      label: label,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(border: sep ? Border(top: BorderSide(color: t.line)) : null),
        child: Row(children: [
          Ico(icon, size: 16, color: t.accentInk),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: tx(13, w: 600, color: t.text))),
          Ico('chevR', size: 13, color: t.dim, stroke: 2.2),
        ]),
      ),
    );
  }
}

class _Privacy extends StatelessWidget {
  const _Privacy();

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    Widget line(String icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Ico(icon, size: 16, color: t.accentInk),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: tx(13, color: t.text, height: 1.45))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Privacy', style: sora(22, color: t.text)),
      const SizedBox(height: 12),
      line('pc', 'TMSP Deck talks only to the PC you paired it with, on your own network. There is no account and no server of ours.'),
      line('lock', 'Commands and the library are encrypted between this phone and the PC. The key is made when you pair and stays in this phone\'s secure storage.'),
      line('film', 'The video itself comes over plain HTTP on your network, at a random address the PC makes for each viewing.'),
      line('phone', 'The PC keeps this phone\'s name, model and system version for its Phones page, and where you are in each video.'),
      line('eye', 'No ads, no analytics, nothing sent anywhere else.'),
      const SizedBox(height: 6),
      Btn('Done', height: 50, expand: true, onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

// -- Phones on this PC (07d) -----------------------------------------------------------------------------------------
class PhonesScreen extends StatefulWidget {
  const PhonesScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<PhonesScreen> createState() => _PhonesScreenState();
}

class _PhonesScreenState extends State<PhonesScreen> {
  List<Map<String, dynamic>> phones = const [];
  String tab = 'all';
  final Set<int> open = {};
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _fetch();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _fetch());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    final r = await widget.deck.cmd('phones');
    if (mounted && r.ok) setState(() => phones = ((r.r['phones'] as List?) ?? const []).cast<Map<String, dynamic>>());
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final deck = widget.deck;
    final remote = deck.isRemote;
    final on = phones.where((p) => p['online'] == true).length;
    final ios = phones.where((p) => p['kind'] == 'ios').length;
    final android = phones.length - ios;
    final watching = phones.where((p) => (p['watching'] as String?)?.isNotEmpty == true).length;
    final old = phones.where((p) => ((p['build'] as num?) ?? 0) < kAppBuild).length;
    final rows = phones.where((p) => tab == 'all' || (tab == 'on') == (p['online'] == true)).toList();
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        SafeArea(
          bottom: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 12, 0),
              child: Row(children: [
                BackBtn(onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Phones on this PC', style: sora(19, color: t.text, height: 1.15)),
                    Text(remote ? '${deck.pcName} · ${phones.length} paired' : deck.pcName, style: tx(11, color: t.dim)),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 40), children: [
                if (remote) ...[
                  Glass(
                    shadow: true,
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        _Count(n: phones.length, label: 'Paired', color: t.text),
                        _Count(n: on, label: 'Online', color: t.green, dot: kDotReady),
                        _Count(n: phones.length - on, label: 'Offline', color: t.dim, dot: t.track),
                      ]),
                      if (phones.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: SizedBox(
                            height: 8,
                            child: Row(children: [
                              if (ios > 0) Expanded(flex: ios, child: const DecoratedBox(decoration: BoxDecoration(gradient: kAppleTile))),
                              if (ios > 0 && android > 0) const SizedBox(width: 2),
                              if (android > 0) Expanded(flex: android, child: const DecoratedBox(decoration: BoxDecoration(gradient: kDroidTile))),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(children: [
                          _Key(color: const Color(0xFFB8ACF5), text: 'iOS / iPadOS · $ios'),
                          const Spacer(),
                          _Key(color: const Color(0xFF9BE3BE), text: 'Android · $android', right: true),
                        ]),
                      ],
                      const SizedBox(height: 8),
                      Text('Watching now: $watching', style: tx(11, color: t.dim)),
                    ]),
                  ),
                  if (old > 0) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                          color: t.dark ? const Color(0x1FF3C27A) : const Color(0x29F3C27A),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0x66F3C27A))),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Ico('alert', size: 16, color: t.amber, stroke: 2.2),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(text: old == 1 ? '1 phone has an older TMSP Deck. ' : '$old phones have an older TMSP Deck. ', style: tx(11.5, w: 700, color: t.text)),
                            TextSpan(text: 'It still plays videos; update it to keep everything working.', style: tx(11.5, color: t.dim)),
                          ])),
                        ),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      for (final (k, label, n) in [('all', 'All', phones.length), ('on', 'Online', on), ('off', 'Offline', phones.length - on)]) ...[
                        if (k != 'all') const SizedBox(width: 4),
                        Expanded(
                          child: Tap(
                            onTap: () => setState(() => tab = k),
                            label: label,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              height: 30,
                              decoration: BoxDecoration(
                                color: tab == k ? t.cardSolid : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: tab == k ? const [BoxShadow(color: Color(0x24141432), blurRadius: 8, offset: Offset(0, 2))] : null,
                              ),
                              child: Center(
                                child: Text.rich(TextSpan(children: [
                                  TextSpan(text: label, style: tx(12, w: 700, color: tab == k ? t.text : t.dim)),
                                  TextSpan(text: ' $n', style: tx(12, w: 700, color: (tab == k ? t.text : t.dim).withValues(alpha: .6))),
                                ])),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ]),
                  ),
                ],
                const SizedBox(height: 10),
                for (final (i, p) in rows.indexed) ...[
                  _PhoneRow(p: p, open: open.contains(i), onTap: () => setState(() => open.contains(i) ? open.remove(i) : open.add(i))),
                  const SizedBox(height: 8),
                ],
                if (!remote)
                  Glass(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(12)),
                          child: Center(child: Ico('lock', size: 18, color: t.dim))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('The other phones are hidden', style: tx(12, w: 700, color: t.text)),
                          Text("Only a Remote sees the other phones' names and models.", style: tx(11, color: t.dim)),
                        ]),
                      ),
                    ]),
                  ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(14)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Ico('info', size: 14, color: t.dim),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(
                            remote
                                ? 'Roles are set on the PC. To block or unpair a phone from here, open Phones and Link in the control room.'
                                : "Roles, blocking and unpairing are done on the PC: Phones in the app's sidebar.",
                            style: tx(11, color: t.dim, height: 1.45))),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.n, required this.label, required this.color, this.dot});
  final int n;
  final String label;
  final Color color;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Expanded(
      child: Column(children: [
        Text('$n', style: sora(26, color: color)),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (dot != null) ...[Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)), const SizedBox(width: 4)],
          Text(label, style: tx(10.5, w: 600, color: t.dim)),
        ]),
      ]),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.text, this.right = false});
  final Color color;
  final String text;
  final bool right;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final sq = Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)));
    final label = Text(text, style: tx(11, w: 600, color: t.text));
    return Row(children: right ? [label, const SizedBox(width: 5), sq] : [sq, const SizedBox(width: 5), label]);
  }
}

class _PhoneRow extends StatelessWidget {
  const _PhoneRow({required this.p, required this.open, required this.onTap});
  final Map<String, dynamic> p;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ios = p['kind'] == 'ios';
    final tablet = RegExp('ipad|tab', caseSensitive: false).hasMatch(p['model'] as String? ?? '');
    final online = p['online'] == true;
    final blocked = p['blocked'] == true;
    final watching = (p['watching'] as String?) ?? '';
    final isRemote = p['role'] == 'remote';
    final build = (p['build'] as num?)?.toInt() ?? 0;
    final status = blocked
        ? 'Blocked by the PC'
        : watching.isNotEmpty
            ? 'Watching $watching'
            : online
                ? 'Online now'
                : 'Last seen ${agoText((p['seen'] as num?) ?? 0).toLowerCase()}';
    return Glass(
      border: p['you'] == true ? t.accentInk.withValues(alpha: .45) : null,
      child: Opacity(
        opacity: online || p['you'] == true ? 1 : .72,
        child: Column(children: [
          Tap(
            onTap: onTap,
            label: p['name'] as String?,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Container(
                        decoration: BoxDecoration(gradient: ios ? kAppleTile : kDroidTile, borderRadius: BorderRadius.circular(12)),
                        child: Center(child: Ico(tablet ? 'tablet' : ios ? 'iphone' : 'android', size: 19, color: kInk))),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                            color: blocked ? kLive : watching.isNotEmpty ? const Color(0xFF9B8CF2) : online ? kDotReady : t.track,
                            shape: BoxShape.circle,
                            border: Border.all(color: t.cardSolid, width: 2)),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(child: Text(p['name'] as String? ?? 'Phone', maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(13.5, w: 700, color: t.text))),
                      if (p['you'] == true) ...[
                        const SizedBox(width: 6),
                        Container(
                          height: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(8)),
                          child: Center(child: Text('THIS PHONE', style: tx(9, w: 800, color: kInk))),
                        ),
                      ],
                    ]),
                    Text([if (p['model'] != p['name']) p['model'], p['os']].where((x) => (x as String?)?.isNotEmpty == true).join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11, color: t.dim)),
                    Text(status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tx(11, w: 600, color: blocked ? kLive : watching.isNotEmpty ? t.accentInk : online ? t.green : t.dim)),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Pill(isRemote ? 'Remote' : 'Viewer', icon: isRemote ? 'remote' : 'eye', height: 20, size: 10, ink: t.accentInk, bg: t.tile),
                  const SizedBox(height: 4),
                  Text(p['app'] as String? ?? '', style: mono(10, w: 600, color: build < kAppBuild ? t.amber : t.dim)),
                ]),
              ]),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: LayoutBuilder(builder: (context, c) {
                      final w = (c.maxWidth - 6) / 2;
                      return Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final (k, v) in [
                          ('Role', isRemote ? 'Remote' : 'Viewer'),
                          ('TMSP Deck', '${p['app'] ?? ''} (${p['build'] ?? ''})'),
                          ('Paired', dayText((p['paired'] as num?) ?? 0, year: true)),
                          ('Last seen', online ? 'Now' : agoText((p['seen'] as num?) ?? 0)),
                          ('Model', (p['model'] as String?)?.isNotEmpty == true ? p['model'] as String : '–'),
                          ('System', (p['os'] as String?)?.isNotEmpty == true ? p['os'] as String : '–'),
                        ])
                          Container(
                            width: w,
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                            decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(11)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(k, style: tx(10, w: 600, color: t.dim)),
                              Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, w: 700, color: t.text)),
                            ]),
                          ),
                      ]);
                    }),
                  ),
          ),
        ]),
      ),
    );
  }
}
