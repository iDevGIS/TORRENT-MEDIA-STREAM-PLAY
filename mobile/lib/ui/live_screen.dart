// The Live tab (design 06a): the PC's live room. Before joining, a card with the room and Join; in the room, the
// picture at the top (WebRTC, the same second as every phone), who is watching, the chat and the hearts.
// The PC runs the room (play, pause, seek, who may watch); this screen only watches and talks. Raised hands, voice
// and camera on stage come later, with the broadcast for rooms over 4 phones.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import '../deck/deck.dart';
import '../deck/live_rtc.dart';
import 'kit.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.deck, this.onLeave, this.onRoom});
  final Deck deck;

  /// In the room or not: the shell hides its tab bar while in it.
  final ValueChanged<bool>? onRoom;

  /// Leaving the room goes back to the Library tab.
  final VoidCallback? onLeave;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _Msg {
  const _Msg(this.who, this.text, {this.host = false, this.mine = false});
  final String who, text;
  final bool host, mine;
}

class _LiveScreenState extends State<LiveScreen> with TickerProviderStateMixin {
  LiveRtc? rtc;
  bool joining = false;
  bool _seated = false; // the PC has said this phone has a seat (its state lags the join's answer)
  String error = '';
  final chat = <_Msg>[];
  final hearts = <(int, double, AnimationController)>[];
  int _heartId = 0;
  final draft = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? _events;

  Deck get deck => widget.deck;
  Map<String, dynamic> get room => deck.live;

  @override
  void initState() {
    super.initState();
    _events = deck.events.listen(_onEvent);
    deck.addListener(_onDeck);
  }

  void _onDeck() {
    if (!mounted) return;
    // the room ended, or the PC moved this phone out: back to the card
    if (rtc != null && room['here'] == true) _seated = true;
    if (rtc != null && (!deck.liveOn || (_seated && room['here'] == false))) unawaited(_leave(tell: false));
    setState(() {});
  }

  void _onEvent(Map<String, dynamic> e) {
    if (!mounted || rtc == null) return;
    if (e['e'] == 'liveChat') {
      setState(() {
        chat.add(_Msg(e['who'] as String? ?? '', e['text'] as String? ?? '', host: e['host'] == true, mine: e['mine'] == true));
        if (chat.length > 30) chat.removeAt(0);
      });
    } else if (e['e'] == 'liveHeart') {
      _float();
    }
  }

  void _float() {
    if (hearts.length >= 8) return;
    final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
    final id = _heartId++;
    setState(() => hearts.add((id, math.Random().nextDouble() * 28 - 14, c)));
    c.forward().whenComplete(() {
      if (!mounted) return;
      setState(() => hearts.removeWhere((h) => h.$1 == id));
      c.dispose();
    });
  }

  Future<void> _join() async {
    if (joining) return;
    setState(() {
      joining = true;
      error = '';
    });
    try {
      final r = await LiveRtc.join(deck);
      if (!mounted) {
        await r.close();
        return;
      }
      chat.clear();
      _seated = false;
      setState(() => rtc = r);
      widget.onRoom?.call(true);
      unawaited(r.done.then((_) {
        if (mounted && identical(rtc, r)) {
          setState(() => rtc = null);
          widget.onRoom?.call(false);
        }
      }));
    } on TmspError catch (e) {
      if (mounted) setState(() => error = _why(e.code));
    } on Object {
      if (mounted) setState(() => error = _why('failed'));
    } finally {
      if (mounted) setState(() => joining = false);
    }
  }

  String _why(String code) => switch (code) {
        'full' => 'The room is full: ${room['seats'] ?? 4} phones are watching. A seat opens when one leaves.',
        'ended' => 'The video in this room has ended.',
        'not_found' => 'This room is not open to this phone.',
        'closed' || 'unreachable' => 'Not in touch with ${deck.pcName} right now.',
        _ => 'Could not join the room. Try again.',
      };

  Future<void> _leave({bool tell = true}) async {
    final r = rtc;
    setState(() => rtc = null);
    widget.onRoom?.call(false);
    if (tell) unawaited(deck.cmd('live.leave'));
    await r?.close();
  }

  void _send() {
    final t = draft.text.trim();
    if (t.isEmpty) return;
    draft.clear();
    unawaited(deck.cmd('live.chat', {'text': t}));
  }

  @override
  void dispose() {
    _events?.cancel();
    deck.removeListener(_onDeck);
    for (final h in hearts) {
      h.$3.dispose();
    }
    draft.dispose();
    unawaited(rtc?.close());
    if (rtc != null) unawaited(deck.cmd('live.leave'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => rtc == null
      ? _card(context)
      // Back in the room leaves the room (Android's back closed the whole app: the shell is the first route)
      : PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_leave());
          },
          child: _room(context),
        );

  // -- before joining ---------------------------------------------------------------------------------------------------
  Widget _card(BuildContext context) {
    final t = Tok.of(context);
    final on = deck.liveOn;
    final watching = (room['watching'] as num?)?.toInt() ?? 0;
    final seats = (room['seats'] as num?)?.toInt() ?? 4;
    return SafeArea(
      bottom: false,
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 18, 20, 120), children: [
        Text('Live', style: sora(30, color: t.text)),
        const SizedBox(height: 16),
        if (!on)
          Glass(
            radius: 22,
            padding: const EdgeInsets.all(18),
            child: Text('No live room right now. When ${deck.pcName} goes live, it shows here.', style: tx(14, color: t.dim, height: 1.4)),
          )
        else
          Glass(
            radius: 24,
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const _LiveChip(),
                const SizedBox(width: 8),
                Ico('eye', size: 14, color: t.dim),
                const SizedBox(width: 4),
                Text('$watching of $seats watching', style: tx(12.5, w: 700, color: t.dim)),
              ]),
              const SizedBox(height: 14),
              Text(room['name'] as String? ?? 'Live', style: sora(22, color: t.text)),
              const SizedBox(height: 3),
              Text('${room['title'] ?? ''} · hosted by ${deck.pcName}', style: tx(13, w: 600, color: t.dim)),
              if (room['paused'] == true) ...[
                const SizedBox(height: 8),
                Text('Paused for everyone right now', style: tx(12.5, w: 700, color: t.amberInk)),
              ],
              const SizedBox(height: 18),
              Btn(joining ? 'Joining…' : 'Join the room',
                  icon: 'live', expand: true, onTap: joining || room['full'] == true ? null : _join),
              if (room['full'] == true && error.isEmpty) ...[
                const SizedBox(height: 10),
                Text(_why('full'), style: tx(12.5, color: t.dim, height: 1.4)),
              ],
              if (error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(error, style: tx(12.5, w: 600, color: t.amberInk, height: 1.4)),
              ],
            ]),
          ),
      ]),
    );
  }

  // -- in the room ------------------------------------------------------------------------------------------------------
  Widget _room(BuildContext context) {
    final t = Tok.of(context);
    final r = rtc!;
    final top = MediaQuery.paddingOf(context).top;
    final w = MediaQuery.sizeOf(context).width;
    final videoH = math.max(w * 9 / 16, 220.0);
    final people = [for (final p in (room['people'] as List? ?? const [])) if (p is Map) p];
    return Stack(children: [
      Positioned.fill(child: Container(color: t.bg.withValues(alpha: .35))),
      // the picture
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: top + videoH + 40,
        child: Container(
          color: Colors.black,
          padding: EdgeInsets.only(top: top + 40),
          child: ValueListenableBuilder<bool>(
            valueListenable: r.showing,
            builder: (_, showing, _) => showing
                ? RTCVideoView(r.renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain)
                : Center(child: Text('Joining…', style: tx(13, w: 700, color: Colors.white70))),
          ),
        ),
      ),
      if (room['paused'] == true)
        Positioned(
          left: 0,
          right: 0,
          top: top + 40 + videoH / 2 - 18,
          child: Center(
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18)),
              child: Text('Paused for everyone', style: tx(13, w: 700, color: Colors.white)),
            ),
          ),
        ),
      // the top row: leave, LIVE, how many watch
      Positioned(
        top: top + 2,
        left: 14,
        right: 14,
        child: Row(children: [
          Tap(
            onTap: () async {
              await _leave();
              widget.onLeave?.call();
            },
            label: 'Leave the room',
            child: Container(
              width: 40,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(18)),
              child: const Ico('chevD', size: 20, color: Colors.white),
            ),
          ),
          const SizedBox(width: 8),
          const _LiveChip(),
          const SizedBox(width: 8),
          Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              const Ico('eye', size: 13, color: Colors.white),
              const SizedBox(width: 5),
              Text('${people.length}', style: tx(12, w: 700, color: Colors.white)),
            ]),
          ),
        ]),
      ),
      // the room: its name, who is in it, the chat
      Positioned(
        left: 0,
        right: 0,
        top: top + 40 + videoH,
        bottom: 0,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(room['name'] as String? ?? 'Live', style: sora(22, color: t.text)),
              Text('${room['title'] ?? ''} · hosted by ${deck.pcName}', style: tx(13, w: 600, color: t.dim)),
            ]),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 78,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final (i, p) in people.indexed) _Person(name: p['name'] as String? ?? '', you: p['you'] == true, tone: i),
            ]),
          ),
          Expanded(
            child: ListView(reverse: true, padding: const EdgeInsets.fromLTRB(14, 4, 14, 8), children: [
              for (final m in chat.reversed.take(30)) _Bubble(m),
            ]),
          ),
          if (room['chat'] != false || room['hearts'] != false) _bar(context),
        ]),
      ),
      // hearts float up the right side
      Positioned(
        right: 30,
        bottom: 110 + MediaQuery.paddingOf(context).bottom,
        width: 40,
        height: 260,
        child: IgnorePointer(
          child: Stack(clipBehavior: Clip.none, children: [
            for (final (id, dx, c) in hearts)
              AnimatedBuilder(
                key: ValueKey(id),
                animation: c,
                builder: (_, _) => Positioned(
                  left: 7 + dx * c.value,
                  bottom: c.value * 240,
                  child: Opacity(
                    opacity: (1 - c.value).clamp(0, 1),
                    child: Transform.scale(scale: .7 + c.value * .5, child: const Ico('heart', size: 26, color: Color(0xFFEE7B8C))),
                  ),
                ),
              ),
          ]),
        ),
      ),
    ]);
  }

  Widget _bar(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 6, 14, 14 + MediaQuery.paddingOf(context).bottom),
      child: Row(children: [
        if (room['chat'] != false)
          Expanded(
            child: Glass(
              radius: 25,
              padding: const EdgeInsets.fromLTRB(18, 5, 5, 5),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: draft,
                    maxLength: 300,
                    style: tx(14, color: t.text),
                    cursorColor: t.accentInk,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration.collapsed(hintText: 'Say something…', hintStyle: tx(14, color: t.dim)).copyWith(counterText: ''),
                  ),
                ),
                Tap(
                  onTap: _send,
                  label: 'Send',
                  child: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(20)),
                    child: const Ico('send', size: 16, color: kInk, stroke: 2.2),
                  ),
                ),
              ]),
            ),
          )
        else
          const Spacer(),
        if (room['hearts'] != false) ...[
          const SizedBox(width: 8),
          Tap(
            onTap: () => unawaited(deck.cmd('live.heart')),
            label: 'Send a heart',
            child: Glass(
              radius: 25,
              child: const SizedBox(width: 50, height: 50, child: Center(child: Ico('heart', size: 21, color: Color(0xFFEE7B8C)))),
            ),
          ),
        ],
      ]),
    );
  }
}

class _LiveChip extends StatelessWidget {
  const _LiveChip();

  @override
  Widget build(BuildContext context) => Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFF2788C), Color(0xFFF5A98A)]),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: kInk, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text('LIVE', style: tx(11, w: 800, color: kInk).copyWith(letterSpacing: 1)),
        ]),
      );
}

const _tones = [Color(0xFFA78BFA), Color(0xFF7FC8F8), Color(0xFF8CF0A6), Color(0xFFF5A98A)];

class _Person extends StatelessWidget {
  const _Person({required this.name, required this.you, required this.tone});
  final String name;
  final bool you;
  final int tone;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final c = _tones[tone % _tones.length];
    final shown = you ? 'You' : (name.isEmpty ? 'Phone' : name);
    return SizedBox(
      width: 72,
      child: Column(children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.withValues(alpha: .22),
            shape: BoxShape.circle,
            border: Border.all(color: you ? c : t.line, width: you ? 2 : 1),
          ),
          child: Text(shown.characters.first.toUpperCase(), style: sora(19, color: c)),
        ),
        const SizedBox(height: 5),
        Text(shown, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11, w: 700, color: you ? c : t.text)),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final _Msg m;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final c = m.host ? t.accentInk : _tones[m.who.hashCode.abs() % _tones.length];
    final name = m.mine ? 'You' : m.host ? 'Host' : (m.who.isEmpty ? 'Phone' : m.who);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          child: Text(name.characters.first.toUpperCase(), style: tx(12, w: 800, color: kInk)),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Glass(
            radius: 15,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: tx(11.5, w: 800, color: c)),
              Text(m.text, style: tx(12.5, color: t.text, height: 1.35)),
            ]),
          ),
        ),
      ]),
    );
  }
}
