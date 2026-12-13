// A Remote runs the PC's Phones and Link pages from here (the mg.* commands; the PC checks the role on each):
// pair another phone (the QR to scan, the link for a friend, yes or no to a phone that asks through the relay),
// block or unpair a phone, and for browsers: Link on or off, invite links and keys, the members.
// Roles stay the PC's: nothing here makes a phone a Remote.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';

import '../deck/deck.dart';
import 'cards.dart';
import 'kit.dart';

/// A QR code, dark on white (a scanner needs the contrast in both themes).
class QrBox extends StatelessWidget {
  const QrBox(this.text, {super.key, this.size = 220});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .06),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: CustomPaint(painter: _QrPaint(text)),
      );
}

QrImage _qr(String text) => QrImage(QrCode(payload: QrPayload.fromString(text)));   // level M

void _drawQr(Canvas c, Size s, String text) {
  final q = _qr(text);
  final n = q.moduleCount;
  final cell = s.shortestSide / n;
  final ink = Paint()..color = const Color(0xFF10131A);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      if (q.isDark(y, x)) c.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + .3, cell + .3), ink);
    }
  }
}

class _QrPaint extends CustomPainter {
  _QrPaint(this.text);
  final String text;

  @override
  void paint(Canvas canvas, Size size) => _drawQr(canvas, size, text);

  @override
  bool shouldRepaint(_QrPaint old) => old.text != text;
}

/// The QR as a PNG (white, with a quiet edge), to share.
Future<Uint8List> qrPng(String text, {int side = 720}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()), Paint()..color = Colors.white);
  final pad = side * .07;
  c.translate(pad, pad);
  _drawQr(c, Size.square(side - 2 * pad), text);
  final img = await rec.endRecording().toImage(side, side);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Rect? _origin(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox ? box.localToGlobal(Offset.zero) & box.size : null; // an iPad anchors the share sheet
}

Future<void> shareText(BuildContext context, String text) =>
    SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: _origin(context)));

Future<void> shareQr(BuildContext context, String text, String name) async {
  final origin = _origin(context);
  final png = await qrPng(text);
  await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(png, mimeType: 'image/png', name: '$name.png')], fileNameOverrides: ['$name.png'], sharePositionOrigin: origin));
}

Future<void> _copy(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) toast(context, 'Copied');
}

String _left(num expires) {
  final s = expires - DateTime.now().millisecondsSinceEpoch / 1000;
  if (s <= 0) return 'ran out';
  if (s < 3600) return '${(s / 60).ceil()} min left';
  return '${(s / 3600).ceil()} h left';
}

class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  List<Map<String, dynamic>> phones = const [];
  List<Map<String, dynamic>> members = const [];
  Map<String, dynamic> link = const {};
  Timer? _poll;
  bool busy = false;

  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    _fetch();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _fetch());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> _rows(Object? v) => [for (final x in (v as List?) ?? const []) if (x is Map) Map<String, dynamic>.from(x)];

  Future<void> _fetch() async {
    if (deck.status != DeckStatus.online || !deck.isRemote) return;
    final p = await deck.cmd('phones');
    final l = await deck.cmd('mg.link');
    final m = l.ok && l.r['on'] == true ? await deck.paged('mg.members', 'members') : null;
    if (!mounted) return;
    setState(() {
      if (p.ok) phones = _rows(p.r['phones']);
      if (l.ok) link = l.r;
      members = m != null && m.ok ? _rows(m.r['members']) : const [];
    });
  }

  Future<void> _do(String action, Map<String, dynamic> args, {String? said}) async {
    setState(() => busy = true);
    final r = await deck.cmd(action, args);
    if (!mounted) return;
    setState(() => busy = false);
    if (!r.ok) return showError(context, r.err);
    if (said != null) toast(context, said);
    await _fetch();
  }

  void _phoneSheet(Map<String, dynamic> p) {
    final id = p['id'] as String? ?? '';
    final name = (p['name'] as String?)?.isNotEmpty == true ? p['name'] as String : 'Phone';
    showDeckSheet<void>(context, (ctx) {
      final t = Tok.of(ctx);
      void go(String action, Map<String, dynamic> args, String said) {
        Navigator.of(ctx).pop();
        _do(action, {'id': id, ...args}, said: said);
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(name, style: sora(20, color: t.text)),
        Text([p['model'], p['os'], p['role'] == 'remote' ? 'Remote' : 'Viewer'].where((x) => x is String && x.isNotEmpty).join(' · '),
            style: tx(12.5, color: t.dim)),
        const SizedBox(height: 16),
        if (p['blocked'] == true)
          Btn('Unblock', icon: 'check', kind: 'mint', expand: true, onTap: () => go('mg.unblock', {}, '$name can connect again'))
        else ...[
          Text('Block: it stays paired but is turned away', style: tx(12.5, w: 800, color: t.dim)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (label, minutes) in [('15 minutes', 15), ('1 hour', 60), ('1 day', 1440), ('Until unblocked', 0)])
              Btn(label, kind: 'tile', height: 40, size: 13, onTap: () => go('mg.block', {'minutes': minutes}, '$name is blocked')),
          ]),
        ],
        const SizedBox(height: 14),
        Btn('Unpair this phone', icon: 'unlink', kind: 'warm', expand: true, onTap: () => go('mg.unpair', {}, '$name is unpaired')),
        const SizedBox(height: 8),
        Text('Unpairing forgets it on the PC: it needs a new code to come back. Roles are set on the PC.', style: tx(11.5, color: t.dim)),
      ]);
    });
  }

  void _memberSheet(Map<String, dynamic> m) {
    final id = m['id'] as String? ?? '';
    final name = (m['name'] as String?)?.isNotEmpty == true ? m['name'] as String : 'A browser';
    showDeckSheet<void>(context, (ctx) {
      final t = Tok.of(ctx);
      final blocked = m['block'] == true;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(name, style: sora(20, color: t.text)),
        Text('Watches in a browser · joined ${agoText((m['joined'] as num?) ?? 0)}', style: tx(12.5, color: t.dim)),
        const SizedBox(height: 16),
        Btn(blocked ? 'Unblock' : 'Block', icon: blocked ? 'check' : 'block', kind: blocked ? 'mint' : 'tile', expand: true, onTap: () {
          Navigator.of(ctx).pop();
          _do('mg.memberBlock', {'id': id, 'on': !blocked}, said: blocked ? '$name can watch again' : '$name is blocked');
        }),
        const SizedBox(height: 8),
        Btn('Remove', icon: 'trash', kind: 'warm', expand: true, onTap: () {
          Navigator.of(ctx).pop();
          _do('mg.memberRemove', {'id': id}, said: '$name is removed');
        }),
        const SizedBox(height: 8),
        Text('A removed browser needs a new invite to come back.', style: tx(11.5, color: t.dim)),
      ]);
    });
  }

  Future<void> _invite(String kind) async {
    setState(() => busy = true);
    final r = await deck.cmd('mg.invite', {'kind': kind});
    if (!mounted) return;
    setState(() => busy = false);
    if (!r.ok) return showError(context, r.err);
    unawaited(_fetch());
    await showInvite(context, kind, r.r['text'] as String? ?? '', (r.r['expires'] as num?) ?? 0);
  }

  Future<void> _again(Map<String, dynamic> inv) async {
    final r = await deck.cmd('mg.inviteText', {'id': inv['id']});
    if (!mounted) return;
    if (!r.ok) return showError(context, r.err);
    await showInvite(context, r.r['kind'] as String? ?? 'link', r.r['text'] as String? ?? '', (inv['expires'] as num?) ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final on = link['on'] == true;
    final address = link['address'] as String? ?? '';
    final invites = _rows(link['invites']);
    Widget head(String title, String sub) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(title, style: sora(16, color: t.text)),
            const SizedBox(width: 6),
            Expanded(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, color: t.dim))),
          ]),
        );
    Widget row({required String icon, required String title, required String sub, Color? dot, VoidCallback? onTap, Widget? trail}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Tap(
            onTap: onTap,
            child: Glass(
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(12)),
                  child: Center(child: Ico(icon, size: 18, color: t.text)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      if (dot != null) ...[Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)), const SizedBox(width: 6)],
                      Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(14, w: 700, color: t.text))),
                    ]),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: t.dim)),
                  ]),
                ),
                if (trail != null) trail else if (onTap != null) Ico('chevR', size: 16, color: t.dim),
              ]),
            ),
          ),
        );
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
                    Text('Who can watch', style: sora(19, color: t.text, height: 1.15)),
                    Text('${deck.pcName} · phones and browsers', style: tx(11, color: t.dim)),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 40), children: [
                head('Phones', '· ${phones.length} paired'),
                Btn('Pair another phone', icon: 'qr', kind: 'grad', expand: true,
                    onTap: deck.status == DeckStatus.online ? () => showPairPhone(context, deck).then((_) => _fetch()) : null),
                const SizedBox(height: 10),
                for (final p in phones)
                  row(
                    icon: p['kind'] == 'ios' ? 'iphone' : 'android',
                    title: '${(p['name'] as String?)?.isNotEmpty == true ? p['name'] : 'Phone'}${p['you'] == true ? ' (this phone)' : ''}',
                    sub: [
                      p['role'] == 'remote' ? 'Remote' : 'Viewer',
                      if (p['blocked'] == true) 'blocked' else if (p['online'] == true) 'online' else 'seen ${agoText((p['seen'] as num?) ?? 0)}',
                      if ((p['watching'] as String?)?.isNotEmpty == true) 'watching',
                    ].join(' · '),
                    dot: p['blocked'] == true ? t.amber : p['online'] == true ? kDotReady : t.track,
                    onTap: p['you'] == true || busy ? null : () => _phoneSheet(p),
                  ),
                head('Browsers', on ? '· Link · ${members.length} members' : '· Link is off'),
                if (!on) ...[
                  Text('Link lets people you invite watch this PC in a browser, with nothing to install.', style: tx(12.5, color: t.dim)),
                  const SizedBox(height: 10),
                  Btn('Turn Link on', icon: 'globe', kind: 'glass', expand: true, onTap: busy ? null : () => _do('mg.linkOn', {'on': true})),
                ] else ...[
                  row(
                    icon: 'globe',
                    title: address.replaceFirst(RegExp(r'^https?://'), ''),
                    sub: "This PC's address · only people you invite get in",
                    dot: link['state'] == 'online' ? kDotReady : t.amber,
                    trail: Builder(builder: (c) => RoundBtn('send', size: 36, label: 'Share the address', onTap: () => shareText(c, address))),
                  ),
                  Row(children: [
                    Expanded(child: Btn('Invite link', icon: 'link', kind: 'grad', height: 44, size: 13.5, expand: true, onTap: busy ? null : () => _invite('link'))),
                    const SizedBox(width: 8),
                    Expanded(child: Btn('Invite key', icon: 'keys', kind: 'glass', height: 44, size: 13.5, expand: true, onTap: busy ? null : () => _invite('key'))),
                  ]),
                  const SizedBox(height: 6),
                  Text('An invite works once, for one browser, for a day.', style: tx(11.5, color: t.dim)),
                  const SizedBox(height: 10),
                  for (final i in invites)
                    row(
                      icon: i['kind'] == 'key' ? 'keys' : 'link',
                      title: i['kind'] == 'key' ? 'Invite key ${i['label'] ?? ''}' : 'Invite link',
                      sub: 'Waiting · ${_left((i['expires'] as num?) ?? 0)}',
                      onTap: () => _again(i),
                      trail: RoundBtn('close', size: 34, label: 'Cancel this invite', onTap: busy ? null : () => _do('mg.revoke', {'id': i['id']}, said: 'Invite cancelled')),
                    ),
                  for (final m in members)
                    row(
                      icon: 'laptop',
                      title: (m['name'] as String?)?.isNotEmpty == true ? m['name'] as String : 'A browser',
                      sub: [
                        if (m['block'] == true) 'blocked' else if (m['online'] == true) 'online' else 'seen ${agoText((m['seen'] as num?) ?? 0)}',
                        if ((m['watching'] as String?)?.isNotEmpty == true) 'watching',
                      ].join(' · '),
                      dot: m['block'] == true ? t.amber : m['online'] == true ? kDotReady : t.track,
                      onTap: busy ? null : () => _memberSheet(m),
                    ),
                  const SizedBox(height: 8),
                  Btn('Turn Link off', kind: 'text', height: 38, size: 12.5, onTap: busy ? null : () => _do('mg.linkOn', {'on': false}, said: 'Link is off')),
                ],
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// A new invite (or a waiting one again): the link with its QR, or the key, to share.
Future<void> showInvite(BuildContext context, String kind, String text, num expires) => showDeckSheet<void>(context, (ctx) {
      final t = Tok.of(ctx);
      final key = kind == 'key';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(key ? 'Invite key' : 'Invite link', style: sora(22, color: t.text)),
        const SizedBox(height: 2),
        Text('One browser, once · ${_left(expires)}', style: tx(12.5, color: t.dim)),
        const SizedBox(height: 16),
        if (key)
          Glass(
            radius: 18,
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(child: Text(text, style: mono(28, w: 700, color: t.text))),
          )
        else ...[
          Center(child: QrBox(text)),
          const SizedBox(height: 10),
          Text(text.split('#').first.replaceFirst(RegExp(r'^https?://'), ''), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, color: t.dim)),
        ],
        const SizedBox(height: 14),
        Builder(
            builder: (c) => Btn(key ? 'Share the key' : 'Share the link', icon: 'send', kind: 'grad', expand: true, onTap: () => shareText(c, text))),
        const SizedBox(height: 8),
        Row(children: [
          if (!key) ...[
            Expanded(child: Builder(builder: (c) => Btn('Share the QR', icon: 'qr', kind: 'glass', height: 42, size: 13, expand: true, onTap: () => shareQr(c, text, 'tmsp-link-invite')))),
            const SizedBox(width: 8),
          ],
          Expanded(child: Btn('Copy', kind: 'tile', height: 42, size: 13, expand: true, onTap: () => _copy(ctx, text))),
        ]),
        const SizedBox(height: 10),
        Text(
            key
                ? "They open this PC's address in a browser and type the key."
                : 'Whoever opens it first becomes the member: send it to one person.',
            style: tx(11.5, color: t.dim)),
      ]);
    });

/// Pair another phone with the PC from here: the QR it scans, the link for a friend, and yes or no when it asks.
Future<void> showPairPhone(BuildContext context, Deck deck) => showDeckSheet<void>(context, (ctx) => _PairPhone(deck: deck));

class _PairPhone extends StatefulWidget {
  const _PairPhone({required this.deck});
  final Deck deck;

  @override
  State<_PairPhone> createState() => _PairPhoneState();
}

class _PairPhoneState extends State<_PairPhone> {
  Map<String, dynamic> p = const {};
  String error = '';
  Timer? _poll;
  bool answering = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final r = await widget.deck.cmd('mg.pair');
    if (!mounted) return;
    if (!r.ok) return setState(() => error = errorText(r.err ?? ''));
    setState(() => p = r.r);
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
  }

  Future<void> _tick() async {
    final r = await widget.deck.cmd('mg.pairing');
    if (!mounted || !r.ok) return;
    final done = r.r['done'] as String? ?? '';
    if (done.isNotEmpty) {
      _poll?.cancel();
      Navigator.of(context).pop();
      toast(context, '$done is paired as a Viewer');
      return;
    }
    setState(() => p = r.r);
  }

  Future<void> _answer(bool allow) async {
    setState(() => answering = true);
    await widget.deck.cmd('mg.answer', {'allow': allow});
    if (mounted) setState(() => answering = false);
    await _tick();
  }

  @override
  void dispose() {
    _poll?.cancel();
    unawaited(widget.deck.cmd('mg.pairStop')); // the code dies with the sheet
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final uri = p['uri'] as String? ?? '';
    final link = p['link'] as String? ?? '';
    final code = p['code'] as String? ?? '';
    final ask = p['ask'] is Map ? Map<String, dynamic>.from(p['ask'] as Map) : const <String, dynamic>{};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Pair another phone', style: sora(22, color: t.text)),
      const SizedBox(height: 2),
      Text('With ${widget.deck.pcName} · it joins as a Viewer', style: tx(12.5, color: t.dim)),
      const SizedBox(height: 16),
      if (error.isNotEmpty)
        Text(error, style: tx(13, w: 600, color: t.amber))
      else if (ask.isNotEmpty) ...[
        Glass(
          radius: 20,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${(ask['name'] as String?)?.isNotEmpty == true ? ask['name'] : 'A phone'} wants to pair', style: tx(15, w: 800, color: t.text)),
            Text([ask['model'], ask['os']].where((x) => x is String && x.isNotEmpty).join(' · '), style: tx(12, color: t.dim)),
            const SizedBox(height: 12),
            Text('It must show these same words:', style: tx(12, w: 700, color: t.dim)),
            const SizedBox(height: 4),
            Text('${ask['words'] ?? ''}', style: sora(20, color: t.accentInk)),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Btn('Refuse', kind: 'tile', expand: true, onTap: answering ? null : () => _answer(false))),
          const SizedBox(width: 8),
          Expanded(child: Btn('Allow', icon: 'check', kind: 'mint', expand: true, onTap: answering ? null : () => _answer(true))),
        ]),
        const SizedBox(height: 10),
        Text('Ask the person to read the words to you. If they differ, refuse.', style: tx(11.5, color: t.dim)),
      ] else if (uri.isEmpty)
        const SizedBox(height: 220, child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)))
      else ...[
        Center(child: QrBox(uri)),
        const SizedBox(height: 12),
        Center(child: Text('${code.substring(0, code.length ~/ 2)} ${code.substring(code.length ~/ 2)}', style: mono(26, w: 700, color: t.text))),
        Center(child: Text('Scan it in TMSP Deck, or type the code at home · ${_left((p['expires'] as num?) ?? 0)}', style: tx(11.5, color: t.dim))),
        const SizedBox(height: 14),
        if (link.isNotEmpty)
          Builder(builder: (c) => Btn('Share the pairing link', icon: 'send', kind: 'grad', expand: true, onTap: () => shareText(c, link))),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Builder(builder: (c) => Btn('Share the QR', icon: 'qr', kind: 'glass', height: 42, size: 13, expand: true, onTap: () => shareQr(c, uri, 'tmsp-deck-pair')))),
          if (link.isNotEmpty) ...[
            const SizedBox(width: 8),
            Expanded(child: Btn('Copy the link', kind: 'tile', height: 42, size: 13, expand: true, onTap: () => _copy(context, link))),
          ],
        ]),
        const SizedBox(height: 10),
        Text(
            link.isEmpty
                ? 'The PC can only be reached at home right now: the other phone must be on its Wi-Fi.'
                : 'From outside the home the phone asks first, and you say yes here. The code works once.',
            style: tx(11.5, color: t.dim)),
      ],
    ]);
  }
}
