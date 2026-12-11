// The Live tab (design 06a): the PC's live room. Before joining, a card with the room, how you show in it and Join;
// in the room, the picture at the top (WebRTC, the same second as every phone) with the room's subtitles drawn here in
// your own style, who is watching, the chat and the hearts. Each phone picks its own name, face and colour
// (live.profile), its sound can be off on this phone only, and every heart floats up on every screen in its sender's
// colour. The PC runs the room (play, pause, seek, who may watch); this screen only watches and talks.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import '../deck/deck.dart';
import '../deck/live_rtc.dart';
import 'kit.dart';
import 'sub_style_sheet.dart';

/// A face's colours: the same 8 as the PC's Theme.faceColors (live.profile's index).
const kFaceColors = [
  Color(0xFFA78BFA), Color(0xFF7FC8F8), Color(0xFF8CF0A6), Color(0xFFF5A98A),
  Color(0xFFF2788C), Color(0xFFFFD27A), Color(0xFF5EEAD4), Color(0xFFF0ABFC),
];

/// Faces to pick from (any emoji typed in works too) and the chat's quick row.
const kFaces = ['😎', '🍿', '🎬', '🦄', '🐱', '🐶', '🐼', '🦊', '🐸', '🐵', '🦁', '🐯', '👻', '🤖', '👽', '🎃',
  '🌸', '🌈', '⭐', '🔥', '🍕', '🍩', '🎧', '🎮'];
const kQuickEmoji = ['😂', '❤️', '🔥', '👏', '😍', '😮', '😢', '🎉', '👍', '🙏', '💯', '🍿'];

Color faceColor(int i) => kFaceColors[((i % kFaceColors.length) + kFaceColors.length) % kFaceColors.length];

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
  const _Msg(this.who, this.text, {this.face = '', this.pic = '', this.color = 0, this.host = false, this.mine = false});
  final String who, text, face, pic;
  final int color;
  final bool host, mine;
}

class _LiveScreenState extends State<LiveScreen> with TickerProviderStateMixin {
  LiveRtc? rtc;
  bool joining = false;
  bool _seated = false; // the PC has said this phone has a seat (its state lags the join's answer)
  String error = '';
  final chat = <_Msg>[];
  final hearts = <(int, double, Color, AnimationController)>[];
  int _heartId = 0;
  final draft = TextEditingController();
  final sub = ValueNotifier<String>('');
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
    switch (e['e']) {
      case 'liveChat':
        setState(() {
          chat.add(_Msg(e['who'] as String? ?? '', e['text'] as String? ?? '',
              face: e['face'] as String? ?? '', pic: e['pic'] as String? ?? '', color: (e['color'] as num?)?.toInt() ?? 0,
              host: e['host'] == true, mine: e['mine'] == true));
          if (chat.length > 30) chat.removeAt(0);
        });
      case 'liveHeart':
        // your own floated when you tapped; the others' float in their colour (the host's in the accent)
        if (e['mine'] != true) _float(e['host'] == true ? const Color(0xFFB9A8FF) : faceColor((e['color'] as num?)?.toInt() ?? 0));
      case 'liveSub':
        sub.value = e['text'] as String? ?? '';
    }
  }

  void _float(Color c) {
    if (hearts.length >= 14) return;
    final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
    final id = _heartId++;
    setState(() => hearts.add((id, math.Random().nextDouble() * 34 - 17, c, a)));
    a.forward().whenComplete(() {
      if (!mounted) return;
      setState(() => hearts.removeWhere((h) => h.$1 == id));
      a.dispose();
    });
  }

  void _heart() {
    _float(faceColor(deck.liveColor));
    unawaited(deck.cmd('live.heart'));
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
      sub.value = room['sub'] as String? ?? '';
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

  void _emoji(String e) {
    final v = draft.value;
    final at = v.selection.isValid ? v.selection.start : v.text.length;
    final end = v.selection.isValid ? v.selection.end : v.text.length;
    draft.value = TextEditingValue(
      text: v.text.replaceRange(at, end, e),
      selection: TextSelection.collapsed(offset: at + e.length),
    );
  }

  void _mute() {
    final m = !deck.liveMuted;
    rtc?.muted = m;
    unawaited(deck.setLiveMuted(m));
  }

  @override
  void dispose() {
    _events?.cancel();
    deck.removeListener(_onDeck);
    for (final h in hearts) {
      h.$4.dispose();
    }
    draft.dispose();
    sub.dispose();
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
              const SizedBox(height: 16),
              _Me(deck: deck, onTap: () => showLiveProfileSheet(context, deck)),
              const SizedBox(height: 16),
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
    final subsHere = room['subs'] == true;
    // a picture subtitle (PGS, VobSub): the PC draws it into the room's picture; the button stays, to say so
    final burned = room['burned'] == true;
    return Stack(children: [
      Positioned.fill(child: Container(color: t.bg.withValues(alpha: .35))),
      // the picture, and the room's subtitle drawn here in this phone's own style
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: top + videoH + 40,
        child: Container(
          color: Colors.black,
          padding: EdgeInsets.only(top: top + 40),
          child: Stack(fit: StackFit.expand, children: [
            ValueListenableBuilder<bool>(
              valueListenable: r.showing,
              builder: (_, showing, _) => showing
                  ? RTCVideoView(r.renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain)
                  : Center(child: Text('Joining…', style: tx(13, w: 700, color: Colors.white70))),
            ),
            if (subsHere && deck.liveSubs)
              IgnorePointer(
                child: ValueListenableBuilder<String>(
                  valueListenable: sub,
                  builder: (_, text, _) => text.isEmpty
                      ? const SizedBox.shrink()
                      : Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(12, 0, 12, videoH * (.04 + deck.subStyle.lift / 100)),
                            child: SubText(text, style: deck.subStyle, fontSize: SubtitleOverlay.sizeFor(videoH, deck.subStyle)),
                          ),
                        ),
                ),
              ),
          ]),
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
      // the top row: leave, LIVE, how many watch; this phone's sound and subtitles
      Positioned(
        top: top + 2,
        left: 14,
        right: 14,
        child: Row(children: [
          _Round(
            icon: 'chevD',
            label: 'Leave the room',
            onTap: () async {
              await _leave();
              widget.onLeave?.call();
            },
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
          const Spacer(),
          if (subsHere || burned) ...[
            _Round(icon: 'cc', label: 'Subtitles', on: burned || deck.liveSubs, onTap: () => burned ? _burnedSheet(context) : _subsSheet(context)),
            const SizedBox(width: 8),
          ],
          _Round(icon: deck.liveMuted ? 'mute' : 'volume', label: deck.liveMuted ? 'Sound on' : 'Sound off', on: !deck.liveMuted, onTap: _mute),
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
            height: 80,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final p in people)
                _Person(
                  name: p['name'] as String? ?? '',
                  face: p['face'] as String? ?? '',
                  color: (p['color'] as num?)?.toInt() ?? 0,
                  img: p['you'] == true ? deck.livePicBytes : deck.picOf(p['pic'] as String? ?? ''),
                  you: p['you'] == true,
                  onTap: p['you'] == true ? () => showLiveProfileSheet(context, deck) : null,
                ),
            ]),
          ),
          Expanded(
            child: ListView(reverse: true, padding: const EdgeInsets.fromLTRB(14, 4, 14, 8), children: [
              for (final m in chat.reversed.take(30)) _Bubble(m, img: m.mine ? deck.livePicBytes : deck.picOf(m.pic)),
            ]),
          ),
          if (room['chat'] != false || room['hearts'] != false) _bar(context),
        ]),
      ),
      // hearts float up the right side, from the heart button
      Positioned(
        right: 22,
        bottom: 70 + MediaQuery.paddingOf(context).bottom,
        width: 60,
        height: 320,
        child: IgnorePointer(
          child: Stack(clipBehavior: Clip.none, children: [
            for (final (id, dx, color, c) in hearts)
              AnimatedBuilder(
                key: ValueKey(id),
                animation: c,
                builder: (_, _) {
                  final v = Curves.easeOut.transform(c.value);
                  return Positioned(
                    left: 16 + dx * math.sin(c.value * math.pi * 1.5),
                    bottom: v * 300,
                    child: Opacity(
                      opacity: c.value < .65 ? 1 : ((1 - c.value) / .35).clamp(0, 1),
                      child: Transform.scale(
                        scale: c.value < .12 ? .4 + c.value / .12 * .8 : 1.2 - c.value * .25,
                        child: Ico('heart', size: 28, color: color),
                      ),
                    ),
                  );
                },
              ),
          ]),
        ),
      ),
    ]);
  }

  Future<void> _burnedSheet(BuildContext context) => showDeckSheet<void>(
        context,
        (ctx) {
          final t = Tok.of(ctx);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Subtitles', style: sora(20, color: t.text)),
            const SizedBox(height: 4),
            Text(
                "This video's subtitle is a picture, not text, so the PC draws it into the room's picture. "
                'Its look and size are the same for everyone and can\'t be changed or hidden on this phone. '
                'With a text subtitle, each phone draws it in its own style.',
                style: tx(13, color: t.dim, height: 1.4)),
          ]);
        },
      );

  Future<void> _subsSheet(BuildContext context) => showDeckSheet<void>(
        context,
        (ctx) => ListenableBuilder(
          listenable: deck,
          builder: (ctx, _) {
            final t = Tok.of(ctx);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Subtitles', style: sora(20, color: t.text)),
              const SizedBox(height: 4),
              Text('The room sends its subtitles as text: this phone draws them in its own style and size.',
                  style: tx(13, color: t.dim, height: 1.4)),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: Text('Show subtitles', style: tx(15, w: 700, color: t.text))),
                Switch(value: deck.liveSubs, onChanged: (v) => unawaited(deck.setLiveSubs(v))),
              ]),
              const SizedBox(height: 10),
              Container(
                height: 96,
                alignment: Alignment.bottomCenter,
                padding: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(14)),
                child: SubText('Subtitles look like this', style: deck.subStyle, fontSize: SubtitleOverlay.sizeFor(180, deck.subStyle)),
              ),
              const SizedBox(height: 12),
              Btn('Subtitle style', icon: 'cc', expand: true, onTap: () => showSubStyleSheet(ctx, deck)),
            ]);
          },
        ),
      );

  Widget _bar(BuildContext context) {
    final t = Tok.of(context);
    final count = (room['count'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, 14 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (room['chat'] != false)
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final e in kQuickEmoji)
                Tap(
                  onTap: () => _emoji(e),
                  label: e,
                  child: Container(
                    width: 40,
                    height: 36,
                    margin: const EdgeInsets.only(right: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: t.card.withValues(alpha: .6), borderRadius: BorderRadius.circular(18)),
                    child: Text(e, style: const TextStyle(fontSize: 19)),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: 8),
        Row(children: [
          if (room['chat'] != false)
            Expanded(
              child: Glass(
                radius: 25,
                padding: const EdgeInsets.fromLTRB(6, 5, 5, 5),
                child: Row(children: [
                  Tap(
                    onTap: () => showLiveProfileSheet(context, deck),
                    label: 'How you show in the room',
                    child: _Face(name: deck.liveName.isEmpty ? 'You' : deck.liveName, face: deck.liveFace, color: deck.liveColor, size: 34, img: deck.livePicBytes),
                  ),
                  const SizedBox(width: 8),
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
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: draft,
                    builder: (_, v, _) => Tap(
                      onTap: v.text.trim().isEmpty ? null : _send,
                      label: 'Send',
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: v.text.trim().isEmpty ? null : kGrad,
                          color: v.text.trim().isEmpty ? t.track : null,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Ico('send', size: 16, color: v.text.trim().isEmpty ? t.dim : kInk, stroke: 2.2),
                      ),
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
              onTap: _heart,
              label: 'Send a heart',
              child: Glass(
                radius: 25,
                child: SizedBox(
                  width: 54,
                  height: 50,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Ico('heart', size: 20, color: faceColor(deck.liveColor)),
                    if (count > 0) Text(_short(count), style: tx(9.5, w: 800, color: t.dim)),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      ]),
    );
  }

  static String _short(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}k' : '$n';
}

/// Edit how this phone shows in live rooms: its name, an emoji face and a colour (kept on the phone; the room hears
/// of a change at once).
Future<void> showLiveProfileSheet(BuildContext context, Deck deck) => showDeckSheet<void>(context, (ctx) => _ProfileBody(deck: deck));

class _ProfileBody extends StatefulWidget {
  const _ProfileBody({required this.deck});
  final Deck deck;

  @override
  State<_ProfileBody> createState() => _ProfileBodyState();
}

class _ProfileBodyState extends State<_ProfileBody> {
  late final name = TextEditingController(text: widget.deck.liveName);
  late String face = widget.deck.liveFace;
  late int color = widget.deck.liveColor;
  late String pic = widget.deck.livePic;
  Uint8List? get picBytes => pic.isEmpty ? null : base64Decode(pic);
  String note = '';

  /// A photo from the phone, made small enough for one frame (the PC refuses more than 6 KB).
  Future<void> _choose() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 96, maxHeight: 96, imageQuality: 70);
      if (f == null || !mounted) return;
      final b = await f.readAsBytes();
      if (!mounted) return;
      setState(() {
        if (b.length > kLivePicMax) {
          note = 'That picture is too big. Try another one.';
        } else {
          pic = base64Encode(b);
          note = '';
        }
      });
    } on Object {
      if (mounted) setState(() => note = 'Couldn\'t open your photos.');
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _save() {
    unawaited(widget.deck.setLiveProfile(name: name.text, face: face, color: color, pic: pic));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final shown = name.text.trim().isEmpty ? 'You' : name.text.trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('You in the room', style: sora(20, color: t.text)),
      const SizedBox(height: 4),
      Text('Your name, photo or face and colour in live chat, on hearts and in the seats.', style: tx(13, color: t.dim, height: 1.4)),
      const SizedBox(height: 16),
      Row(children: [
        _Face(name: shown, face: face, color: color, size: 56, img: picBytes),
        const SizedBox(width: 14),
        Expanded(
          child: Glass(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: TextField(
              controller: name,
              maxLength: 24,
              style: tx(15, w: 700, color: t.text),
              cursorColor: t.accentInk,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration.collapsed(hintText: 'Your name in the room', hintStyle: tx(15, color: t.dim)).copyWith(counterText: ''),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 16),
      Text('Photo', style: tx(12.5, w: 800, color: t.dim)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Btn(pic.isEmpty ? 'Choose a photo' : 'Another photo', icon: 'camera', kind: 'glass', height: 42, onTap: _choose)),
        if (pic.isNotEmpty) ...[
          const SizedBox(width: 8),
          Btn('Remove', icon: 'trash', kind: 'glass', height: 42, onTap: () => setState(() => pic = '')),
        ],
      ]),
      if (note.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(note, style: tx(12, w: 600, color: t.amberInk)),
      ],
      const SizedBox(height: 16),
      Text(pic.isEmpty ? 'Face' : 'Face (when there is no photo)', style: tx(12.5, w: 800, color: t.dim)),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final f in ['', ...kFaces])
          Tap(
            onTap: () => setState(() => face = f),
            label: f.isEmpty ? 'Your initial' : f,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: face == f ? faceColor(color).withValues(alpha: .3) : t.card.withValues(alpha: .6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: face == f ? faceColor(color) : Colors.transparent, width: 2),
              ),
              child: f.isEmpty
                  ? Text(shown.characters.first.toUpperCase(), style: sora(17, color: t.text))
                  : Text(f, style: const TextStyle(fontSize: 22)),
            ),
          ),
      ]),
      const SizedBox(height: 16),
      Text('Colour', style: tx(12.5, w: 800, color: t.dim)),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (var i = 0; i < kFaceColors.length; i++)
          Tap(
            onTap: () => setState(() => color = i),
            label: 'Colour ${i + 1}',
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: kFaceColors[i],
                shape: BoxShape.circle,
                border: Border.all(color: color == i ? t.text : Colors.transparent, width: 3),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 20),
      Btn('Save', icon: 'check', expand: true, onTap: _save),
    ]);
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onTap, this.on = true});
  final String icon, label;
  final VoidCallback onTap;
  final bool on;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: label,
        child: Container(
          width: 40,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: on ? .12 : .28), borderRadius: BorderRadius.circular(18)),
          child: Ico(icon, size: 19, color: on ? Colors.white : Colors.white60),
        ),
      );
}

/// Someone's face: their picture, else their emoji on their colour, else their initial.
class _Face extends StatelessWidget {
  const _Face({required this.name, required this.face, required this.color, this.size = 30, this.host = false, this.img});
  final String name, face;
  final int color;
  final double size;
  final bool host;
  final Uint8List? img;

  @override
  Widget build(BuildContext context) {
    final c = host ? Tok.of(context).accentInk : faceColor(color);
    if (img != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        child: ClipOval(child: Image.memory(img!, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true)),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: face.isEmpty ? c : c.withValues(alpha: .28),
        shape: BoxShape.circle,
        border: face.isEmpty ? null : Border.all(color: c, width: 1.5),
      ),
      child: face.isEmpty
          ? Text((name.isEmpty ? '?' : name.characters.first).toUpperCase(), style: tx(size * .42, w: 800, color: kInk))
          : Text(face, style: TextStyle(fontSize: size * .55)),
    );
  }
}

class _Me extends StatelessWidget {
  const _Me({required this.deck, required this.onTap});
  final Deck deck;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Tap(
      onTap: onTap,
      label: 'How you show in the room',
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
        decoration: BoxDecoration(color: t.card.withValues(alpha: .6), borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          _Face(name: deck.liveName.isEmpty ? 'You' : deck.liveName, face: deck.liveFace, color: deck.liveColor, size: 38, img: deck.livePicBytes),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('You show as', style: tx(11.5, w: 700, color: t.dim)),
              Text(deck.liveName.isEmpty ? 'This phone\'s name' : deck.liveName, style: tx(14.5, w: 800, color: t.text)),
            ]),
          ),
          Ico('pen', size: 17, color: t.dim),
        ]),
      ),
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

class _Person extends StatelessWidget {
  const _Person({required this.name, required this.face, required this.color, required this.you, this.img, this.onTap});
  final String name, face;
  final Uint8List? img;
  final int color;
  final bool you;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final c = faceColor(color);
    final shown = you ? 'You' : (name.isEmpty ? 'Phone' : name);
    final body = SizedBox(
      width: 72,
      child: Column(children: [
        Container(
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: you ? c : Colors.transparent, width: 2)),
          child: _Face(name: shown, face: face, color: color, size: 48, img: img),
        ),
        const SizedBox(height: 4),
        Text(shown, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11, w: 700, color: you ? c : t.text)),
      ]),
    );
    return onTap == null ? body : Tap(onTap: onTap, label: 'How you show in the room', child: body);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {this.img});
  final _Msg m;
  final Uint8List? img;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final c = m.host ? t.accentInk : faceColor(m.color);
    final name = m.mine ? 'You' : m.host ? 'Host' : (m.who.isEmpty ? 'Phone' : m.who);
    // your own words on the right, in your colour; everyone else's on the left beside their face
    if (m.mine) {
      return Padding(
        padding: const EdgeInsets.only(top: 6, left: 60),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: c.withValues(alpha: .9),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomLeft: Radius.circular(18), bottomRight: Radius.circular(6)),
            ),
            child: Text(m.text, style: tx(14, w: 600, color: kInk, height: 1.35)),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 40),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        _Face(name: name, face: m.face, color: m.color, host: m.host, size: 32, img: img),
        const SizedBox(width: 8),
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: m.host ? c.withValues(alpha: .18) : t.card.withValues(alpha: .75),
              border: Border.all(color: c.withValues(alpha: m.host ? .6 : .25)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomLeft: Radius.circular(6), bottomRight: Radius.circular(18)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: tx(11.5, w: 800, color: c)),
              const SizedBox(height: 1),
              Text(m.text, style: tx(14, color: t.text, height: 1.35)),
            ]),
          ),
        ),
      ]),
    );
  }
}
