// A Remote runs the PC's Phones and Link pages from here (the mg.* commands; the PC checks the role on each):
// pair another phone (the QR to scan, the link for a friend, yes or no to a phone that asks through the relay),
// block or unpair a phone, and for browsers: Link on or off, invite links and keys, the members.
// Roles stay the PC's: nothing here makes a phone a Remote.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show Clipboard, ClipboardData, rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';

import '../deck/deck.dart';
import 'cards.dart';
import 'kit.dart';

/// The logo's white plate in the middle of a QR, and the logo on it: parts of the code's side. As the PC's QrLogo.qml
/// (change both): the code stays at level M, whose bigger squares read better than a higher level's repair.
const _plate = .19, _mark = _plate * .86;

/// A QR code, dark on white (a scanner needs the contrast in both themes), the app's logo in its middle.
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
        child: LayoutBuilder(builder: (_, box) {
          final s = box.biggest.shortestSide;
          return Stack(alignment: Alignment.center, children: [
            Positioned.fill(child: CustomPaint(painter: _QrPaint(text))),
            Container(
              width: s * _plate,
              height: s * _plate,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(s * _plate * .24)),
              child: Logo(size: s * _mark, radius: s * _mark * .24),
            ),
          ]);
        }),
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

Future<void> _drawLogo(Canvas c, double s) async {
  final codec = await ui.instantiateImageCodec((await rootBundle.load('assets/logo.png')).buffer.asUint8List());
  final logo = (await codec.getNextFrame()).image;
  final mid = Offset(s / 2, s / 2);
  RRect square(double side) => RRect.fromRectAndRadius(Rect.fromCenter(center: mid, width: side, height: side), Radius.circular(side * .24));
  c.drawRRect(square(s * _plate), Paint()..color = Colors.white);
  final mark = square(s * _mark);
  c.save();
  c.clipRRect(mark);
  c.drawImageRect(logo, Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()), mark.outerRect, Paint()..filterQuality = FilterQuality.high);
  c.restore();
  codec.dispose();
}

/// The QR as a PNG (white, with a quiet edge), to share.
Future<Uint8List> qrPng(String text, {int side = 720}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()), Paint()..color = Colors.white);
  final pad = side * .07;
  c.translate(pad, pad);
  final s = side - 2 * pad;
  _drawQr(c, Size.square(s), text);
  await _drawLogo(c, s);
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
  int tab = 0; // 0 phones, 1 browsers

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
    final phonesOn = phones.where((p) => p['online'] == true).length;
    final membersOn = members.where((m) => m['online'] == true).length;
    Widget tabTile(int i, String icon, String label, String sub) {
      final sel = tab == i;
      return Expanded(
        child: Tap(
          onTap: () => setState(() => tab = i),
          label: label,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: sel ? t.cardSolid : t.glass,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: sel ? t.accentInk : t.line, width: sel ? 1.5 : 1),
            ),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(gradient: sel ? kGrad : null, color: sel ? null : t.tile, borderRadius: BorderRadius.circular(12)),
                child: Center(child: Ico(icon, size: 17, color: sel ? kInk : t.dim, stroke: 2.2)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: tx(14.5, w: 800, color: sel ? t.text : t.dim)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: t.dim)),
                ]),
              ),
            ]),
          ),
        ),
      );
    }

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
                    Text('Phones and Link', style: sora(19, color: t.text, height: 1.15)),
                    Text(deck.pcName, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11, color: t.dim)),
                  ]),
                ),
              ]),
            ),
            // The two groups, each with its count: the tiles are the tabs.
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Row(children: [
                tabTile(0, 'phone', 'Phones', '$phonesOn of ${phones.length} online'),
                const SizedBox(width: 8),
                tabTile(1, 'globe', 'Link', on ? '$membersOn of ${members.length} online' : 'Link is off'),
              ]),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: ListView(
                  key: ValueKey(tab),
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
                  children: tab == 0 ? _phonesTab(context) : _browsersTab(context),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  String _name(Map<String, dynamic> x, String fallback) => (x['name'] as String?)?.isNotEmpty == true ? x['name'] as String : fallback;

  List<Widget> _phonesTab(BuildContext context) {
    final t = Tok.of(context);
    _Line line(Map<String, dynamic> p) {
      final blocked = p['blocked'] == true, online = p['online'] == true, you = p['you'] == true;
      final ios = p['kind'] == 'ios';
      return _Line(
        icon: ios ? 'iphone' : 'android',
        tile: ios ? kAppleTile : kDroidTile,
        dot: blocked ? t.amber : online ? kDotReady : null,
        title: _name(p, 'Phone'),
        sub: [
          if (blocked) 'Turned away' else if (online) 'Online now' else 'Seen ${agoText((p['seen'] as num?) ?? 0)}',
          if ((p['watching'] as String?)?.isNotEmpty == true) 'watching',
        ].join(' · '),
        trail: you
            ? Pill('This phone', height: 24, size: 10.5, bg: t.tile, ink: t.dim)
            : blocked
                ? Pill('Blocked', height: 24, size: 10.5, bg: t.tile, ink: t.amber)
                : null,
        onTap: you || busy ? null : () => _phoneSheet(p),
      );
    }

    final remotes = [for (final p in phones) if (p['role'] == 'remote') line(p)];
    final viewers = [for (final p in phones) if (p['role'] != 'remote') line(p)];
    return [
      _Action(
        icon: 'qr',
        title: 'Pair another phone',
        sub: 'A QR to scan, a code, or a link to send',
        onTap: deck.status == DeckStatus.online ? () => showPairPhone(context, deck).then((_) => _fetch()) : null,
      ),
      if (remotes.isNotEmpty) _Group(title: 'Remotes', note: 'watch and control the PC', lines: remotes),
      if (viewers.isNotEmpty) _Group(title: 'Viewers', note: 'watch only', lines: viewers),
      const SizedBox(height: 12),
      Text('Tap a phone to block or unpair it. Roles are set on the PC.', textAlign: TextAlign.center, style: tx(11.5, color: t.dim)),
    ];
  }

  List<Widget> _browsersTab(BuildContext context) {
    final t = Tok.of(context);
    final address = link['address'] as String? ?? '';
    final invites = _rows(link['invites']);
    if (link['on'] != true) {
      return [
        Glass(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
          child: Column(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(16)),
              child: Center(child: Ico('globe', size: 24, color: t.dim)),
            ),
            const SizedBox(height: 12),
            Text('Link is off', style: sora(17, color: t.text)),
            const SizedBox(height: 4),
            Text('Link lets people you invite watch this PC in a browser, with nothing to install.',
                textAlign: TextAlign.center, style: tx(12.5, color: t.dim)),
            const SizedBox(height: 16),
            Btn('Turn Link on', icon: 'globe', kind: 'grad', expand: true, onTap: busy ? null : () => _do('mg.linkOn', {'on': true})),
          ]),
        ),
      ];
    }
    final live = link['state'] == 'online';
    return [
      // The address and the two ways to let someone in, as one card.
      Glass(
        radius: 22,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text("This PC's address", style: tx(12, w: 800, color: t.dim))),
            Pill(live ? 'Online' : 'Connecting', dot: live ? kDotReady : t.amber, height: 24, size: 10.5, bg: t.tile, ink: t.text),
          ]),
          const SizedBox(height: 8),
          Builder(
              builder: (c) => Tap(
                    onTap: () => shareText(c, address),
                    label: 'Share the address',
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                      decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(14)),
                      child: Row(children: [
                        Expanded(
                            child: Text(address.replaceFirst(RegExp(r'^https?://'), ''),
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(12.5, w: 600, color: t.text))),
                        const SizedBox(width: 8),
                        Ico('send', size: 16, color: t.accentInk, stroke: 2.2),
                        const SizedBox(width: 4),
                      ]),
                    ),
                  )),
          const SizedBox(height: 6),
          Text('The address alone lets nobody in: each person needs an invite.', style: tx(11.5, color: t.dim)),
          Container(height: 1, color: t.line, margin: const EdgeInsets.symmetric(vertical: 14)),
          Text('Invite someone', style: tx(14.5, w: 800, color: t.text)),
          const SizedBox(height: 2),
          Text('Works once, for one browser, for a day.', style: tx(11.5, color: t.dim)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Btn('Invite link', icon: 'link', kind: 'grad', height: 44, size: 13.5, expand: true, onTap: busy ? null : () => _invite('link'))),
            const SizedBox(width: 8),
            Expanded(child: Btn('Invite key', icon: 'keys', kind: 'tile', height: 44, size: 13.5, expand: true, onTap: busy ? null : () => _invite('key'))),
          ]),
        ]),
      ),
      if (invites.isNotEmpty)
        _Group(title: 'Waiting invites', note: 'not used yet', lines: [
          for (final i in invites)
            _Line(
              icon: i['kind'] == 'key' ? 'keys' : 'link',
              title: i['kind'] == 'key' ? 'Invite key ${i['label'] ?? ''}'.trim() : 'Invite link',
              sub: '${_left((i['expires'] as num?) ?? 0)} · tap to show it again',
              onTap: () => _again(i),
              trail: RoundBtn('close', size: 32, label: 'Cancel this invite', onTap: busy ? null : () => _do('mg.revoke', {'id': i['id']}, said: 'Invite cancelled')),
            ),
        ]),
      if (members.isNotEmpty)
        _Group(title: 'Members', note: 'people watching in a browser', lines: [
          for (final m in members)
            _Line(
              icon: 'laptop',
              dot: m['block'] == true ? t.amber : m['online'] == true ? kDotReady : null,
              title: _name(m, 'A browser'),
              sub: [
                if (m['block'] == true) 'Turned away' else if (m['online'] == true) 'Online now' else 'Seen ${agoText((m['seen'] as num?) ?? 0)}',
                if ((m['watching'] as String?)?.isNotEmpty == true) 'watching',
              ].join(' · '),
              trail: m['block'] == true ? Pill('Blocked', height: 24, size: 10.5, bg: t.tile, ink: t.amber) : null,
              onTap: busy ? null : () => _memberSheet(m),
            ),
        ])
      else ...[
        const SizedBox(height: 18),
        Text('Nobody has joined yet. Send an invite to let someone watch in a browser.', textAlign: TextAlign.center, style: tx(12, color: t.dim)),
      ],
      _Group(title: 'Link', note: '', lines: [
        _Line(
          icon: 'globe',
          title: 'Link is on',
          sub: 'Off closes the address; members stay',
          trail: Toggle(on: true, onChanged: (_) => busy ? null : _do('mg.linkOn', {'on': false}, said: 'Link is off')),
        ),
      ]),
    ];
  }
}

/// The main thing to do on a page: a wide card with a gradient tile.
class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.title, required this.sub, this.onTap});
  final String icon, title, sub;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Opacity(
      opacity: onTap == null ? .5 : 1,
      child: Tap(
        onTap: onTap,
        label: title,
        child: Glass(
          radius: 22,
          border: t.accentInk.withValues(alpha: .45),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(15)),
              child: Center(child: Ico(icon, size: 22, color: kInk, stroke: 2.2)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: tx(15, w: 800, color: t.text)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(12, color: t.dim)),
              ]),
            ),
            Ico('chevR', size: 16, color: t.dim),
          ]),
        ),
      ),
    );
  }
}

/// A named group: its lines share one card, with a hairline between them.
class _Group extends StatelessWidget {
  const _Group({required this.title, required this.note, required this.lines});
  final String title, note;
  final List<_Line> lines;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(title.toUpperCase(), style: tx(11, w: 800, color: t.dim).copyWith(letterSpacing: .8)),
          if (lines.length > 1 || note.isNotEmpty) ...[
            const SizedBox(width: 6),
            Expanded(
                child: Text([if (lines.length > 1) '${lines.length}', if (note.isNotEmpty) note].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11, color: t.dim.withValues(alpha: .7)))),
          ],
        ]),
      ),
      Glass(
        radius: 20,
        child: Column(children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) Container(height: 1, color: t.line, margin: const EdgeInsets.only(left: 64)),
            lines[i],
          ],
        ]),
      ),
    ]);
  }
}

/// One line of a group: a tile (with a state dot on its corner), a name, what it is doing, and what a tap gives.
class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.title, required this.sub, this.tile, this.dot, this.trail, this.onTap});
  final String icon, title, sub;
  final Gradient? tile;
  final Color? dot;
  final Widget? trail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Tap(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(children: [
          SizedBox(
            width: 42,
            height: 42,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(gradient: tile, color: tile == null ? t.tile : null, borderRadius: BorderRadius.circular(13)),
                child: Center(child: Ico(icon, size: 19, color: tile == null ? t.text : kInk)),
              ),
              if (dot != null)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(color: dot, shape: BoxShape.circle, border: Border.all(color: t.cardSolid, width: 2)),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(14, w: 700, color: t.text)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: t.dim)),
            ]),
          ),
          if (trail != null) ...[const SizedBox(width: 8), trail!],
          if (onTap != null && trail is! RoundBtn) ...[const SizedBox(width: 6), Ico('chevR', size: 15, color: t.dim)],
        ]),
      ),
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
